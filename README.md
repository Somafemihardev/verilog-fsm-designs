# Verilog FSM Designs

[![CI](https://github.com/Somafemihardev/verilog-fsm-designs/actions/workflows/ci.yml/badge.svg)](https://github.com/Somafemihardev/verilog-fsm-designs/actions/workflows/ci.yml)

Synthesizable Verilog designs. Each one has a self-checking testbench and
documentation. Every push re-runs the simulations with Icarus Verilog and a
synthesis check with Yosys on GitHub Actions.

| Design | What it does | Tests |
|---|---|---|
| [Fluid level controller](fluid_level_controller/) | FSM that keeps a tank between two level probes. It has debounced inputs and hysteresis, and detects overflow, probe failures and dry-run timeouts. | 22 checks, all passing |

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
make test                     # every design's testbench
make synth                    # every design's synthesis check
cd fluid_level_controller
make wave                     # open the waveform in GTKWave
```

## Layout

```
verilog-fsm-designs/
├── fluid_level_controller/
│   ├── rtl/        synthesizable design
│   ├── tb/         self-checking testbench
│   ├── docs/       waveform image, GTKWave setup
│   ├── Makefile
│   └── README.md   spec, state diagram, test plan, results
├── scripts/
│   └── plot_vcd.py draws a waveform PNG from a VCD file
├── .github/workflows/ci.yml
└── Makefile        runs every design
```

## Author

Oluwasegunfunmi Matthew Ogunlowo, B.Sc. Applied Physics and Electronics,
University of Lagos.

Released under the [MIT License](LICENSE).
