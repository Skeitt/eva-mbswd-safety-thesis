# 2. MIL — Model-in-the-Loop

[← FMEA](../1_fmea/) · [Indice](../../README.md) · [SIL →](../3_sil/)

> **Il modello è costruito bene, fa quello che deve e non fa mai quello che non
> deve?**

Si prova il **modello** (`models/`) simulato sul PC. Le uscite attese non si
ricavano facendo girare il modello, altrimenti si dimostrerebbe solo che il
modello fa ciò che fa: vengono dalla FMEA e dalla
[specifica](../../docs/FSM.md).

## Le prove

| # | Prova (strumento) | Che cosa controlla | Risultato |
| --- | --- | --- | --- |
| 1 | Compilazione dei modelli (Update Diagram di Simulink) | Che tipi, collegamenti e tempi del modello siano coerenti. Se non compila, le altre prove non partono | passed |
| 2 | Regole di modellazione MAB/MAAB (Simulink Check) | Che il modello rispetti le regole per essere leggibile e generare codice | 160/160 su 5 ambiti |
| 3 | Test generati, MC/DC (Simulink Design Verifier) | Che ogni condizione scritta nel modello serva davvero. Lo strumento crea da solo test che cambiano una condizione alla volta e controlla che l'esito cambi: se non cambia, quella condizione non fa niente | 331/331 obiettivi, 30 test |
| 4 | Copertura dei test (Simulink Coverage) | Che i test della prova 3 abbiano attraversato tutta la logica. Uno strumento diverso li riesegue e segna ogni parte toccata: non deve restare niente di non toccato | piena su Safety e Power |
| 5 | Logica morta (Design Verifier) | Che non ci sia logica che non può mai scattare | 0 |
| 6 | Obiettivi di accettazione (Design Verifier) | Che ogni comportamento promesso dalla specifica possa succedere davvero. Per ognuno lo strumento cerca una sequenza di ingressi che ci arrivi: basta trovarne una | 110/110 |
| 7 | Proprietà (Design Verifier) | Che le regole di sicurezza non si possano violare in nessun modo. Lo strumento cerca una sequenza di ingressi che violi la regola, fra tutte quelle possibili: se non la trova, la regola vale **sempre**. È una dimostrazione, non un test | 13/13 dimostrate |
| 8 | Scenari black-box (Simulink Test) | Che le 15 storie di [`docs/SCENARIOS.md`](../../docs/SCENARIOS.md) diano le uscite attese | 15/15 |

La prova 3 non prova tutte le combinazioni: per ogni condizione cerca un test
in cui cambia solo lei e cambia l'esito. Per "ARM con Nucleo e pilota" le
combinazioni sono 8, ne bastano 4:

| ARM | Nucleo | Pilota | Esito | Dimostra che |
| --- | --- | --- | --- | --- |
| sì | sì | sì | armato | la transizione scatta |
| no | sì | sì | rifiutato | l'ARM conta |
| sì | no | sì | rifiutato | la Nucleo conta |
| sì | sì | no | rifiutato | il pilota conta |

Gli stessi test sono poi gli stimoli della SIL.

Le prove 6 e 7 si completano: la 6 dice che un comportamento *può* succedere,
la 7 che un altro *non succede mai*.

## Le proprietà dimostrate

"Top" è il modello `eva_top`, che contiene Safety e Power insieme.

| | Proprietà | Modello |
| --- | --- | --- |
| P1 | Con un leak il supervisore è in EMERGENCY nello stesso campione. | Safety |
| P2 | Con un leak il comando dei 12 V è OFF nello stesso campione. | Top |
| P3 | Da EMERGENCY non si torna a guidare senza passare da DISARMED. | Safety |
| P4 | Si entra in una modalità armata solo con il comando ARM. | Safety |
| P5 | I 12 V si accendono solo con POWER_ON, o adottando una linea già accesa al riavvio. | Top |
| P6 | Ogni modalità di guida vale solo con la salute che richiede. | Safety |
| P7 | Il permesso passato alla Power dipende solo da modalità e salute. | Safety |
| P8 | I 12 V sono accesi solo fuori da INIT ed EMERGENCY, e si accendono solo con la Nucleo. | Top |
| P9 | Il consenso di un comando del Safety è vero se e solo se quel comando avrà effetto. | Safety |
| P10 | Lo stesso per POWER_ON e POWER_OFF. | Power |
| P11 | Il comando dei 12 V dipende solo dallo stato della Power. | Power |
| P12 | Con un guasto dell'host il supervisore è in EMERGENCY nello stesso campione. | Safety |
| P13 | I 12 V si spengono solo per leak, guasto dell'host, guasto DC-DC o POWER_OFF, mai per un'informazione persa. | Top |

Ogni proprietà viene dalla FMEA o dai principi della
[specifica](../../docs/FSM.md#1-il-compito): P1, P2 e P12 dalle emergenze, P3 e
P4 dalla regola del riarmo, P5, P8 e P13 dall'accensione e dallo spegnimento
dei 12 V, P9 e P10 dai pulsanti della stazione.

## Come si riproduce

In MATLAB, dalla cartella principale:

```matlab
addpath('tools/modeling'); r = build_model;   % solo dopo una modifica ai modelli
result = verify_eva;
```

`verify_eva` esegue tutte le prove del MIL e poi la SIL.
Il risultato va in `artifacts/verification/eva_top/<data_ora>/`: un riepilogo
in `summary.html` e gli hash di modelli, script e scenari in `manifest.json`.
Il verdetto è `passed` solo se ogni prova passa senza warning.

## Script

| File | Cosa fa |
| --- | --- |
| `verify_eva.m` | Lancia tutte le prove e scrive il riepilogo |
| `tools/modeling/build_model.m` | Costruisce i tre modelli |
| `tools/verification/run_mab_checks.m` | Prova 2 |
| `tools/verification/run_sldv.m` | Prove 3, 4 e 5 |
| `tools/verification/run_*acceptance*.m` | Prova 6 |
| `tools/verification/run_property_proving.m` | Prova 7 |
| `tools/verification/run_scenarios.m` | Prova 8 |

## Limiti

- Non dice se il codice generato si comporta come il modello: è il
  [passo 3](../3_sil/).
- Il modello non contiene tempi: i limiti di tempo stanno nei nodi ROS 2
  ([`docs/PARAMETERS_THRESHOLDS.md`](../../docs/PARAMETERS_THRESHOLDS.md)).
