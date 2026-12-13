# Limiti di tempo

Il modello non conta il tempo: i limiti stanno nei nodi ROS 2 intorno al
supervisore. Un segnale più vecchio del suo limite non vale più (alla soglia
esatta è già scaduto).

| Che cosa controlla | Limite | Chi lo applica |
| --- | --- | --- |
| Heartbeat della Nucleo (NUCLEO_OK) | 200 ms | `eva_health_monitor` |
| Ultimo comando valido del joystick (PILOT_OK) | 3 s | `eva_health_monitor` |
| Campione dell'IMU (NAV_OK) | 250 ms | `eva_health_monitor` |
| Campione del barometro (NAV_OK) | 250 ms | `eva_health_monitor` |
| Stato stimato (NAV_OK) | 250 ms | `eva_health_monitor` |
| Messaggio di vita dell'esecutore autonomo (AUTONOMY_OK) | 250 ms | `eva_health_monitor` |
| Heartbeat della stazione (STATION_OK) | 5 s | `eva_health_monitor` |
| Misura della temperatura della CPU (`host_fault`) | 5 s | `eva_health_monitor` |
| Conferma del leak: 5 letture bagnate di fila a 5 Hz | circa 1 s | Wrapper `eva_safety` |
| Word di salute ricevuta dal supervisore | 250 ms | Wrapper `eva_safety` |
| Comando dell'operatore in coda | 250 ms | Wrapper `eva_safety` |
| Stato della power board | 1 s | Wrapper `eva_safety` |
| Attesa dopo l'accensione dei 12 V prima di giudicare i guasti DC-DC | 1 s | Nodo power |
| Stato del supervisore letto dai nodi operativi | 250 ms | Gate dei nodi |
| Comando del joystick prima di riportare gli stick a zero | 250 ms | Nodo dei comandi |
| Richiesta di spinta ai propulsori | 250 ms | Nodo dei propulsori |
| Comando ai propulsori prima di mandare il neutro | 250 ms | Bridge della Nucleo |
| Rinnovo dei comandi di polso e pinza | 250 ms | Nodo del manipolatore |
| Pacchetto dal Raspberry prima di portare i PWM al neutro | 250 ms | Firmware della Nucleo |

Tutti i valori vanno ancora provati e confermati, anche se con questi sono già
state fatte prove sul ROV. In particolare i limiti della Nucleo, della
navigazione e della word ricevuta dal supervisore decidono quanto può durare un
blocco del Raspberry prima che il ROV venga disarmato. Il timeout del firmware
della Nucleo è stato provato al banco e porta i propulsori al neutro.
