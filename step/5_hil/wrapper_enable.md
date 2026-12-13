# 5a. Wrapper ROS 2 e HIL dell'enable

[← HIL](README.md) · [Prove sul ROV →](rov.md)

> **Il nodo ROS 2 sul Raspberry, con il suo passo da 10 ms e l'enable reale
> dei 12 V, decide come il modello?**

Il **wrapper** è il nodo ROS 2 che ospita il codice verificato sul ROV. La
**HIL** lo prova sul Raspberry Pi 5 con l'unico I/O reale del supervisore,
l'enable dei 12 V; gli altri ingressi li simula un programma.

## Il wrapper ROS 2

Sta nel software di bordo, repository `eva_ros2`, sul branch del supervisore.
Non decide niente: prepara gli ingressi, esegue un passo del modello ogni
10 ms e pubblica le uscite su `/eva/safety/state`, insieme agli ingressi visti
dal modello a ogni passo (è quello che permette la HIL).

| Pacchetto | Ruolo |
| --- | --- |
| `eva_safety` | Il nodo del supervisore: il codice generato e un involucro sottile attorno |
| `eva_health_monitor` | Costruisce ogni 10 ms la word di salute e il guasto dell'host |
| `eva_power` | Il nodo della power board: comanda i 12 V sul GPIO quando lo chiede il supervisore |
| `eva_msgs` | Messaggi e servizio del supervisore |

| Parte del wrapper | Compito |
| --- | --- |
| Coda dei comandi | Le richieste della stazione diventano un comando per passo; scarta duplicati, richieste vecchie e codici non validi |
| Word di salute | La passa al modello così com'è, o 0 se manca o è vecchia |
| Guasto dell'host | Vale solo se il messaggio è recente |
| Filtro del leak | Conferma il leak dopo 5 letture bagnate di fila |
| Stato della power board | NONE, OFF, ON o FAULT, dal nodo power |

## Le prove

| # | Prova (strumento) | Che cosa controlla |
| --- | --- | --- |
| 1 | Test del pacchetto (`colcon test`, nel container) | Che il wrapper funzioni da solo: codice generato non modificato, coda, filtri, scenari sul codice esportato |
| 2 | Scenari nel container (`scenario_replayer.py`, enable finto) | Che il nodo, con il suo orologio, dia le uscite attese dei 15 scenari del passo 2 |
| 3 | Scenari sul Raspberry (`scenario_replayer.py`, enable reale sul GPIO 17) | Lo stesso sul Raspberry Pi 5, con il pin che accende davvero i 12 V |
| 4 | Confronto delle sequenze (`safety_trace_check`) | Che la sequenza di ingressi registrata, ripassata nel codice generato, dia uscite identiche a quelle del nodo, passo per passo |

Le uscite attese sono quelle del passo 2, non riscritte.

| Reale | Simulato dal programma |
| --- | --- |
| Raspberry Pi 5, ROS 2, nodo del supervisore, nodo power, enable dei 12 V sul GPIO 17 | Word di salute, leak, guasto dell'host, stato della power board |

Gli scenari contano il tempo in passi, ma nel nodo non si può scegliere in
quale passo arriva un ingresso. Per questo il programma trova il passo in cui
il modello ha visto ogni ingresso e controlla le uscite attese da lì (prove 2
e 3); poi la prova 4 controlla che il codice, con quegli stessi ingressi, non
avrebbe deciso altro.

## Come si riproduce

1. Copiare il codice generato nel pacchetto `eva_safety` (passo 3).
2. Sul Raspberry: filo dell'enable sul pin 11 (GPIO 17), power board ed ESC
   collegati, eliche libere.
3. Compilare in un workspace separato da quello di bordo:

   ```bash
   colcon build --symlink-install --packages-up-to eva_safety eva_power
   ```

4. Lanciare con il software di bordo fermo:

   ```bash
   sudo systemctl stop eva-ros2
   EVA_HIL_WS=<workspace> ./run_hil.sh
   sudo systemctl start eva-ros2
   ```

`run_hil.sh` controlla che il software di bordo sia fermo, registra una rosbag
e lancia il programma, che scrive un report per ogni scenario.

## Script

| File | Dove | Cosa fa |
| --- | --- | --- |
| `tools/hil/run_hil.sh` | questa repository, da copiare sul Raspberry | Controlli, rosbag e scenari con l'enable reale |
| `scenario_replayer.py` | `eva_ros2`, pacchetto `eva_safety` | Riproduce gli scenari e controlla le uscite |
| `safety_trace_check` | `eva_ros2`, pacchetto `eva_safety` | Ripassa la sequenza registrata nel codice generato |

## Limiti

- Leak, salute e guasti sono simulati: la HIL prova il wrapper, non i sensori
  veri.
- Non misura il tempo fra un guasto e i propulsori al neutro, né la tensione
  dei 12 V.
- Nessuno scenario blocca il nodo power.

**Il rischio che resta.** Se il processo sul Raspberry si blocca, il GPIO
resta com'era e i 12 V restano accesi. I propulsori vanno comunque al neutro:
lo fa il nodo dei propulsori quando lo stato del supervisore scade, e il
firmware della Nucleo (timeout provato al banco) se si blocca tutto il
Raspberry. Un arresto dei 12 V indipendente dal Raspberry resta un punto
aperto.
