# Verilog FSM Designs

[![CI](https://github.com/Somafemihardev/verilog-fsm-designs/actions/workflows/ci.yml/badge.svg)](https://github.com/Somafemihardev/verilog-fsm-designs/actions/workflows/ci.yml)

Synthesizable Verilog designs: six modules across three projects. Each project
has a self-checking testbench and documentation. Every push re-runs all the
simulations with Icarus Verilog and a synthesis check with Yosys on GitHub
Actions.

| Design | What it does | Tests |
|---|---|---|
| [Fluid level controller](fluid_level_controller/) | FSM that keeps a tank between two level probes. It has debounced inputs and hysteresis, and detects overflow, probe failures and dry-run timeouts. | 22 checks, all passing |
| [UART transmitter and receiver](uart/) | 8N1 serial link with mid-bit sampling, glitch rejection and framing-error detection. Tested with ±3 % baud-rate mismatch. | 13 checks, all passing |
| [Coincidence counter](coincidence_counter/) | Counts particles crossing two detectors within a programmable time window. The accidental rate is checked against $2\tau R_A R_B$. | 16 checks, all passing |

Modules: `debounce`, `fluid_level_controller`, `uart_tx`, `uart_rx`,
`pulse_sync`, `coincidence_counter`.

## Tools

- [Icarus Verilog](https://steveicarus.github.io/iverilog/): simulation
- [GTKWave](https://gtkwave.sourceforge.net/): waveform viewer
- [Yosys](https://yosyshq.net/yosys/): synthesis check
- Python 3 + matplotlib (optional): redraws the waveform images

### Setup on Windows (WSL)

1. In PowerShell (as Administrator), run `wsl --install`, then restart.
2. In the Ubuntu terminal, run:

   ```bash
   sudo apt update
   sudo apt install -y iverilog gtkwave yosys make git unzip python3-matplotlib
   ```

On Linux, run only the `apt install` line.

## Run it

```bash
make test                # every design's testbench
make synth               # every design's synthesis check
cd uart && make wave     # open one design's waveform in GTKWave
```

## Layout

```
verilog-fsm-designs/
├── fluid_level_controller/
├── uart/
├── coincidence_counter/
│   ├── rtl/        synthesizable design
│   ├── tb/         self-checking testbench
│   ├── docs/       waveform image, GTKWave setup
│   ├── Makefile    sim / test / wave / plot / synth
│   └── README.md   how it works, test plan, results
├── scripts/
│   └── plot_vcd.py draws a waveform PNG from a VCD file
├── .github/workflows/ci.yml
└── Makefile        runs every design
```

## Author

Oluwasegunfunmi Matthew Ogunlowo, B.Sc. Applied Physics and Electronics,
University of Lagos.

Released under the [MIT License](LICENSE).
