# Two-Detector Coincidence Counter

A synthesizable coincidence counter in Verilog, the basic trigger logic of
many particle-physics experiments.

## The physics

A simple cosmic-ray muon telescope uses two scintillator paddles stacked one
above the other. A muon passing through both makes them fire within a few
nanoseconds of each other. Noise and natural radioactivity make each paddle
fire on its own as well. Counting only hits that arrive together, within a
short time window, picks out the particles that crossed both detectors.

Some unrelated hits will still land in the same window by chance. For two
independent detectors with rates $R_A$ and $R_B$ and a window $\tau$, these
**accidental** coincidences occur at about

$$R_{acc} = 2\tau R_A R_B$$

A narrower window gives fewer accidentals but needs better timing. The
testbench checks that the counter reproduces this formula.

## How it works

```
det_a ──► pulse_sync ──► hit_a ──┐
                                 ├──► window logic ──► coinc, count_ab
det_b ──► pulse_sync ──► hit_b ──┘
                 │                    └─ count_a, count_b (singles)
```

1. **`pulse_sync`** ([`rtl/pulse_sync.v`](rtl/pulse_sync.v)): a two-flip-flop
   synchronizer followed by a rising-edge detector. Each detector pulse becomes
   exactly one clock-wide hit, however long the pulse lasts.
2. **Windows** ([`rtl/coincidence_counter.v`](rtl/coincidence_counter.v)): a
   hit in A opens a window of `window` clock cycles for B, and a hit in B opens
   one for A. A hit that arrives while the other detector's window is open, or
   in the same cycle as the other hit, is a coincidence:
   $|t_B - t_A| \le$ `window`.
   - A new hit in the same detector restarts its window.
   - After a coincidence both windows close, so each pair counts once.
3. **Counters:** singles (`count_a`, `count_b`) and coincidences (`count_ab`).
   They saturate at their maximum value instead of wrapping to zero, so an
   overflow can't look like a low count.

The window is an input, not a fixed parameter, so it can be changed between
runs without rebuilding. At a 100 MHz clock, `window` = 10 is a 100 ns window.

## Interface

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk`, `rst_n` | in | 1 | Clock; asynchronous active-low reset |
| `clear` | in | 1 | Synchronous: set all counters to 0 |
| `det_a`, `det_b` | in | 1 | Detector pulses (asynchronous) |
| `window` | in | `WIN_W` | Coincidence window, in clock cycles |
| `count_a`, `count_b` | out | `COUNT_W` | Singles counts |
| `count_ab` | out | `COUNT_W` | Coincidence count |
| `coinc` | out | 1 | One-clock pulse per coincidence (e.g. to trigger a readout) |

| Parameter | Default | Meaning |
|---|---|---|
| `WIN_W` | 8 | Width of the `window` input (up to 255 cycles) |
| `COUNT_W` | 32 | Width of each counter |

## Verification

The testbench [`tb/tb_coincidence_counter.v`](tb/tb_coincidence_counter.v) is
self-checking.

| Test | Scenario | Expected |
|---|---|---|
| T1 | After reset | All counters 0 |
| T2 | Single hit in A | Counted in `count_a`, no coincidence |
| T3 | 40-cycle pulse in B | Counts once |
| T4 | A and B in the same cycle | Coincidence |
| T5–T6 | B 10 / 11 cycles after A (window 10) | Coincidence / none |
| T7–T8 | A 10 / 11 cycles after B | Coincidence / none |
| T9–T10 | Window 0: same cycle / 1 cycle apart | Coincidence / none |
| T11 | A, A 6 cycles later, B 14 cycles after the first A | Coincidence (the second A restarted the window) |
| T12 | A, B, B | One coincidence only |
| T13 | `clear` | All counters 0 |
| T14 | 20 coincidences into a copy with 4-bit counters | 4-bit copy stops at 15 |
| T15–T16 | Random, independent hits for 200 000 cycles | Accidentals match $N_A N_B (2w+1)/T$ within 3σ |

Results of the physics check. The detectors fire at random, so every
coincidence is accidental. $T$ = 200 000 cycles (2 ms at 100 MHz), and $2w+1$
is the number of clock offsets that count as "together".

| Window $w$ | $N_A$ | $N_B$ | Measured coincidences | Expected $N_A N_B (2w+1)/T$ |
|---|---|---|---|---|
| 10 cycles (100 ns) | 941 | 935 | 91 | 92.4 ± 9.6 |
| 2 cycles (20 ns) | 977 | 914 | 22 | 22.3 ± 4.7 |

Narrowing the window from 10 to 2 cycles (from 21 to 5 clock offsets) cuts
the accidentals about fourfold, as $R_{acc} = 2\tau R_A R_B$ predicts.

```
ALL 16 CHECKS PASSED
```

The directed tests T2–T8. `count_ab` steps up for the same-cycle pair and for
pairs exactly 10 cycles apart, but not for pairs 11 cycles apart:

![Simulated waveform](docs/waveform.png)

## Synthesis

Generic synthesis with Yosys 0.33 (`make synth`, default parameters):

| Metric | Value |
|---|---|
| Cells | 586 |
| Flip-flops | 119 |
| Latches | 0 |

The 119 flip-flops break down as follows:
- 96 in the three 32-bit counters
- 16 in the two window timers
- 6 in the synchronizers
- 1 for the `coinc` output

## Run it

```bash
make test    # run the testbench, including the accidental-rate check
make wave    # open the waveform in GTKWave
make synth   # Yosys report
```

## Your turn: triple coincidence

Real telescopes often add a third paddle. Requiring A, B **and** C together
cuts accidentals much further, because they now need three unrelated hits at
once (roughly proportional to $\tau^2 R_A R_B R_C$).

1. Add a third input `det_c` with its own `pulse_sync` and window timer.
2. Add a `count_abc` counter. It counts when all three hits fall within
   `window` cycles of one another.
3. Extend the testbench: one directed test where all three fire together,
   one where only two do, and a random run that compares the triple rate with
   the two-fold rate.
