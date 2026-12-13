# 1. FMEA — analisi dei guasti

[← Indice](../../README.md) · [MIL →](../2_mil/)

> **Quali guasti può avere il ROV, che effetto hanno e come deve reagire il
> supervisore?**

La FMEA (*Failure Mode and Effects Analysis*) è il punto di partenza: ogni
stato e transizione del supervisore viene da una riga di questa analisi.

## Come sono stati trovati i guasti

L'analisi parte dal basso, dai componenti:

1. **Si elencano i componenti** del ROV, hardware e software (tabella sotto).
2. **Per ognuno si guarda che cosa produce**: un dato, un comando o
   un'azione. Il barometro produce la pressione, il bridge i comandi del
   pilota, l'enable i 12 V.
3. **Su quell'uscita si fanno sempre le stesse quattro domande:**

| Domanda | Esempio |
| --- | --- |
| **Assente?** | Il barometro non pubblica |
| **Errata?** | La pressione è NaN o negativa |
| **Vecchia?** | La pressione è congelata con timestamp nuovi |
| **Non autorizzata?** | L'ARM è accettato senza le condizioni |

Ogni "sì" diventa una riga, che nel foglio comincia con la domanda
("Vecchia: pressione congelata"). Un componente ha quindi più righe, perché
ogni guasto si riconosce in modo diverso.

Per i guasti fisici la domanda riguarda la funzione (tenuta assente, spinta
non autorizzata). Ai sensori non si chiede "non autorizzata?"; all'esecutore
autonomo solo "assente?" ed "errata?", finché non ci sarà una task.

4. **Per ogni riga si segue la catena** fino al ROV:

```text
componente → modo di guasto → causa
           → effetto locale → effetto sul ROV
           → come ci si accorge → che cosa si fa
```

5. **Si danno tre voti da 1 a 10**: gravità (S) dall'effetto sul ROV,
   occorrenza (O) da quanto spesso capita, rilevabilità (D) da come ci si
   accorge. Poi si ridanno O e D con il supervisore attivo.

### I componenti analizzati

**Elettronica e meccanica**

| Componente | Righe |
| --- | --- |
| IMU (WT61P) | ROS-01, 02, 03, 04 |
| Barometro (BAR02) | ROS-05, 06, 07, 08, 09 |
| Bus I²C condiviso da IMU e barometro | ROS-10 |
| Sensore di leak | LEAK-01, 02, 03 |
| Computer di bordo (Raspberry Pi 5) | EXT-04, ROS-41, 42, 47 |
| Nucleo (firmware dei propulsori) | EXT-05, 23 |
| Propulsori ed ESC | EXT-01, 02 |
| Manipolatore (Mammut) | EXT-03 |
| Tre DC-DC del ramo 12 V | EXT-09, 10, 11, 19, 22 |
| Enable del ramo 12 V | EXT-18, 20 |
| Alimentazione principale | EXT-06 |
| Box stagno e scafo | EXT-07, 08 |
| Tether | EXT-14, 17 |
| Isolamento elettrico verso l'acqua | EXT-16 |
| Video (telecamere e pipeline) | EXT-12, 13 |
| Galleggiamento e telaio | EXT-15 |

**Software (nodi ROS 2 e stazione)**

| Componente | Righe |
| --- | --- |
| Stima di stato | ROS-11, 12, 13 |
| Bridge e protocollo verso il Nucleo | ROS-35, 36, 37 |
| Nodo dei propulsori e gate dei nodi | ROS-18, 30, 31, SUP-04 |
| Configurazione e limiti dei propulsori | ROS-32, 33 |
| Frame e convenzioni di montaggio | ROS-14 |
| Controllo: riferimenti, baseline, controllori, tuning | ROS-26, 27, 29, 34 |
| Nodo del manipolatore | ROS-38, 39, 40 |
| Command manager e comando ARM | ROS-24, 25, 28 |
| Comandi del pilota e bridge MQTT | ROS-15, 16, 17, 19, 20, 45 |
| Rete e broker | ROS-21 |
| Telemetria e interfaccia NEXUS | ROS-22, 23, AUT-03 |
| Diagnostica del computer di bordo | ROS-43 |
| Nodo della power board (stato dei 12 V) | EXT-21, 24 |
| Avvio dei nodi | ROS-44 |
| Salvataggio dei profili | ROS-46 |
| Esecutore autonomo | AUT-01, 02 |
| Health monitor (word di salute) | SUP-02, 08 |
| Supervisore | SUP-01, 03, 05, 06, 07 |
| Operatore | OPS-01 |

