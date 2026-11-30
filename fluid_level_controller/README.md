# Fluid Level Controller (FSM)

A synthesizable Verilog finite-state machine that keeps a tank between two
level probes. It debounces the probe signals and uses hysteresis so the pump
doesn't chatter. It also shuts the pump off and raises an alarm on overflow, a
failed probe, or a pump that runs too long.

```
        ┌──────────────┐
        │              ├── OVERFLOW probe ─► fault, alarm
        │              ├── HIGH probe     ─► stop filling
        │~~~~~~~~~~~~~~│
        │              ├── LOW probe      ─► start filling
        └──────┬───────┘
               ▲
          inlet pump  ◄── pump_on
```

## Behaviour

- **Normal operation.** Below the LOW probe the pump runs until the liquid
  reaches HIGH, then stops. Between the two probes the pump keeps its previous
  state (hysteresis), so it doesn't switch on and off rapidly at one level.
- **Faults.** The controller enters `FAULT` (pump off, alarm on) when:

  | `fault_code` | Cause |
  |---|---|
  | 1 `OVERFLOW` | The OVERFLOW probe is wet. |
  | 2 `SENSOR` | The probes disagree. An upper probe is wet while a lower one is dry, which can't happen physically, so a probe or its wiring has failed. |
  | 3 `TIMEOUT` | The pump ran for `FILL_TIMEOUT` cycles without reaching HIGH, because of a dry source, blocked inlet or broken pump. |

  Overflow and probe failures are detected in every state, even when the
  system is disabled. A fault clears only when the operator presses
  `fault_clear` **and** the probes are healthy again.
- **Power-up.** After reset the controller waits until the probe filters have
  settled. If the tank is already full, the pump never pulses.

## State diagram

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> FILL: enabled, level below LOW
    IDLE --> HOLD: enabled, level above LOW
    FILL --> HOLD: level reaches HIGH
    HOLD --> FILL: level falls below LOW
    FILL --> IDLE: disabled
    HOLD --> IDLE: disabled
    FILL --> FAULT: fill timeout
    IDLE --> FAULT: overflow or probe failure
    FILL --> FAULT: overflow or probe failure
    HOLD --> FAULT: overflow or probe failure
    FAULT --> IDLE: fault_clear and probes healthy
```

| State | Code | Pump | Alarm |
|---|---|---|---|
| `IDLE`  | 0 | off | off |
| `FILL`  | 1 | **on** | off |
| `HOLD`  | 2 | off | off |
| `FAULT` | 3 | off | **on** |

## Interface

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Clock |
| `rst_n` | in | 1 | Asynchronous, active-low reset |
| `enable` | in | 1 | System on/off, synchronous to `clk` |
| `fault_clear` | in | 1 | Operator acknowledges a fault, synchronous to `clk` |
| `sensor_low` | in | 1 | 1 = liquid at or above the LOW probe |
| `sensor_high` | in | 1 | 1 = liquid at or above the HIGH probe |
| `sensor_overflow` | in | 1 | 1 = liquid at or above the OVERFLOW probe |
| `pump_on` | out | 1 | Drives the inlet pump or valve |
| `alarm` | out | 1 | High while in `FAULT` |
| `state` | out | 2 | Present state (table above) |
| `fault_code` | out | 2 | Cause of the current fault (0 = none) |

| Parameter | Default | Meaning |
|---|---|---|
| `DEBOUNCE_CYCLES` | 16 | A probe must hold a new value this many cycles before it counts |
| `FILL_TIMEOUT` | 1 000 000 | Longest allowed pump run, in cycles |

With a 1 kHz control clock, the defaults give a 16 ms debounce window and a
fill timeout of about 16.7 minutes.

## Design notes

- **Synchronize, then debounce** ([`rtl/debounce.v`](rtl/debounce.v)). The
  probes are asynchronous to the clock. A two-flip-flop synchronizer keeps
  metastability out of the FSM. A counter then ignores any change shorter
  than `DEBOUNCE_CYCLES`, such as splashes or ripples.
- **Registered outputs.** `pump_on` and `alarm` are computed from the next
  state and stored in flip-flops, so they can't glitch when the state changes.
- **Fault priority.** Overflow and probe failures override the normal
  transitions in every state. The fill timer only runs in `FILL`.
- **No latches.** Every branch of the combinational next-state logic assigns a
  value. The synthesis check below confirms this.

## Verification

[`tb/tb_fluid_level_controller.v`](tb/tb_fluid_level_controller.v) is
self-checking. It drives the probes the way a real tank would, then compares
`pump_on`, `alarm`, `state` and `fault_code` with the expected values.

| Test | Scenario | Expected |
|---|---|---|
| T1–T2 | Reset; disabled with an empty tank | `IDLE`, pump off |
| T3–T4 | Enabled with an empty tank; liquid passes LOW | `FILL`, pump on |
| T5 | 2-cycle splash on the HIGH probe | Ignored, still `FILL` |
| T6–T7 | Reaches HIGH; falls between the probes | `HOLD`, pump stays off |
| T8–T9 | Falls below LOW; refills to HIGH | `FILL`, then `HOLD` |
| T10–T12 | Overflow; clear refused while wet; clear once drained | `FAULT`/`OVERFLOW`, then `HOLD` |
| T13–T14 | HIGH wet while LOW dry; clear once consistent | `FAULT`/`SENSOR`, then `FILL` |
| T15 | Level never rises (blocked inlet) | `FAULT`/`TIMEOUT` after `FILL_TIMEOUT` cycles |
| T16–T17 | Clear after timeout; disable while filling | `FILL`, then `IDLE` |
| T18 | Overflow while disabled | `FAULT`/`OVERFLOW` |
| T19 | Asynchronous reset during a fault | `IDLE` immediately |
| T20–T21 | Power-up with a full tank | Straight to `HOLD`, pump never pulses |

Result:

```
ALL 22 CHECKS PASSED
```

![Simulated waveform](docs/waveform.png)

## Synthesis

Generic synthesis with Yosys 0.33 (`make synth`, default parameters):

| Metric | Value |
|---|---|
| Cells | 279 |
| Flip-flops | 53 |
| Latches | 0 |

The 53 flip-flops break down as follows:
- 21 in the three probe filters (synchronizer, counter and output)
- 20 in the fill timer
- 6 in the power-up settle counter
- 6 in the state, fault code and registered outputs

## Run it

From this folder:

```bash
make test    # run the testbench; prints PASS/FAIL for each check
make wave    # open the waveform in GTKWave (signals pre-loaded)
make synth   # Yosys synthesis report
make plot    # redraw docs/waveform.png
```

## Try it yourself

To see the testbench catch a bug, break one feature and run `make test`:

- In `rtl/fluid_level_controller.v`, change the `HOLD` condition
  `else if (!lvl_low)` to `else if (!lvl_high)`. This removes the
  hysteresis, so **T7** fails.
- In the testbench, set `DEBOUNCE` to 1. Splashes now get through, so **T5**
  fails.
