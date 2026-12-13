# EVA Safety Supervisor

Tesi magistrale: progetto *model-based* del supervisore di sicurezza di EVA,
il ROV di PoliTOcean per la MATE ROV Competition.

Il supervisore decide in quale modalità può muoversi il ROV (disarmato, guida
del pilota, guida senza navigazione, autonomia, emergenza) e quando accendere o
spegnere i 12 V di propulsori e manipolatore. La logica è un modello
Simulink/Stateflow, provato prima come modello, poi come codice C++ generato,
poi sul processore del ROV e infine nel software di bordo.

```mermaid
flowchart LR
    IN["Salute del ROV,<br/>sensori, comandi"] --> S["Safety Supervisor<br/>decide la modalità"]
    S -- "permesso" --> P["Power Manager<br/>decide i 12 V"]
    S --> M["Chi muove il ROV"]
    P --> E["12 V accesi o spenti"]
```

## I passi

| Passo | Domanda |
| --- | --- |
| [1. FMEA](step/1_fmea/) | Quali guasti può avere il ROV e come deve reagire il supervisore? |
| [2. MIL](step/2_mil/) | Il modello è corretto? |
| [3. SIL](step/3_sil/) | Il codice generato fa ciò che fa il modello? |
| [4. PIL](step/4_pil/) | Sul processore del ROV cambia qualcosa? |
| [5. HIL](step/5_hil/) | Il supervisore, nel software di bordo e sull'hardware del ROV, si comporta come il modello? |

Ogni passo ha un README con le prove, come si riproducono e i risultati.

## Documenti

| File | Contenuto |
| --- | --- |
| [`docs/FSM.md`](docs/FSM.md) | Specifica del supervisore: ingressi, uscite, stati e transizioni |
| [`docs/SCENARIOS.md`](docs/SCENARIOS.md) | I 15 scenari black-box |
| [`docs/PARAMETERS_THRESHOLDS.md`](docs/PARAMETERS_THRESHOLDS.md) | I limiti di tempo dei segnali |

## Cartelle

| Cartella | Contenuto |
| --- | --- |
| [`step/`](step/) | Una cartella per ogni passaggio definito sopra |
| [`models/`](models/) | I tre modelli Simulink e i tipi |
| [`tests/scenarios/`](tests/scenarios/) | Gli scenari in YAML (per essere riprodotti su tutta la catena) |
| [`tools/`](tools/) | Gli script utilizzati |
| `verify_eva.m` | Lancia MIL e SIL (e PIL se il Raspberry è configurato) |
| `verify_pil.m` | Lancia solo la PIL |

## Requisiti

MATLAB R2025b con Simulink, Stateflow, Embedded Coder, Simulink Design
Verifier, Simulink Coverage, Simulink Check e Simulink Test, più il toolbox
`yaml` di Martin Koch (File Exchange 106765). Per PIL e HIL un Raspberry Pi 5
raggiungibile via SSH, con GCC, CMake e ROS 2 Jazzy.

## Licenza

GPL-3.0, vedi [`LICENSE`](LICENSE).
