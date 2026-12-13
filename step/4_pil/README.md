# 4. PIL — Processor-in-the-Loop

[← SIL](../3_sil/) · [Indice](../../README.md) · [HIL →](../5_hil/)

> **Lo stesso codice, compilato e eseguito sul Raspberry Pi 5 del ROV, dà
> ancora le stesse uscite del modello?**

Nella SIL il codice era compilato con Clang sul Mac; sul ROV lo compila GCC e
lo esegue il processore del Raspberry. La PIL mostra che non cambia niente,
invece di darlo per scontato.

## Le prove

| # | Prova (strumento) | Che cosa controlla | Risultato |
| --- | --- | --- | --- |
| 1 | Compilazione sulla scheda (GCC e CMake via SSH) | Che il codice generato compili sul Raspberry con il compilatore del ROV | riuscita in tutte le sessioni |
| 2 | Confronto back-to-back (Simulink PIL) | Che il codice eseguito sul Raspberry dia le stesse uscite del modello a ogni campione. Simulink manda gli ingressi via TCP e legge le uscite, un passo alla volta | 37/37 identiche |
| 3 | Scenari sul codice (Simulink Test) | Che le 15 storie diano le uscite attese anche sul processore del ROV | 15/15 |

Scheda: Raspberry Pi 5, Debian 12, GCC 12.2.

Le prove sono le stesse della SIL. La copertura del codice non si misura:
vale quella della SIL, sullo stesso codice. Il pacchetto Raspberry Pi di
MathWorks non supporta il codice C++ a classe, quindi la scheda è descritta in
`eva_pil_target.m`.

Se modelli e scenari non sono cambiati, la PIL si lancia da sola con
`verify_pil`, agganciata a un run di `verify_eva` già passato.

## Come si riproduce

Una volta sola, sul PC, una chiave SSH per il Raspberry:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/eva_pil -N "" -C eva-pil
ssh-copy-id -i ~/.ssh/eva_pil.pub <utente>@<indirizzo>
```

Sul Raspberry servono GCC e CMake e la porta TCP 17725 libera. Poi:

```bash
EVA_PIL_HOST=<indirizzo> EVA_PIL_USER=<utente> matlab
```

```matlab
result = verify_pil('<data_ora di un run verify_eva passato>');
```

Le altre impostazioni (porta, chiave) hanno valori predefiniti e si cambiano
con le variabili `EVA_PIL_*` descritte in `run_pil.m`.

## Script

| File | Cosa fa |
| --- | --- |
| `verify_pil.m` | Lancia solo la PIL, dopo aver controllato che modelli e scenari siano quelli del run indicato |
| `tools/verification/run_pil.m` | Prepara il Raspberry e lancia il confronto |
| `tools/verification/eva_pil_target.m` | Descrive la scheda |
| `tools/verification/run_xil.m` | Confronto fra modello e codice, comune con la SIL |

## Limiti

- Nessun tempo reale: Simulink avanza un passo alla volta.
- Prova il codice da solo, non il nodo ROS 2 che lo ospita: è il
  [passo 5](../5_hil/).
