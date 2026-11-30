#!/usr/bin/env python3
"""Draw a timing diagram (PNG) from a VCD file produced by Icarus Verilog.

Usage
-----
    python3 scripts/plot_vcd.py [--from US] [--to US] <file.vcd> <out.png> SIGNAL [SIGNAL ...]

Each SIGNAL is the name of a signal in the testbench's top scope.
  --from / --to   show only this time range, in microseconds
  name:hex        show a bus in hexadecimal, e.g. "rx_data:hex"
  name=A,B,C      give names to a bus's values, e.g. "state=IDLE,FILL,HOLD,FAULT"
                  (shows IDLE/FILL/... instead of 0/1/...)
Needs only Python 3 and matplotlib.
"""
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402


def parse_vcd(path):
    """Return (timescale_seconds, {name: [(time, value), ...]}, {name: width})
    for the signals in the testbench's top scope."""
    id_to_names = {}
    widths = {}
    scope = []
    timescale = 1e-12
    changes = {}
    t = 0

    units = {"s": 1.0, "ms": 1e-3, "us": 1e-6, "ns": 1e-9, "ps": 1e-12, "fs": 1e-15}

    with open(path) as f:
        text = f.read()

    # Header: split into tokens up to $enddefinitions
    header, _, body = text.partition("$enddefinitions")
    tokens = header.split()
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        if tok == "$timescale":
            spec = []
            i += 1
            while tokens[i] != "$end":
                spec.append(tokens[i])
                i += 1
            spec = "".join(spec)
            num = "".join(c for c in spec if c.isdigit())
            unit = spec[len(num):]
            timescale = int(num) * units[unit]
        elif tok == "$scope":
            scope.append(tokens[i + 2])
            i += 3
        elif tok == "$upscope":
            scope.pop()
            i += 1
        elif tok == "$var":
            # $var <type> <width> <id> <name> [range] $end
            ident, name = tokens[i + 3], tokens[i + 4]
            if len(scope) == 1:  # keep only the testbench's own signals
                id_to_names.setdefault(ident, []).append(name)
                widths[name] = int(tokens[i + 2])
            i += 5
        i += 1

    # Body: value changes
    body = body.split("\n", 1)[1] if "\n" in body else ""
    for line in body.splitlines():
        line = line.strip()
        if not line or line.startswith("$"):
            continue
        if line[0] == "#":
            t = int(line[1:])
            continue
        if line[0] in "bB":
            value, ident = line[1:].split()
        else:
            value, ident = line[0], line[1:]
        for name in id_to_names.get(ident, []):
            changes.setdefault(name, []).append((t, value))

    return timescale, changes, widths


def to_int(value):
    try:
        return int(value, 2)
    except ValueError:
        return None  # x or z


def main():
    args = sys.argv[1:]
    t_from = t_to = None
    while args and args[0].startswith("--"):
        opt = args.pop(0)
        if opt == "--from":
            t_from = float(args.pop(0))
        elif opt == "--to":
            t_to = float(args.pop(0))
        else:
            sys.exit(f"unknown option {opt}")
    if len(args) < 3:
        print(__doc__)
        sys.exit(1)

    vcd_path, out_path, specs = args[0], args[1], args[2:]
    timescale, changes, widths = parse_vcd(vcd_path)
    t_end = max(t for ch in changes.values() for t, _ in ch)

    to_us = timescale / 1e-6
    x_lo = t_from if t_from is not None else 0.0
    x_hi = t_to if t_to is not None else t_end * to_us
    fig, axes = plt.subplots(len(specs), 1, figsize=(14, 0.55 * len(specs) + 1.0),
                             sharex=True)

    bus_labels = []  # (axis, x0, x1, text), placed once the layout is final
    for ax, spec in zip(axes, specs):
        name, _, labels = spec.partition("=")
        name, _, fmt = name.partition(":")
        labels = labels.split(",") if labels else None
        if name not in changes:
            sys.exit(f"signal '{name}' not found in {vcd_path}")

        points = changes[name] + [(t_end, changes[name][-1][1])]
        is_bus = labels is not None or any(len(v) > 1 for _, v in changes[name])

        if not is_bus:
            xs, ys = [], []
            for t, v in points:
                xs.append(t * to_us)
                ys.append(1 if v == "1" else 0)
            ax.step(xs, ys, where="post", color="#1f5fbf", linewidth=1.4)
            ax.set_ylim(-0.25, 1.35)
        else:
            for (t0, v), (t1, _) in zip(points[:-1], points[1:]):
                x0, x1 = max(t0 * to_us, x_lo), min(t1 * to_us, x_hi)
                if x1 <= x0:
                    continue
                ax.fill_between([x0, x1], 0.1, 0.9, color="#e8f0fb",
                                edgecolor="#1f5fbf", linewidth=1.0)
                n = to_int(v)
                if n is None:
                    text = "x"
                elif labels and n < len(labels):
                    text = labels[n]
                elif fmt == "hex":
                    text = format(n, "0{}X".format(max(1, (widths[name] + 3) // 4)))
                else:
                    text = str(n)
                bus_labels.append((ax, x0, x1, text))
            ax.set_ylim(0, 1)

        ax.set_yticks([])
        ax.set_ylabel(name, rotation=0, ha="right", va="center", fontsize=9)
        for side in ("top", "right", "left"):
            ax.spines[side].set_visible(False)

    axes[-1].set_xlabel("time (µs)")
    axes[-1].set_xlim(x_lo, x_hi)
    fig.tight_layout(h_pad=0.2)

    # Write each bus value inside its segment, shrinking the font if needed
    # and leaving it out if it still does not fit.
    renderer = fig.canvas.get_renderer()
    for ax, x0, x1, text in bus_labels:
        px0 = ax.transData.transform((x0, 0))[0]
        px1 = ax.transData.transform((x1, 0))[0]
        for size in (7.5, 6.5, 5.5):
            label = ax.text((x0 + x1) / 2, 0.5, text, ha="center", va="center",
                            fontsize=size)
            if label.get_window_extent(renderer).width < (px1 - px0) - 4:
                break
            label.remove()

    fig.savefig(out_path, dpi=150)
    print(f"wrote {out_path}")


if __name__ == "__main__":
    main()
