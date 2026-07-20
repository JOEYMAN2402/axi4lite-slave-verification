# AXI4-Lite Slave — Design & Verification

A parameterized AXI4-Lite slave with a 4-register map, verified with both
a self-checking directed testbench (20/20 PASS) and a complete UVM verification
environment (30/30 scoreboard checks, 0 failures).

## Overview

| | |
|---|---|
| **Protocol** | AXI4-Lite (ARM AMBA) |
| **Language** | Verilog HDL (design), SystemVerilog/UVM (verification) |
| **Simulator** | Cadence Xcelium 25.03 (UVM), Icarus Verilog 12.0 (directed) |
| **Directed testbench** | 20/20 PASS, 0 FAIL |
| **UVM environment** | 30/30 scoreboard checks, 0 errors, 0 warnings, 0 fatals |
| **Parameters** | DATA_WIDTH (default 32 bits), ADDR_WIDTH (default 4 bits) |

## Repository structure

```
├── src/
│   └── axi4lite_slave.v      # AXI4-Lite slave design (Verilog)
├── tb/
│   └── tb_axi4lite_slave.v   # Self-checking directed testbench
├── uvm/
│   ├── axi_uvm_merged.sv     # Complete UVM environment (all components merged)
│   └── tb_top_xcelium.sv     # Top-level testbench for Cadence Xcelium
├── sim/
│   └── axi_waveform.png      # EPWave simulation waveform (directed testbench)
└── README.md
```

## Register map

| Offset | Register | Access | Reset Value |
|---|---|---|---|
| 0x00 | REG0 | Read/Write | 0x00000000 |
| 0x04 | REG1 | Read/Write | 0x00000000 |
| 0x08 | STATUS | Read-Only | 0xCAFE_1234 |
| 0x0C | COUNTER | Read-Only | 0x00000000 (increments on each read) |

Same register map as the companion APB slave project — intentional, to allow
direct protocol comparison between APB and AXI4-Lite on identical functionality.

## AXI4-Lite interface

```verilog
module axi4lite_slave #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4
)(
    input  wire        aclk,
    input  wire        aresetn,     // active-low synchronous reset

    // Write Address Channel (AW)
    input  wire        awvalid,
    output reg         awready,
    input  wire [3:0]  awaddr,
    input  wire [2:0]  awprot,

    // Write Data Channel (W)
    input  wire        wvalid,
    output reg         wready,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,

    // Write Response Channel (B)
    output reg         bvalid,
    input  wire        bready,
    output reg  [1:0]  bresp,

    // Read Address Channel (AR)
    input  wire        arvalid,
    output reg         arready,
    input  wire [3:0]  araddr,
    input  wire [2:0]  arprot,

    // Read Data Channel (R)
    output reg         rvalid,
    input  wire        rready,
    output reg  [31:0] rdata,
    output reg  [1:0]  rresp
);
```

## Protocol overview

AXI4-Lite uses 5 independent channels, each with a VALID/READY handshake.
A transfer occurs on the rising clock edge when both VALID and READY are high.

```
Master → Slave : AW (Write Address), W (Write Data)
Slave → Master : B (Write Response), R (Read Data)
Master → Slave : AR (Read Address)
```

Key difference from APB: AXI4-Lite channels are **decoupled** — the write
address and write data channels operate independently and can be pipelined.
The slave returns an explicit response on the B channel after every write,
with a 2-bit BRESP code:
- `2'b00` = OKAY   — write accepted
- `2'b10` = SLVERR — slave error (e.g. write to read-only register)

## Simulation waveform

![AXI4-Lite Simulation Waveform](sim/axi_waveform.png)

Key behaviors visible:
- AWVALID/AWREADY handshake completing for each write transaction
- BVALID asserting with `bresp=2` (SLVERR) on STATUS and COUNTER write attempts
- `rdata` sequence: `dead_beef` → `1234_5678` → `cafe_1234` → `0` → `1` → `2` → `3`
- `counter` incrementing correctly on each read
- `reg0` and `reg1` updating independently

## UVM Verification Environment

The `uvm/` folder contains a complete SystemVerilog/UVM verification environment
built on top of the directed testbench, following the standard UVM methodology.

### Architecture

```
test
└── env
    ├── write_agent (UVM_ACTIVE)
    │   ├── write_driver      (drives AW + W channels, collects B response)
    │   ├── write_monitor     (observes AW + W + B, broadcasts via TLM analysis port)
    │   └── write_sequencer
    ├── read_agent (UVM_ACTIVE)
    │   ├── read_driver       (drives AR channel, collects R response)
    │   ├── read_monitor      (observes AR + R, broadcasts via TLM analysis port)
    │   └── read_sequencer
    └── scoreboard            (reference model, checks all reads via TLM exports)
```