## Il file

[`FMEA.xlsx`](FMEA.xlsx) ha tre fogli: i guasti su cui il supervisore può agire, quelli fuori
dalla sua portata e le reazioni.

**Guasti: quelli su cui il supervisore può agire.** 53 righe, una per
componente e modo di guasto: il supervisore li copre, oppure potrebbe
cambiarne probabilità o rilevabilità anche se oggi non lo fa.

| Prefisso | Righe | Ambito |
| --- | --- | --- |
| `ROS-` | 32 | Software ROS 2: sensori, stima, comandi, rete, manipolatore |
| `EXT-` | 9 | Hardware: allagamento, DC-DC, accensione dei 12 V, manipolatore |
| `SUP-` | 8 | Guasti del supervisore stesso |
| `LEAK-` | 2 | Sensore di allagamento |
| `AUT-` | 2 | Autonomia |

Le righe sono ordinate per RPN, dal guasto più grave. Ogni riga ha:

| Colonne | Contenuto |
| --- | --- |
| Tipo, Componente, Problema, Causa, Effetti | Che cosa si guasta, perché e che cosa rischia il ROV |
| S, O, D, RPN | Gravità, occorrenza e rilevabilità (da 1 a 10) senza il supervisore; RPN = S × O × D |
| AP | Action Priority (H, M, L): che cosa affrontare prima. Si ricava da S, poi O, poi D, non dall'RPN, quindi una gravità alta resta H anche con un RPN basso |
| Reazione del supervisore | Che cosa fa il supervisore davanti al guasto |
| O res, D res, RPN res | Gli stessi punteggi con il supervisore attivo. La gravità non cambia; O scende se il supervisore impedisce il pericolo, D se ora il guasto si rileva |
| Failsafe | La reazione del terzo foglio che copre la riga |

Le colonne "Controllo" e "Azione" (come il guasto si rileva e che cosa fa il
ROV fuori dal supervisore) sono nascoste e si riaprono nel foglio. I punteggi
servono a ordinare i guasti, non sono probabilità: sono stimati
sull'esperienza con il ROV (prove, gare, guasti già visti).

**Fuori dal supervisore.** 33 righe sui guasti che il supervisore non può
cambiare: propulsori, alimentazione, scafo, tether, video, configurazione del
controllo e simili. Non servono alla tesi: sono state scritte perché il team
non aveva un'analisi dei guasti del ROV. Riguardano la sicurezza del ROV in
generale e saranno affrontate a parte. La colonna "Chi lo copre" dice che cosa
riduce il rischio al posto del supervisore.

**Failsafe: le reazioni.** Il terzo foglio dice per ogni reazione quando
scatta, che cosa fa, come si recupera e quali scenari la provano.

| Failsafe | Quando scatta | Scenari |
| --- | --- | --- |
| `FS_LEAK` | Leak rilevato | S03, S04 |
| `FS_WORD` | Word di salute non valida | S14 |
| `FS_NUCLEO` | Nucleo non attestata, anche per word scaduta | S02, S08, S12 |
| `FS_HOST` | Temperatura del computer di bordo oltre soglia | S12 |
| `FS_POWER` | Guasto di un DC-DC | S11 |
| `FS_PILOT` | Nessun comando valido dal joystick | S05, S07 |
| `FS_STATION` | Nessun heartbeat dalla stazione | S10 |
| `FS_NAV` | Navigazione non valida | S06 |
| `FS_AUTONOMY` | Esecutore autonomo fermo o non valido | S10 |
| Pre-arm | ARM senza Nucleo e pilota o con 12 V spenti | S01, S02, S15 |
| Pre-accensione | POWER_ON all'avvio, in emergenza o senza Nucleo | S02, S12 |
| Regola di recupero | Dopo ogni uscita non voluta da una modalità armata | S07, S10, S11, S13 |

Così ogni guasto si segue fino alla prova:

```text
riga FMEA → failsafe → transizione (docs/FSM.md) → proprietà e scenario (passo 2)
```
