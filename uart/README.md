# UART Transmitter and Receiver

A synthesizable UART pair in Verilog, 8N1 format. Each frame has one start bit,
eight data bits sent least-significant bit first, and one stop bit. The
receiver samples each bit in the middle of its bit period, rejects glitches
and reports framing errors.

```
line  ‾‾‾‾‾\_____/‾‾‾‾‾\_____/ ... \_____/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
     idle  start  D0    D1           D7   stop   idle
            (0)  (LSB)              (MSB)  (1)
           |<-- each bit lasts CLKS_PER_BIT clock cycles -->|
```

`CLKS_PER_BIT` = clock frequency ÷ baud rate. For example, 100 MHz ÷ 115 200 baud = 868.

## How it works

**Transmitter** ([`rtl/uart_tx.v`](rtl/uart_tx.v))

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> START: tx_start
    START --> DATA: one bit time
    DATA --> DATA: next bit, 8 in total
    DATA --> STOP: after D7
    STOP --> IDLE: one bit time, tx_done pulses
```

The byte is copied into a shift register when the frame starts, so changing
`tx_data` during a frame has no effect. A request made while `tx_busy` is high
is ignored.

**Receiver** ([`rtl/uart_rx.v`](rtl/uart_rx.v))

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> START: line falls
    START --> IDLE: line high again at mid-bit (glitch)
    START --> DATA: line still low at mid-bit
    DATA --> DATA: sample next bit mid-bit, 8 in total
    DATA --> STOP: after D7
    STOP --> IDLE: stop bit 1, rx_valid pulses
    STOP --> WAIT: stop bit 0, rx_error pulses
    WAIT --> IDLE: line back high
```

- **Synchronizer.** The `rx` line comes from another device and is asynchronous,
  so it passes through two flip-flops before the FSM uses it.
- **Mid-bit sampling.** After a falling edge, the receiver waits half a bit and
  checks that the line is still low. It then samples once per bit period, near
  the middle of each bit. This leaves room for the two ends' clocks to differ
  by a few percent; the testbench checks ±3 %.
- **Framing errors.** If the stop bit is 0, the byte is discarded and `rx_error`
  pulses. The receiver then waits for the line to go high before listening
  again, so a line held low cannot produce a stream of false frames.

## Interface

| `uart_tx` port | Dir | Description |
|---|---|---|
| `clk`, `rst_n` | in | Clock; asynchronous active-low reset |
| `tx_start` | in | One-clock request to send `tx_data` |
| `tx_data[7:0]` | in | Byte to send |
| `tx` | out | Serial line (idles high) |
| `tx_busy` | out | High while a frame is being sent |
| `tx_done` | out | One-clock pulse at the end of the stop bit |

| `uart_rx` port | Dir | Description |
|---|---|---|
| `clk`, `rst_n` | in | Clock; asynchronous active-low reset |
| `rx` | in | Serial line (asynchronous) |
| `rx_data[7:0]` | out | Last byte received correctly |
| `rx_valid` | out | One-clock pulse when `rx_data` is new |
| `rx_error` | out | One-clock pulse on a framing error |

Both modules have one parameter, `CLKS_PER_BIT` (default 868). It must be the
same at both ends.

## Verification

The testbench [`tb/tb_uart.v`](tb/tb_uart.v) is self-checking. If TX and RX
had the same bug, such as sending bits in the wrong order, a simple loopback
would still pass. So the transmitter's output pin is first checked bit by bit
against the 8N1 format on its own. The testbench then drives the line directly
to test the receiver on its own.

| Test | Scenario | Expected |
|---|---|---|
| T1 | After reset | Line idles high, TX not busy |
| T2 | TX pin, one frame (0xA5) | Start 0, D0…D7 LSB first, stop 1, each mid-bit |
| T3 | Frame length | Exactly 10 bit times |
| T4–T6 | Loopback: 0xA5; 00 FF 55 AA 01 80; 64 random bytes back to back | Every byte received, in order |
| T7 | Second request in the middle of a frame | Ignored; first byte intact |
| T8 | RX alone, nominal baud rate | Byte received |
| T9–T10 | RX alone, sender clock 3 % slow and 3 % fast | Bytes received |
| T11 | Stop bit 0 | `rx_error`, byte dropped |
| T12 | Good frame after the error | Received (RX recovered) |
| T13 | 30 ns glitch on the idle line | Ignored |

Result:

```
ALL 13 CHECKS PASSED
```

The first two frames (0xA5, then 0x00) on the line and through the receiver:

![Simulated waveform](docs/waveform.png)

## Synthesis

Generic synthesis with Yosys 0.33 (`make synth`, `CLKS_PER_BIT` = 868):

| Module | Cells | Flip-flops | Latches |
|---|---|---|---|
| `uart_tx` | 162 | 25 | 0 |
| `uart_rx` | 181 | 36 | 0 |

## Run it

```bash
make test    # run the testbench
make wave    # open the waveform in GTKWave
make synth   # Yosys report for both modules
```

## Your turn: add a parity bit

Many links send a parity bit after D7 so the receiver can detect a flipped bit
(8E1 format). Add it yourself:

1. **Transmitter:** add a `PARITY` parameter (0 = none, 1 = even). When it is
   1, send `^tx_data` (the XOR of all data bits) between D7 and the stop bit.
   Hint: add a `S_PARITY` state.
2. **Receiver:** sample the parity bit and add a `parity_error` output that
   pulses when it doesn't match.
3. **Testbench:** set `PARITY = 1` on both, send bytes through the loopback,
   then use `drive_frame` with a wrong parity bit and check that
   `parity_error` pulses.
