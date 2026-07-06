# AXI4-Lite Slave — Design & Verification

A parameterized AXI4-Lite slave with a 4-register map, verified with a
self-checking directed testbench achieving 20/20 tests passing, 0 failures.
UVM verification environment in progress.

## Overview

| | |
|---|---|
| **Protocol** | AXI4-Lite (ARM AMBA) |
| **Language** | Verilog HDL |
| **Simulator** | Icarus Verilog 12.0 (via EDA Playground) |
| **Test result** | 20/20 PASS, 0 FAIL |
| **Parameters** | DATA_WIDTH (default 32 bits), ADDR_WIDTH (default 4 bits) |

## Repository structure

```
├── src/
│   └── axi4lite_slave.v      # AXI4-Lite slave design
├── tb/
│   └── tb_axi4lite_slave.v   # Self-checking directed testbench
├── sim/
│   └── axi_waveform.png      # EPWave simulation waveform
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

## Test coverage (20/20 PASS)

| Test | Scenario |
|---|---|
| T1: Reset | awready asserts after reset, rvalid/bvalid deasserted |
| T2: REG0 write/read | Write 0xDEADBEEF, read back correctly, OKAY response |
| T3: REG1 write/read | Write 0x12345678, read back correctly, OKAY response |
| T4: STATUS protection | Write returns SLVERR, STATUS value unchanged at 0xCAFE1234 |
| T5: COUNTER increment | Reads 0, 1, 2 on successive reads |
| T6: COUNTER protection | Write returns SLVERR, counter continues incrementing |
| T7: Register independence | REG0 and REG1 hold independent values |

## Debugging story — testbench expectation vs correct slave behavior

During initial testing, T1 failed with:
```
FAIL: awready deasserted after reset
```

The testbench expected `awready = 0` immediately after reset. But on the very
first clock edge after `aresetn` deasserts, the slave correctly raises
`awready = 1` — signaling it is ready to accept a write address.

This was a **testbench bug, not a design bug**. An AXI4-Lite slave that
asserts `awready` immediately after reset is doing the right thing per the
AXI specification. The test expectation was corrected to verify that `awready`
asserts after reset, which is the correct behavior.

This distinction — design bug vs testbench expectation mismatch — is a real,
common issue in functional verification work.

## How to simulate

### EDA Playground

1. Go to [edaplayground.com](https://edaplayground.com)
2. Paste `src/axi4lite_slave.v` then `tb/tb_axi4lite_slave.v` into the Design tab
3. Select **Icarus Verilog 12.0**, top module: `tb_axi4lite_slave`
4. Check **Open EPWave after run** → Click **Run**

### Local simulation

```bash
iverilog -g2012 -o axi_sim src/axi4lite_slave.v tb/tb_axi4lite_slave.v
vvp axi_sim
```

## Comparison with APB slave project

This project uses the same 4-register map as the
[APB Slave Verification](https://github.com/JOEYMAN2402/apb-uvm-verification)
project — intentionally, to highlight the protocol differences:

| Aspect | APB | AXI4-Lite |
|---|---|---|
| Channels | 1 (multiplexed) | 5 (independent) |
| Handshake | PSEL/PENABLE | VALID/READY per channel |
| Write response | None (implicit) | Explicit BRESP on B channel |
| Error signaling | None | SLVERR on B/R channels |
| Pipelining | Not supported | Address/data decoupled |

APB is simpler and lower overhead — suitable for low-bandwidth peripherals.
AXI4-Lite adds explicit error responses and decoupled channels, making it
more suitable for higher-performance register interfaces in modern SoCs.

## Author
Saurabh Manerikar — [LinkedIn](https://linkedin.com/in/saurabh-manerikar7b1815263) |
[Portfolio](https://manerikar-portfolio.netlify.app)
