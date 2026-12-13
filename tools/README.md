# Script

Si lanciano dalla cartella principale, tranne `hil/run_hil.sh`, che gira sul
Raspberry. Come si usano è spiegato nei README di [`step/`](../step/).

| Cartella | Contenuto | Passo |
| --- | --- | --- |
| `modeling/` | Costruzione dei tre modelli | [MIL](../step/2_mil/) |
| `verification/` | Le prove di MIL, SIL e PIL, chiamate da `verify_eva.m` e `verify_pil.m` | [MIL](../step/2_mil/), [SIL](../step/3_sil/), [PIL](../step/4_pil/) |
| `hil/` | Scenari sul Raspberry con l'enable reale | [HIL dell'enable](../step/5_hil/wrapper_enable.md) |
