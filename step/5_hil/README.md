# 5. HIL — Hardware-in-the-Loop

[← PIL](../4_pil/) · [Indice](../../README.md)

> **Il supervisore, nel software di bordo e sull'hardware del ROV, si comporta
> come il modello?**

Il passo ha due parti, una per file:

| Parte | Domanda | Dove gira |
| --- | --- | --- |
| [Wrapper e HIL dell'enable](wrapper_enable.md) | Il nodo ROS 2, con il suo passo da 10 ms e l'enable reale dei 12 V, decide come il modello? | Raspberry Pi 5 del ROV, ingressi simulati |
| [Prove sul ROV](rov.md) | Con tutto il software di bordo, i sensori e la stazione veri, il supervisore comanda 12 V e propulsori come previsto? | ROV in acqua, con la stazione di controllo |

La prima prova il nodo da solo, con gli stessi 15 scenari del passo 2. La
seconda prova il sistema intero, con tre prove scelte sui guasti più gravi
della FMEA.
