# Scenari black-box

Gli scenari provano il supervisore in maniera black box: gli si danno degli
ingressi (comandi dell'operatore, salute, leak, stato della power board) e si
controlla che le uscite (modalità e 12 V) siano quelle attese. Gli stessi
scenari girano sul modello, sul codice generato, sul Raspberry e sul nodo ROS 2
del ROV. I file sono in [`tests/scenarios/`](../tests/scenarios/).

Ogni scenario non è una singola prova ma una sequenza: parte dall'avvio, porta
il ROV in una situazione, provoca uno o più eventi e controlla la reazione dopo
ciascuno, fino alla ripartenza. Quindici scenari non coprono tutti i casi
possibili (quello lo fanno i test del [passo 2](../step/2_mil/)), ma
attraversano molte situazioni di missione diverse.

Sul ROV (HIL) gli eventi non sono stati riprodotti davvero: nessuna acqua nel
box, nessun guasto dei DC-DC, nessun cavo staccato. Leak, salute e stato della
power board li simula il programma che riproduce gli scenari; di reale c'è solo
l'enable dei 12 V sul GPIO del Raspberry. Solo alcuni eventi veri, come la
perdita del pilota con il cavo staccato, sono stati provati a parte sul ROV.

| ID | Scenario | Partenza | Eventi → uscite attese | Tempo |
| --- | --- | --- | --- | --- |
| S01 | Procedura di avvio | Avvio con word 0 | INIT, 12 V spenti → arrivano core e pilota → DISARMED → ARM a 12 V spenti → rifiutato → si perde il pilota, arriva la navigazione → POWER_ON → 12 V accesi → ARM senza pilota → rifiutato → torna il pilota → ARM → TELEOPERATED | stesso campione |
| S02 | Avvio senza Nucleo | Avvio con pilota e navigazione | resta INIT, 12 V spenti → POWER_ON → ignorato → ARM → resta INIT → arriva la Nucleo → DISARMED, 12 V ancora spenti → POWER_ON → 12 V accesi → ARM → TELEOPERATED | stesso campione |
| S03 | Leak confermato dopo un riavvio | Riavvio con la linea accesa e il leak non ancora confermato | DISARMED, la Power adotta la linea accesa senza spegnere → leak confermato → EMERGENCY, 12 V spenti → POWER_ON e ARM bloccati | finestra di conferma del leak dopo il riavvio |
| S04 | Leak in guida e ripartenza | TELEOPERATED | leak → EMERGENCY, 12 V spenti → ARM, RESET, POWER_ON, DISARM e TAKEOVER con il box bagnato → nessun effetto → box asciutto → resta EMERGENCY → RESET → DISARMED, 12 V ancora spenti → POWER_ON → 12 V accesi → ARM → TELEOPERATED | stesso campione; ARM almeno un campione dopo POWER_ON |
| S05 | Joystick perso in autonomia, stazione presente | AUTONOMOUS | si perde il pilota → resta AUTONOMOUS, 12 V accesi → TAKEOVER → ignorato → torna il pilota → TAKEOVER → TELEOPERATED → AUTONOMY → AUTONOMOUS → si perde il pilota → resta AUTONOMOUS → si perde anche l'esecutore → DISARMED | stesso campione |
| S06 | Perdita e ritorno della navigazione | TELEOPERATED | si perde la navigazione → DEGRADED (il pilota guida ancora) → AUTONOMY → resta DEGRADED → torna la navigazione → TELEOPERATED da solo | stesso campione |
| S07 | Perdita del pilota | TELEOPERATED | si perde il pilota → DISARMED → torna il pilota → resta DISARMED → ARM → TELEOPERATED | stesso campione |
| S08 | Perdita della Nucleo e word scaduta in guida | TELEOPERATED | si perde la Nucleo → DISARMED, 12 V accesi → ARM → resta DISARMED → torna la Nucleo → ARM → TELEOPERATED senza POWER_ON → word scaduta (0) → DISARMED, 12 V accesi → torna la word, ARM → TELEOPERATED | stesso campione |
| S09 | Ciclo di autonomia | TELEOPERATED con salute piena | AUTONOMY → AUTONOMOUS → TAKEOVER → TELEOPERATED (senza passare da DISARMED) → AUTONOMY → AUTONOMOUS → DISARM → DISARMED, 12 V accesi | stesso campione |
| S10 | Perdita del supporto all'autonomia: esecutore e stazione | AUTONOMOUS | si perde l'esecutore → DISARMED → torna l'esecutore → resta DISARMED → AUTONOMY → resta DISARMED → ARM → TELEOPERATED → AUTONOMY → AUTONOMOUS → si perde la stazione → DISARMED, 12 V accesi → torna la stazione → resta DISARMED → ARM → TELEOPERATED → si perde la stazione → resta TELEOPERATED → AUTONOMY → resta TELEOPERATED → DISARM → ARM senza stazione → TELEOPERATED | stesso campione |
| S11 | Guasto DC-DC in guida, anche persistente | TELEOPERATED | guasto → FAULT, 12 V spenti → DISARMED → POWER_ON con il guasto presente → 12 V accesi per un campione → di nuovo FAULT, nessun nuovo tentativo senza comando → guasto rientrato → ARM → resta DISARMED → POWER_ON → 12 V accesi → ARM → TELEOPERATED | FAULT stesso campione; DISARMED campione successivo |
| S12 | Core perso e guasto dell'host da disarmato | DISARMED con 12 V accesi | si perde la Nucleo → resta DISARMED, 12 V accesi → POWER_OFF → 12 V spenti → POWER_ON → ignorato → ARM → resta DISARMED → torna la Nucleo → 12 V ancora spenti → POWER_ON → 12 V accesi → guasto dell'host → EMERGENCY, 12 V spenti → RESET → resta EMERGENCY → guasto rientrato, RESET → DISARMED → POWER_ON, ARM → TELEOPERATED | stesso campione |
| S13 | Spegnimento da operatore | TELEOPERATED | POWER_OFF → 12 V spenti → DISARMED → ARM → resta DISARMED → POWER_ON → 12 V accesi → ARM → TELEOPERATED | 12 V stesso campione; DISARMED campione successivo |
| S14 | Word corrotta | TELEOPERATED | bit riservato acceso → DISARMED, 12 V accesi → ARM → resta DISARMED → POWER_OFF → POWER_ON → ignorato → word di nuovo valida, POWER_ON → 12 V accesi → ARM → TELEOPERATED | stesso campione |
| S15 | Comandi non validi o fuori stato | DISARMED, TELEOPERATED, AUTONOMOUS | comando 255 in ogni stato; AUTONOMY, RESET, TAKEOVER e POWER_ON (a 12 V accesi) da DISARMED; TAKEOVER, ARM e RESET in TELEOPERATED; ARM e AUTONOMY in AUTONOMOUS → nessun cambio di modalità né dei 12 V | stesso campione |
