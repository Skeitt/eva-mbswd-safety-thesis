# Black-box scenarios - YAML schema

One file per scenario, `Sxx_<name>.yaml`. Catalogue and principles (in
Italian, as part of the thesis documentation): [docs/SCENARIOS.md](../../docs/SCENARIOS.md).
Reference example: [S04_leak_while_driving.yaml](S04_leak_while_driving.yaml).

Readers: MATLAB with the `yaml` toolbox by Martin Koch (`yaml.loadFile`,
File Exchange 106765, installed from the Add-On Explorer); Python with PyYAML
(already part of ROS 2).

## Principles

- Inputs and outputs are those of the root model `eva_top`.
- Black-box: every scenario starts from supervisor start-up and reaches its
  initial situation through inputs only.
- Expectations come from the specification (`docs/FSM.md`) and the FMEA,
  never from running the model. Each `note` states the source.
- Sample zero is the first step of the supervisor node, not the vehicle
  power-up. The 12 V branch is normally off: it is off before the
  node starts and stays off until the operator sends POWER_ON, so every
  scenario that drives the vehicle starts with start-up, POWER_ON, ARM.
- The set is fixed at **15 scenarios**, the most representative ones. A
  model change extends the scenario that already tells that situation; a
  new scenario enters only if it shows a reaction no other scenario shows,
  and then it replaces the least representative one.

## Scenario fields

| Field | Required | Meaning |
| --- | --- | --- |
| `id` | yes | `S01`...`S15`, same as the file name prefix. |
| `title` | yes | Short title. |
| `origin` | yes | FMEA rows and FSM sections the expectations come from. |
| `description` | yes | What the scenario checks, in plain words. |
| `steps` | yes | Ordered list of steps. |

## Step fields

| Field | Default | Meaning |
| --- | --- | --- |
| `name` | - | Step name, shown in reports. |
| `note` | empty | Why this outcome is expected (FSM, FMEA, property). |
| `set` | no change | **Level** inputs that change and keep their value in the following steps: `health` (list of present bits), `leak`, `host_fault`, `power_feedback`. The first step must set `health`, `leak` and `power_feedback`; `host_fault` (measured host fault) is false until a step sets it. |
| `command` | `NONE` | Operator command, lasting **one sample** (the first of the step); the other samples of the step carry `NONE`. |
| `hold` | `1` | Step duration in samples. |
| `expect` | - | Expected outputs: `safety_state`, `power_enable`, `power_state`. Only the listed ones are checked. |
| `within` | `0` | Number of samples from the start of the step before the expectations must hold; from then on they must hold until the end of the step. Must be smaller than `hold`. |

Allowed values:

- `health`: `NUCLEO`, `PILOT`, `NAV`, `AUTONOMY`, `STATION` (bits 0-4), plus
  `UNDEFINED_5`...`UNDEFINED_15` to build invalid words (S14). The empty
  list `[]` is word 0.
- `command`: `NONE`, `ARM`, `DISARM`, `RESET`, `AUTONOMY`, `TAKEOVER`,
  `POWER_ON`, `POWER_OFF`, or a number (e.g. `255`) for undefined commands.
  `operator_cmd` is an enumeration of the model (`OperatorCmd`), so an
  undefined code never reaches it: the wrapper rejects the request. The MIL,
  SIL and PIL runners apply the same contract and send `NONE`; at ROS 2
  level the wrapper itself receives the code.
- `safety_state`: `INIT`, `DISARMED`, `TELEOPERATED`, `DEGRADED`, `EMERGENCY`, `AUTONOMOUS`.
- `power_feedback` (what the power node reports about the 12 V line): `NONE`
  (no message, too old or line unknown), `"OFF"` (line low), `"ON"` (line high, no
  fault), `FAULT` (qualified DC-DC fault); `"OFF"` and `"ON"` **always quoted**. The
  scenario is open loop: the feedback changes only where a step sets it.
- `power_state`: `"INIT"`, `"OFF"`, `"ON"`, `"FAULT"`, **always quoted**.
- `power_enable`: the command of the power node, `"NONE"` (no command, the
  line is left as it is: Power in INIT), `"OFF"` (write the line low), `"ON"`
  (write it high), **always quoted**.

**YAML 1.1 pitfalls.** Both readers follow YAML 1.1, where unquoted `ON`,
`OFF`, `YES`, `NO` become booleans: `power_state`, `power_feedback` and `power_enable` must therefore be quoted,
and the runner rejects a boolean where a name is expected. The only real
boolean, `leak`, is written `true` or `false`. An
unquoted `note` cannot contain `: ` (colon and space), which YAML reads as a
new key: rephrase it or use the folded form `note: >`.

## Runner (MIL)

`verify_eva` runs every scenario through `tools/verification/run_scenarios.m`:
`load_scenario.m` validates a file and expands it per sample, a Simulink Test
test file is built with one test case per scenario on `eva_top`, and the
custom criteria calls `check_scenario.m`, which reports the first mismatching
sample of each failing step. To run only the scenarios, from the repository
root:

```matlab
addpath('models', 'models/types', 'tools/verification');
load_system('eva_top');
r = run_scenarios(discover_hierarchy('eva_top'), tempname);
```

## Timing along the chain

`hold` and `within` are counted in 10 ms samples. MIL, SIL and PIL use them
as they are. At ROS 2 and HIL level the runner converts them to milliseconds
and adds the latency budget of that level, without changing the file.
