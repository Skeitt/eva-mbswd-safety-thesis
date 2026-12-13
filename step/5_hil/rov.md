# 5b. Prove sul ROV

[← Wrapper e HIL dell'enable](wrapper_enable.md) · [HIL](README.md)

> **Con tutto il software di bordo, i sensori e la stazione veri, il
> supervisore comanda 12 V e propulsori come previsto?**

La [HIL dell'enable](wrapper_enable.md) prova il nodo con ingressi simulati.
Qui gira tutto il sistema: il ROV in acqua, la stazione di controllo con il
controller del pilota, la word di salute costruita dai nodi veri, il nodo
power che legge i DC-DC e comanda i 12 V, i nodi dei propulsori che obbediscono
allo stato del supervisore.

## Shadow mode

Prima di dare il comando al supervisore lo si è fatto girare **in parallelo**
al software esistente, che continuava a comandare motori e 12 V. Il
supervisore riceveva gli ingressi reali e le richieste dell'operatore,
decideva e registrava, senza comandare niente. Lo scopo era confrontare le due
decisioni sugli stessi eventi e trovare i problemi di integrazione senza
rischi per il ROV. Le prove A, B e C sotto sono state fatte prima così, poi
con il supervisore al comando.

## Le prove

Il supervisore comanda: i nodi dei propulsori e del manipolatore seguono il
suo stato, il nodo power esegue il suo comando dei 12 V, ARM e DISARM passano
solo da lui. Le prove vengono dai guasti più gravi della FMEA e si fanno a
mano, con il pilota alla stazione come in gara.

| # | Prova | Che cosa si fa | Che cosa deve succedere |
| --- | --- | --- | --- |
| A | Avvio e comandi | POWER_ON, ARM, qualche secondo di guida, DISARM, POWER_OFF dalla stazione | Ogni comando ha effetto al passo successivo: stato, 12 V e pulsanti abilitati cambiano come previsto |
| B | Leak in guida | Con il ROV armato si simula un leak (letture bagnate), poi le letture tornano asciutte e si dà RESET | EMERGENCY e comando dei 12 V OFF nello stesso passo della conferma del leak, propulsori subito al neutro; ARM e POWER_ON disabilitati; RESET possibile solo a box asciutto, poi ripresa normale |
| C | Perdita del pilota | Con il ROV armato si stacca il controller, poi si ricollega; si ripete staccando il cavo fra stazione e ROV | Propulsori al neutro dopo 250 ms senza comandi, DISARMED dopo 3 s con i 12 V accesi; al ritorno del pilota il ROV resta disarmato finché non si dà un nuovo ARM |
