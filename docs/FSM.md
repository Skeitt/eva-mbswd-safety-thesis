# Specifica del supervisore

Questa è la specifica della macchina a stati: dice che cosa il supervisore
riceve, che cosa decide e perché. È il riferimento delle prove: le attese degli
scenari e le proprietà dimostrate vengono da qui e dalla
[FMEA](../step/1_fmea/), non dal modello.

I modelli che la implementano sono in [`models/`](../models/); si costruiscono
con `tools/modeling/build_model.m` e si verificano con `verify_eva`.

- [Specifica del supervisore](#specifica-del-supervisore)
  - [1. Il compito](#1-il-compito)
  - [2. Architettura](#2-architettura)
  - [3. Ingressi e uscite](#3-ingressi-e-uscite)
    - [Ingressi di `eva_top`](#ingressi-di-eva_top)
    - [Uscite di `eva_top`](#uscite-di-eva_top)
    - [I comandi dell'operatore](#i-comandi-delloperatore)
    - [Tipi enumerati](#tipi-enumerati)
    - [Consensi dei comandi](#consensi-dei-comandi)
  - [4. La word di salute](#4-la-word-di-salute)
    - [Maschere, failsafe e permessi](#maschere-failsafe-e-permessi)
  - [5. Safety Supervisor: le modalità del veicolo](#5-safety-supervisor-le-modalità-del-veicolo)
    - [Gli stati](#gli-stati)
    - [Le transizioni, in ordine di priorità](#le-transizioni-in-ordine-di-priorità)
    - [Le scelte e perché](#le-scelte-e-perché)
    - [RESET e ripartenza](#reset-e-ripartenza)
  - [6. Power Manager: il ramo a 12 V](#6-power-manager-il-ramo-a-12-v)
    - [Il permesso del Safety](#il-permesso-del-safety)
    - [Gli stati](#gli-stati-1)
    - [Le transizioni](#le-transizioni)
    - [Guasto dei DC-DC: protezione automatica, riarmo manuale](#guasto-dei-dc-dc-protezione-automatica-riarmo-manuale)

## 1. Il compito

Il supervisore risponde a due domande, a ogni passo da 10 ms:

- **chi può muovere il ROV?** Nessuno (disarmato, avvio, emergenza), il pilota
  con o senza le assistenze di navigazione, oppure l'esecutore di una task
  autonoma;
- **il ramo a 12 V di propulsori e manipolatore può essere acceso?**

Quattro principi, tutti dalla FMEA, guidano le risposte:

1. **Ogni uscita non voluta da una modalità armata porta a DISARMED**, e per
   ripartire serve un nuovo ARM: il ritorno di un segnale non ridà mai la
   spinta da solo (FMEA ROS-28, il rischio più alto del catalogo).
2. **I 12 V si spengono solo per eventi certi**: acqua nel box, guasto misurato
   del computer di bordo, guasto di un DC-DC, comando dell'operatore.
   Un'informazione che non arriva (un nodo fermo, un messaggio scaduto) disarma
   ma non spegne, perché in gara uno spegnimento inutile costa la prova.
3. **I 12 V si accendono solo su comando dell'operatore**: il ramo è normalmente
   spento, e nessuna condizione lo riaccende da sola.
4. **Il modello non conta il tempo.** Timeout, filtri e freschezza dei segnali
   stanno nei nodi ROS 2; il modello riceve ingressi già qualificati e contiene
   solo la logica di stato.

## 2. Architettura

```mermaid
flowchart LR
    MON["Monitor della salute"] --> SUP["Supervisore<br/>codice generato"]
    STA["Stazione"] -- "comandi" --> SUP
    SEN["Sensore leak,<br/>power board"] --> SUP
    SUP -- "modalità" --> GATE["Nodi dei propulsori"]
    SUP -- "comando 12 V" --> PWR["Nodo power"]
```

| Componente | Compito |
| --- | --- |
| `eva_health_monitor` (nodo ROS 2) | Controlla freschezza e validità dei segnali e produce la word di salute e il guasto misurato del computer di bordo |
| Wrapper del nodo `eva_safety` | Trasforma le richieste ROS in comandi, filtra il leak, legge lo stato della power board, esegue il passo ogni 10 ms, pubblica le uscite |
| `HealthDecode` (nel modello) | Confronta la word con le maschere e ricava i failsafe e i permessi d'ingresso nelle modalità |
| **Safety Supervisor** (Stateflow) | Decide la modalità del veicolo; calcola il permesso per il ramo a 12 V e i consensi dei comandi |
| **Power Manager** (Stateflow) | Decide lo stato del ramo a 12 V e il comando della linea |
| Nodo power (`eva_power`) | Unico proprietario della linea GPIO: esegue il comando dei 12 V e riporta stato della linea e guasti dei DC-DC |

Separare la **qualificazione dei segnali** (il monitor decide se
un'informazione è affidabile) dalla **logica delle modalità** (la macchina decide che
cosa fare) è la struttura classica delle architetture di sicurezza. Nel modello
resta solo la politica delle maschere, cioè quali evidenze servono a ciascuna
modalità, che è un requisito da verificare.

Safety e Power girano nello stesso nodo, nello stesso passo: fra le due
macchine non c'è trasporto da sorvegliare.

**Esecuzione.** Passo discreto da 10 ms, al massimo una transizione per
campione, nessun timer, nessuna history, nessuna logica temporale nelle chart.
Ogni stato foglia ha un codice pubblico distinto.

## 3. Ingressi e uscite

### Ingressi di `eva_top`

| Ingresso | Tipo | Significato |
| --- | --- | --- |
| `health_status` | uint16 | Word di salute: un bit per ogni evidenza fresca ([§4](#4-la-word-di-salute)) |
| `leak_detected` | booleano | Acqua nel box, già confermata dal filtro del wrapper |
| `host_fault` | booleano | Guasto misurato del computer di bordo (oggi: temperatura della CPU sopra soglia); senza misura vale falso |
| `operator_cmd` | `OperatorCmd` | Comando dell'operatore, per un solo campione |
| `power_feedback` | `PowerFeedback` | Che cosa riporta il nodo power: NONE (nessun messaggio recente o linea di livello ignoto), OFF, ON, FAULT (guasto di un DC-DC) |

### Uscite di `eva_top`

| Uscita | Tipo | Significato |
| --- | --- | --- |
| `safety_state` | `SafetyState` | Modalità del veicolo |
| `power_state` | `PowerState` | Stato del ramo a 12 V |
| `power_enable_cmd` | `PowerEnableCmd` | Comando per il nodo power: NONE (non scrivere la linea), OFF, ON. È una richiesta logica, non una tensione misurata |
| `arm_ready`, `disarm_ready`, `reset_ready`, `autonomy_ready`, `takeover_ready` | booleani | Consensi dei comandi del Safety |
| `power_on_ready`, `power_off_ready` | booleani | Consensi dei comandi della Power |

### I comandi dell'operatore

| Comando | Va a | Effetto |
| --- | --- | --- |
| ARM | Safety | Da DISARMED a una modalità di guida, se ammesso |
| DISARM | Safety | Da una modalità armata a DISARMED; i 12 V restano accesi |
| RESET | Safety | Da EMERGENCY a DISARMED, se le cause sono rientrate |
| AUTONOMY | Safety | Da TELEOPERATED ad AUTONOMOUS, se ammesso |
| TAKEOVER | Safety | Da AUTONOMOUS alla guida del pilota |
| POWER_ON | Power | Accende il ramo a 12 V, se il Safety lo permette |
| POWER_OFF | Power | Spegne il ramo a 12 V; il Safety disarma al campione successivo |

Un solo ingresso per tutti i comandi rende impossibili, per costruzione, le
richieste simultanee: non servono regole di priorità fra RESET e ARM o fra ON e
OFF. Un comando che nello stato corrente non ha effetto è consumato, non
accodato. Il wrapper trasforma ogni richiesta accettata in esattamente un
campione di comando, scarta i duplicati e le richieste in coda da più di
250 ms, e rifiuta i codici non definiti prima che arrivino al modello.

### Tipi enumerati

Ogni segnale codificato ha un'enumerazione Simulink (`models/types/`, interi
a 8 bit), condivisa dai tre modelli ed esportata nel codice generato in
`eva_types.h`, che il wrapper include:

| Tipo | Valori |
| --- | --- |
| `SafetyState` | INIT 0, DISARMED 1, TELEOPERATED 2, DEGRADED 3, EMERGENCY 4, AUTONOMOUS 5 |
| `PowerState` | OFF 0, ON 1, FAULT 2, INIT 3 |
| `PowerPermissive` | WAIT 0, ALLOW 1, STOP 2, KEEP 3 |
| `PowerEnableCmd` | NONE 0, OFF 1, ON 2 |
| `PowerFeedback` | NONE 0, OFF 1, ON 2, FAULT 3 |
| `OperatorCmd` | NONE 0, ARM 1, DISARM 2, RESET 3, AUTONOMY 4, TAKEOVER 5, POWER_ON 6, POWER_OFF 7 |

Tre motivi: un segnale non si può collegare al posto di un altro di tipo
diverso (l'errore emerge alla compilazione del modello); ogni codice ha una sola
definizione, usata anche dal wrapper; il modello riceve solo valori validi.

### Consensi dei comandi

Un consenso vero dice: *se questo comando arriva al prossimo campione, con gli
ingressi invariati, avrà effetto*. Serve alla stazione per abilitare i pulsanti
senza ricopiare le regole della macchina.

| Consenso | Vero quando |
| --- | --- |
| `arm_ready` | DISARMED, pilota e Nucleo presenti, 12 V accesi |
| `disarm_ready` | In una modalità armata |
| `reset_ready` | EMERGENCY, niente acqua, nessun guasto dell'host, Nucleo presente |
| `autonomy_ready` | TELEOPERATED e requisiti dell'autonomia presenti |
| `takeover_ready` | AUTONOMOUS e pilota presente |
| `power_on_ready` | Ramo spento (OFF o FAULT) e permesso ALLOW |
| `power_off_ready` | Ramo acceso o in attesa all'avvio (ON o INIT) |

Le proprietà P9 e P10 ([passo 2](../step/2_mil/README.md#le-proprietà-dimostrate)) dimostrano che ogni
consenso coincide con l'effetto del suo comando. Il consenso resta una
previsione: decidono sempre le guardie, e la risposta vera arriva nel messaggio
di stato.

## 4. La word di salute

Ogni bit vale **1 se l'evidenza è fresca e valida, 0 se non è attestata**. La
word porta solo evidenze di *vitalità*, cioè segnali per cui l'assenza stessa è
il problema. Le soglie sono in
[`PARAMETERS_THRESHOLDS.md`](PARAMETERS_THRESHOLDS.md).

| Bit | Nome | Vale 1 quando |
| --- | --- | --- |
| 0 | NUCLEO_OK | Seriale con la Nucleo aperta e heartbeat della sessione corrente fresco |
| 1 | PILOT_OK | Comandi validi dal joystick negli ultimi 3 s |
| 2 | NAV_OK | Stima di stato fresca e finita, con IMU e barometro freschi e validi |
| 3 | AUTONOMY_OK | Esecutore autonomo vivo, con tutti gli ingressi della task validi |
| 4 | STATION_OK | Heartbeat della stazione ricevuto da meno di 5 s |

I bit 5–15 sono riservati: una word che li accende è **non valida** e conta
come word persa. Se la word manca o è scaduta, il wrapper passa 0.

**Eventi e informazioni perse.** Le *misure di eventi* (acqua nel box, guasto
dell'host, guasto dei DC-DC) non passano dalla word: sono ingressi diretti,
così agiscono anche se il monitor è fermo. La differenza è voluta. Un bit a 0
è un'informazione persa, e porta al massimo in DISARMED con i 12 V accesi; un
evento misurato è una certezza, e può spegnere i 12 V.

### Maschere, failsafe e permessi

`HealthDecode` ricava dalla word due gruppi di segnali, con ruoli distinti
(come le pagine *Failsafes* e *Pre-arm checks* di ArduSub):

- i **failsafe** sono motivi per *uscire* da una modalità: uno per bit, più la word
  non valida, con gli stessi nomi del foglio Failsafe della FMEA;
- i **ready** sono permessi per *entrare* in una modalità.

| Segnale | Vero quando | Serve a |
| --- | --- | --- |
| `failsafe_word` | Un bit riservato è a 1 | Disarmare |
| `failsafe_nucleo`, `failsafe_pilot`, `failsafe_nav`, `failsafe_autonomy`, `failsafe_station` | Il bit corrispondente è a 0 | Uscire dalle modalità che lo richiedono |
| `ready_core` | Word valida e Nucleo presente | Uscire da INIT, RESET, accendere i 12 V |
| `ready_manual` | Core e pilota | ARM, TAKEOVER, restare nella guida manuale |
| `ready_auto` | Core, navigazione, autonomia e stazione | Entrare e restare in AUTONOMOUS |

Ogni ready contiene il core e richiede la word valida. `ready_auto` non
contiene il pilota: una task autonoma può proseguire senza joystick, purché la
stazione resti collegata. Le maschere sono parametri del modello, non logica
nelle chart.

## 5. Safety Supervisor: le modalità del veicolo

### Gli stati

```text
Safety Supervisor
└── MODE: decide la modalità
    ├── INIT                     avvio: si aspetta la scheda Nucleo
    ├── NORMAL
    │   ├── DISARMED             veicolo inerte, propulsori in neutro
    │   └── ARMED                richiede i 12V
    │       ├── MANUAL           guida del pilota
    │       │   ├── TELEOPERATED   guida completa, assistenze disponibili
    │       │   └── DEGRADED       guida senza navigazione, assistenze spente
    │       └── AUTONOMOUS       task autonoma
    └── EMERGENCY                acqua o guasto dell'host: i 12V vengono spenti
```

| Modalità | Chi comanda i propulsori |
| --- | --- |
| INIT, DISARMED, EMERGENCY | Nessuno: neutro |
| TELEOPERATED | Il pilota, con le assistenze |
| DEGRADED | Il pilota, senza assistenze |
| AUTONOMOUS | L'esecutore autonomo |

NORMAL, ARMED e MANUAL sono contenitori: servono a scrivere una volta le
transizioni comuni. In Stateflow le transizioni di un contenitore si valutano
prima di quelle dei figli, quindi **le cause protettive vengono sempre prima
dei comandi**.

### Le transizioni, in ordine di priorità

| # | Da | Condizione | A |
| --- | --- | --- | --- |
| 1 | Avvio | Acqua o guasto dell'host | EMERGENCY |
| 2 | Avvio | Altrimenti | INIT |
| 3 | INIT | Acqua o guasto dell'host | EMERGENCY |
| 4 | INIT | `ready_core` | DISARMED |
| 5 | NORMAL | Acqua o guasto dell'host | EMERGENCY |
| 6 | ARMED | DISARM, oppure 12 V non accesi, oppure word non valida, oppure Nucleo persa | DISARMED |
| 7 | MANUAL | Pilota perso | DISARMED |
| 8 | DISARMED | ARM con `ready_manual` e 12 V accesi | MANUAL (vedi 9) |
| 9 | Ingresso in MANUAL | Con navigazione / senza | TELEOPERATED / DEGRADED |
| 10 | TELEOPERATED | Navigazione persa | DEGRADED |
| 11 | TELEOPERATED | AUTONOMY con `ready_auto` | AUTONOMOUS |
| 12 | DEGRADED | Navigazione tornata | TELEOPERATED |
| 13 | AUTONOMOUS | TAKEOVER con `ready_manual` | MANUAL (vedi 9) |
| 14 | AUTONOMOUS | Stazione, navigazione o esecutore persi | DISARMED |
| 15 | EMERGENCY | RESET senza acqua, senza guasto dell'host e con `ready_core` | DISARMED |

### Le scelte e perché

- **DEGRADED: si guida, ma senza assistenze.** Senza IMU, barometro o stima il
  pilota resta al comando, ma controllore e stabilizzazione non possono funzionare. È lo standard usato anche in ArduSub.
- **Si può armare senza navigazione**, direttamente in DEGRADED: la guida
  manuale richiede solo Nucleo e joystick (PILOT_OK).
- **Perdita del pilota o della Nucleo: DISARMED, non una modalità degradata.** Senza joystick nessuno guida; senza Nucleo nessuno attesta il neutro degli ESC.
  Si disarma con i 12 V accesi (se appunto si era già nella situazione di ARMED), e il ritorno del segnale richiede un nuovo ARM.
- **Autonomia persa → DISARMED.** Se l'autonomia si ferma, il ROV non passa da solo al pilota: il pilota potrebbe non essere pronto o avere lo stick fuori
  dal neutro. Va in DISARMED e il pilota riprende la guida con ARM.
- **L'autonomia non richiede il pilota ma richiede la stazione.** Se cade il
  solo joystick la task prosegue, perché dalla stazione l'operatore vede il ROV
  e può comandare DISARM o POWER_OFF. Se cade la stazione per 5 s il veicolo
  disarma: nessuna task prosegue senza una stazione da cui fermarla.
- **L'autonomia parte da TELEOPERATED**, non da DISARMED: nelle task della
  gara il pilota porta il ROV in posizione e poi passa il controllo. Da
  DEGRADED non parte, perché richiede la navigazione.
- **comando TAKEOVER solo volontario e solo con il pilota presente**: senza pilota non
  c'è nessuno a cui passare il controllo, e il comando è ignorato. Con il
  pilota presente il TAKEOVER prevale sulla perdita dell'autonomia.
- **Guasto DC-DC e POWER_OFF non sono emergenze**: la Power ha già tolto i 12V e il Safety disarma al campione successivo, per mancanza di alimentazione. Si riparte con POWER_ON e ARM, senza RESET.
- **Acqua e guasto dell'host sono emergenze da ogni stato**, avvio compreso: sono eventi misurati, e spengono i 12 V nello stesso campione.

### RESET e ripartenza

RESET richiede che l'acqua e il guasto dell'host siano rientrati e che il
Nucleo sia presente; riporta sempre in DISARMED e **non riaccende i 12 V**.
Dopo un'emergenza la ripartenza è sempre RESET → POWER_ON → ARM: tre comandi distinti, nessuna ripresa automatica.

## 6. Power Manager: il ramo a 12 V

Il ramo a 12 V è l'enable comune dei tre moduli DC-DC che alimentano i
propulsori e il manipolatore. Spegnerlo non spegne il Raspberry, la Nucleo né i
sensori: il supervisore continua a leggere il leak, pubblicare lo stato e
accettare comandi.

### Il permesso del Safety

Il Safety passa alla Power un permesso a quattro valori:

| Permesso | Quando | Effetto sulla Power |
| --- | --- | --- |
| **WAIT** | Safety in INIT: non ha ancora deciso | Resta in attesa; non accende né spegne |
| **ALLOW** | Modalità normale con la Nucleo | POWER_ON accende; il ramo può restare acceso |
| **KEEP** | Modalità normale senza la Nucleo (o word persa) | Non si accende, ma se è acceso resta acceso |
| **STOP** | EMERGENCY | Spegne |

La Nucleo serve **per accendere, non per restare accesi**: senza nessuno che
attesti il neutro degli ESC non si accende, ma perdere quell'informazione non è
un evento certo e non spegne. Un solo segnale a quattro valori, invece di due
booleani, esclude per costruzione le combinazioni senza senso.

### Gli stati

| Stato | Comando della linea | Significato |
| --- | --- | --- |
| INIT | NONE | All'avvio: il modello non ha ancora deciso e la linea resta com'è |
| OFF | OFF | Spento dall'operatore, dall'emergenza o all'avvio a freddo |
| ON | ON | Acceso |
| FAULT | OFF | Spento per un guasto dei DC-DC; serve un POWER_ON per riprovare |

OFF e FAULT sono elettricamente uguali, ma il fault ci indica esplicitamente un problema ai dc-dc (per safety, stazione ed eventuali log);

### Le transizioni

| # | Da | Condizione (in ordine di priorità) | A | Caso |
| --- | --- | --- | --- | --- |
| 1 | Avvio | Sempre | INIT | |
| 2 | INIT | Guasto riportato | FAULT | Guasto già presente al riavvio |
| 3 | INIT | Permesso STOP o POWER_OFF | OFF | Emergenza all'avvio, operatore |
| 4 | INIT | Permesso ALLOW o KEEP e linea riportata alta | ON | **Adozione**: dopo un riavvio del supervisore la linea già accesa resta accesa |
| 5 | INIT | Permesso ALLOW o KEEP e linea riportata bassa | OFF | Avvio a freddo |
| 6 | ON | Guasto riportato | FAULT | Guasto dei DC-DC |
| 7 | ON | Permesso STOP o POWER_OFF | OFF | Emergenza, operatore |
| 8 | OFF | POWER_ON con permesso ALLOW | ON | Accensione |
| 9 | FAULT | POWER_ON con permesso ALLOW | ON | Riarmo manuale dopo un guasto |

**Perché uno stato INIT.** Dopo un riavvio del supervisore il Safety può
decidere prima che arrivi il primo messaggio del nodo power; passare subito a
OFF spegnerebbe i 12 V senza motivo. La Power aspetta quindi di sapere com'è la
linea e la adotta.

**Accensione sempre manuale.** Un'accensione automatica metterebbe eliche e
manipolatore sotto tensione appena la Nucleo risponde, per esempio mentre il
ROV è maneggiato a bordo vasca, e dopo ogni RESET (IEC 60204-1, ISO 14118:
nessun riavvio da solo al ripristino delle condizioni). Procedura di avvio:
tether collegato → attesa di DISARMED → POWER_ON → ARM.

### Guasto dei DC-DC: protezione automatica, riarmo manuale

Al guasto il supervisore toglie i 12 V nello stesso campione e disarma al
successivo; il riarmo del ramo è lasciato all'operatore, con POWER_ON. Un riarmo
automatico non risparmierebbe l'intervento (il riarmo del veicolo è comunque
manuale), spegnerebbe la propulsione in un istante non scelto dal pilota e, con
un guasto persistente, richiederebbe contatori e tempi che la macchina non ha.
I moduli hanno già un proprio riavvio dopo sovracorrente e sovratemperatura,
che con l'enable basso non riaccende il ramo.

Un POWER_ON da FAULT è accettato anche con il guasto ancora riportato: il ramo
si riaccende e, se il guasto persiste, torna in FAULT al campione successivo.
Non esiste quindi un blocco permanente, e ogni tentativo è un comando esplicito.

Il guasto lo qualifica il nodo power, leggendo via PMBus i registri di stato
dei tre moduli (power good, modulo spento, sovratensione, sovracorrente,
sottotensione d'ingresso, sovratemperatura), con un intervallo di attesa dopo
ogni accensione. Il modello ne riceve solo il valore FAULT di `power_feedback`.
