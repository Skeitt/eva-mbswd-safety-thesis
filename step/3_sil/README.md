# 3. SIL — Software-in-the-Loop

[← MIL](../2_mil/) · [Indice](../../README.md) · [PIL →](../4_pil/)

> **Il codice C++ generato dal modello si comporta esattamente come il
> modello?**

Sul ROV non gira il modello ma il codice che Embedded Coder genera da esso. Se
il codice si comporta come il modello, quello che il [passo 2](../2_mil/) ha
dimostrato vale anche per il codice.

## Le prove

| # | Prova (strumento) | Che cosa controlla | Risultato |
| --- | --- | --- | --- |
| 1 | Generazione del codice (Embedded Coder) | Che dai tre modelli esca codice C++ compilabile per il processore del ROV (ARM a 64 bit) | passed |
| 2 | Confronto back-to-back (Simulink SIL) | Che modello e codice, con gli stessi ingressi, diano le stesse 10 uscite a ogni campione. Ogni prova gira due volte, sul modello e sul codice compilato sul PC | 45/45 identiche |
| 3 | Scenari sul codice (Simulink Test) | Che le 15 storie diano le uscite attese anche sul codice, non solo uguali al modello | 15/15 |
| 4 | Copertura del codice (Simulink Coverage) | Che le prove abbiano eseguito ogni riga e ogni decisione del codice generato | 100% su Safety e Power; `eva_top` 14/14, di cui 4 giustificati |

Le prove del confronto sono i 30 test MC/DC del passo 2, che attraversano
tutta la logica, e i 15 scenari. I 4 statement giustificati di `eva_top`
copiano ingressi e uscite: girano a ogni passo, ma stanno in un file che lo
strumento non misura.

Il codice è C++ a classe (`eva_top` con il metodo `step()`). Stati e comandi
sono tipi enumerati esportati in `eva_types.h`, che il nodo ROS 2 usa così
com'è.

## Come si riproduce

È l'ultima parte di `verify_eva`, lo stesso comando del passo 2. Il codice
generato resta nella cartella del run, in `codegen/`.

Per portarlo nel software di bordo si copia la cartella `codegen/` del run nel
pacchetto `eva_safety` di `eva_ros2`. Con il codice vengono scritti anche gli
hash dei file copiati: un test del pacchetto li ricontrolla, quindi il codice
non si può modificare a mano.

## Script

| File | Cosa fa |
| --- | --- |
| `tools/verification/run_sil.m` | Lancia la SIL |
| `tools/verification/run_xil.m` | Confronto fra modello e codice, comune a SIL e PIL |

## Limiti

- Compilatore e sistema non sono quelli del ROV: è il [passo 4](../4_pil/).
- Nessun tempo reale e nessun ROS: è il [passo 5](../5_hil/).