### Key design decisions

**Separate write and read agents** — AXI4-Lite's write and read paths are
genuinely independent, so using separate agents with separate sequencers
matches the protocol's actual architecture rather than forcing sequential
handling through one driver.

**Monitor → Scoreboard only (never Driver → Scoreboard)** — the scoreboard
receives transactions only from monitors (what actually happened on the bus),
never from drivers (what was intended). This ensures the reference model stays
accurate to real DUT behavior, not to the testbench's intentions. A driver
reporting its own transactions to the scoreboard would hide bugs where the DUT
silently ignores or mishandles a transaction.

**Plain virtual interface (no clocking blocks)** — initial implementation used
SystemVerilog clocking blocks with modports, which caused deadlocks in Cadence
Xcelium due to clocking block output delay timing. Switched to direct signal
access via plain `virtual axi4lite_if`, which is more straightforward and
equally correct for this design.

### UVM test scenarios (30/30 scoreboard checks)

1. Write known values to REG0 and REG1, read back and verify
2. Write to STATUS (read-only) — scoreboard verifies SLVERR response
3. Write to COUNTER (read-only) — scoreboard verifies SLVERR response
4. Read STATUS — scoreboard verifies CAFE_1234
5. Read COUNTER three times — scoreboard verifies 0, 1, 2
6. Randomized writes (8 transactions) — scoreboard tracks and verifies all
7. Randomized reads (8 transactions) — scoreboard verifies against reference model
8. Overwrite REG0 and REG1, read back — scoreboard verifies updated values

### UVM simulation result

```
========================================
SCOREBOARD SUMMARY
PASS: 30
FAIL: 0
ALL CHECKS PASSED
========================================

** Report counts by severity
UVM_INFO    : 94
UVM_WARNING :  0
UVM_ERROR   :  0
UVM_FATAL   :  0
```

### How to run UVM environment

1. Go to [edaplayground.com](https://edaplayground.com)
2. Select **Cadence Xcelium 25.03**
3. Design tab: paste `src/axi4lite_slave.v` then `uvm/axi_uvm_merged.sv`
4. Testbench tab: paste `uvm/tb_top_xcelium.sv`
5. Top module: `tb_top` → Click **Run**

## Directed testbench coverage (20/20 PASS)

| Test | Scenario |
|---|---|
| T1: Reset | awready asserts after reset, rvalid/bvalid deasserted |
| T2: REG0 write/read | Write 0xDEADBEEF, read back correctly, OKAY response |
| T3: REG1 write/read | Write 0x12345678, read back correctly, OKAY response |
| T4: STATUS protection | Write returns SLVERR, STATUS value unchanged at 0xCAFE1234 |
| T5: COUNTER increment | Reads 0, 1, 2 on successive reads |
| T6: COUNTER protection | Write returns SLVERR, counter continues incrementing |
| T7: Register independence | REG0 and REG1 hold independent values |

## Debugging stories

### Testbench expectation vs correct slave behavior (directed testbench)

During initial testing, T1 failed with `awready deasserted after reset`.
The testbench expected `awready = 0` immediately after reset, but the slave
correctly raises `awready = 1` on the first clock edge after reset — signaling
it is ready to accept a write address. This was a testbench bug, not a design
bug. The distinction matters: the AXI specification allows awready to be
asserted at any time, including immediately after reset.

### Clocking block deadlock (UVM environment)

The initial UVM driver implementation used SystemVerilog clocking blocks
(`clocking driver_cb @(posedge aclk)`) with modport connections. On Cadence
Xcelium, this caused the simulation to start but never progress past the first
sequence — the clocking block's output delay (#1) created a timing mismatch
that prevented the AWREADY handshake from completing.

Fix: replaced clocking block access (`vif.driver_cb.awvalid`) with direct
signal access (`vif.awvalid`) using a plain `virtual axi4lite_if` handle.
This removed the timing complexity while maintaining correct RTL simulation
behavior.

## Comparison with APB slave project

| Aspect | APB | AXI4-Lite |
|---|---|---|
| Channels | 1 (multiplexed) | 5 (independent) |
| Handshake | PSEL/PENABLE | VALID/READY per channel |
| Write response | None (implicit) | Explicit BRESP on B channel |
| Error signaling | None | SLVERR on B/R channels |
| Pipelining | Not supported | Address/data decoupled |

## Author
Saurabh Manerikar — [LinkedIn](https://linkedin.com/in/saurabh-manerikar7b1815263) |
[Portfolio](https://manerikar-portfolio.netlify.app)
