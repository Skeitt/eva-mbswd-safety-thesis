# Modelli

| File | Contenuto |
| --- | --- |
| `eva_safety_supervisor.slx` | Safety Supervisor: decide la modalità, il permesso dei 12 V e i consensi dei comandi |
| `eva_power_manager.slx` | Power Manager: decide lo stato dei 12 V |
| `eva_top.slx` | I due modelli insieme; da qui si genera il codice |
| `types/` | Tipi enumerati condivisi (stati, comandi, permesso) |

Si costruiscono con `tools/modeling/build_model.m`. Per aprirli:
`addpath('models', 'models/types'); open_system('eva_top')`.
