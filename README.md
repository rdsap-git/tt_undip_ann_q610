# UNDIP ANN Accelerator (SPI + bring-up self-test)

[![gds](https://img.shields.io/badge/gds-passing-brightgreen)]()
[![docs](https://img.shields.io/badge/docs-passing-brightgreen)]()
[![test](https://img.shields.io/badge/test-passing-brightgreen)]()

A small feedforward ANN (artificial neural network) accelerator, topology
**4 -> 5 -> 1** (4 inputs, 5 hidden neurons, 1 output neuron), submitted to
[Tiny Tapeout](https://tinytapeout.com) SKY 26c as a fixed-point digital
ASIC.

- **Full write-up (how it works, how to test, pinout):** see
  [`docs/info.md`](docs/info.md), or the auto-generated datasheet from the
  `docs` GitHub Action above.
- **Chip layout preview:** see the "3D Viewer" / "2D Preview" links in the
  latest `gds` Action run summary.

## Key features

- Fixed-point datapath: Q6.10 activations, Q4.4 weights/biases, ROM-based
  sigmoid activation function.
- Single shared multiply-accumulate unit + activation-function unit,
  time-multiplexed across all 6 neurons by a small FSM (area-efficient at
  the cost of a few dozen clock cycles per inference).
- SPI-style host interface (`cs_n` / `sclk` / `mosi` / `miso`) built from a
  bit-serial deserializer/serializer around an AXI4-Stream-like core.
- **Weight/bias loading is decoupled from routine inference**: a header bit
  on each SPI transaction selects whether new weights/biases are being
  loaded (full 20-word transaction) or the previously-loaded weights should
  just be reused with new activations (5-word transaction). A
  `weights_loaded` status flag is exposed on a dedicated pin so a host can
  check this without decoding SPI.
- **Four bring-up modes** selected by two dedicated pins, independent of the
  SPI protocol, for post-fabrication verification without needing any host
  software or real weights:
  - `NORMAL` — the SPI/ANN datapath described above; last result is also
    continuously mirrored (7 MSBs) on spare output pins for scope/logic
    analyzer probing.
  - `HEARTBEAT` — a free-running counter toggles an output pin, proving
    `clk`/`rst_n`/basic logic are alive.
  - `LOOPBACK` — output pins directly echo input pins, proving physical I/O
    wiring is correct.
  - `SELFTEST` — runs one real computation through the actual ANN datapath
    with a fixed golden vector and reports pass/fail on a dedicated pin.

## Repository layout

```
src/
  af.v                          Q6.10 sigmoid ROM (activation function)
  pe.v                          pipelined multiply-accumulate processing element
  ann.v                         4-5-1 network FSM, shares one pe + one af
  ann_axis_wrapper.v            SPI payload <-> ann port mapping, weight persistence, self-test mux
  spi_to_axis_deserializer.v    SPI (host write) -> internal AXI4-Stream-like bus
  axis_to_spi_serializer.v      internal bus -> SPI (host read)
  tt_um_undip_ann_q610.v        Tiny Tapeout top module: pin mapping, mode select, submodule instances
docs/
  info.md                       full write-up used to build the shuttle datasheet
test/
  test.py, Makefile, tb.v       cocotb testbench (RTL + gate-level CI)
  tb_tt_um_undip_ann_q610.sv    self-checking SystemVerilog testbench (local Vivado/Icarus simulation)
```

## Credits

- Muhammad Ardi Saputro
- Dr. Munawar Agus Riyadi (advisor)

Built from the [Tiny Tapeout Verilog Project Template](https://github.com/TinyTapeout/ttsky-verilog-template),
licensed Apache-2.0 (see [LICENSE](LICENSE)).
