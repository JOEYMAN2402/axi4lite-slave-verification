`include "uvm_macros.svh"
import uvm_pkg::*;

// === axi_transactions.sv ===
class axi_write_tx extends uvm_sequence_item;
    `uvm_object_utils(axi_write_tx)

    rand logic [3:0]  awaddr;
    rand logic [31:0] wdata;
    rand logic [3:0]  wstrb;
    logic [1:0]       bresp;

    constraint valid_addr_c  { awaddr inside {4'h0, 4'h4, 4'h8, 4'hC}; }
    constraint full_strobe_c { wstrb == 4'hF; }

    function new(string name = "axi_write_tx");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("WRITE addr=0x%0h data=0x%08h bresp=%0b",
                         awaddr, wdata, bresp);
    endfunction
endclass

class axi_read_tx extends uvm_sequence_item;
    `uvm_object_utils(axi_read_tx)

    rand logic [3:0]  araddr;
    logic [31:0]      rdata;
    logic [1:0]       rresp;

    constraint valid_addr_c { araddr inside {4'h0, 4'h4, 4'h8, 4'hC}; }

    function new(string name = "axi_read_tx");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("READ  addr=0x%0h data=0x%08h rresp=%0b",
                         araddr, rdata, rresp);
    endfunction
endclass

// === axi4lite_if.sv ===
// AXI4-Lite Interface
// Bundles all 5 channels into one interface object.
// The UVM driver and monitor access signals through this interface
// rather than connecting to individual ports directly.
// Clocking blocks enforce setup/hold timing for driver and monitor.


interface axi4lite_if #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4
)(
    input logic aclk,
    input logic aresetn
);

    // Write Address Channel
    logic                   awvalid;
    logic                   awready;
    logic [ADDR_WIDTH-1:0]  awaddr;
    logic [2:0]             awprot;

    // Write Data Channel
    logic                   wvalid;
    logic                   wready;
    logic [DATA_WIDTH-1:0]  wdata;
    logic [DATA_WIDTH/8-1:0] wstrb;

    // Write Response Channel
    logic                   bvalid;
    logic                   bready;
    logic [1:0]             bresp;

    // Read Address Channel
    logic                   arvalid;
    logic                   arready;
    logic [ADDR_WIDTH-1:0]  araddr;
    logic [2:0]             arprot;

    // Read Data Channel
    logic                   rvalid;
    logic                   rready;
    logic [DATA_WIDTH-1:0]  rdata;
    logic [1:0]             rresp;

    // Driver clocking block — drives signals 1ns before clock edge (setup time)
    clocking driver_cb @(posedge aclk);
        default input #1 output #1;
        // Write Address Channel
        output awvalid, awaddr, awprot;
        input  awready;
        // Write Data Channel
        output wvalid, wdata, wstrb;
        input  wready;
        // Write Response Channel
        input  bvalid, bresp;
        output bready;
        // Read Address Channel
        output arvalid, araddr, arprot;
        input  arready;
        // Read Data Channel
        input  rvalid, rdata, rresp;
        output rready;
    endclocking

    // Monitor clocking block — samples signals after clock edge
    clocking monitor_cb @(posedge aclk);
        default input #1;
        input awvalid, awready, awaddr, awprot;
        input wvalid,  wready,  wdata,  wstrb;
        input bvalid,  bready,  bresp;
        input arvalid, arready, araddr, arprot;
        input rvalid,  rready,  rdata,  rresp;
    endclocking

    // Modports
    modport DRIVER  (clocking driver_cb,  input aclk, aresetn);
    modport MONITOR (clocking monitor_cb, input aclk, aresetn);

endinterface


// === axi_write_driver.sv ===
class axi_write_driver extends uvm_driver #(axi_write_tx);
    `uvm_component_utils(axi_write_driver)

    virtual axi4lite_if vif; // Use plain virtual interface, not modport

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NO_VIF", "Write driver: virtual interface not found")
    endfunction

    task run_phase(uvm_phase phase);
        axi_write_tx tx;
        vif.awvalid <= 0; vif.awaddr <= 0; vif.awprot <= 0;
        vif.wvalid  <= 0; vif.wdata  <= 0; vif.wstrb  <= 0;
        vif.bready  <= 0;

        @(posedge vif.aresetn);
        @(posedge vif.aclk);

        forever begin
            seq_item_port.get_next_item(tx);
            drive_write(tx);
            seq_item_port.item_done();
        end
    endtask

    task drive_write(axi_write_tx tx);
        // Drive AW and W simultaneously
        @(negedge vif.aclk);
        vif.awvalid <= 1; vif.awaddr <= tx.awaddr; vif.awprot <= 0;
        vif.wvalid  <= 1; vif.wdata  <= tx.wdata;  vif.wstrb  <= tx.wstrb;

        // Wait for AW handshake
        @(posedge vif.aclk);
        while (!(vif.awvalid && vif.awready)) @(posedge vif.aclk);
        @(negedge vif.aclk);
        vif.awvalid <= 0;

        // Wait for W handshake
        @(posedge vif.aclk);
        while (!(vif.wvalid && vif.wready)) @(posedge vif.aclk);
        @(negedge vif.aclk);
        vif.wvalid <= 0;

        // Wait for B response
        vif.bready <= 1;
        @(posedge vif.aclk);
        while (!vif.bvalid) @(posedge vif.aclk);
        tx.bresp = vif.bresp;
        @(negedge vif.aclk);
        vif.bready <= 0;
    endtask
endclass

// === axi_read_driver.sv ===
class axi_read_driver extends uvm_driver #(axi_read_tx);
    `uvm_component_utils(axi_read_driver)

    virtual axi4lite_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NO_VIF", "Read driver: virtual interface not found")
    endfunction

    task run_phase(uvm_phase phase);
        axi_read_tx tx;
        vif.arvalid <= 0; vif.araddr <= 0; vif.arprot <= 0;
        vif.rready  <= 0;

        @(posedge vif.aresetn);
        @(posedge vif.aclk);

        forever begin
            seq_item_port.get_next_item(tx);
            drive_read(tx);
            seq_item_port.item_done();
        end
    endtask

    task drive_read(axi_read_tx tx);
        @(negedge vif.aclk);
        vif.arvalid <= 1; vif.araddr <= tx.araddr; vif.arprot <= 0;

        @(posedge vif.aclk);
        while (!(vif.arvalid && vif.arready)) @(posedge vif.aclk);
        @(negedge vif.aclk);
        vif.arvalid <= 0;

        vif.rready <= 1;
        @(posedge vif.aclk);
        while (!vif.rvalid) @(posedge vif.aclk);
        tx.rdata = vif.rdata;
        tx.rresp = vif.rresp;
        @(negedge vif.aclk);
        vif.rready <= 0;
    endtask
endclass

// === axi_write_monitor.sv ===
class axi_write_monitor extends uvm_monitor;
    `uvm_component_utils(axi_write_monitor)

    virtual axi4lite_if vif;
    uvm_analysis_port #(axi_write_tx) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NO_VIF", "Write monitor: virtual interface not found")
    endfunction

    task run_phase(uvm_phase phase);
        @(posedge vif.aresetn);
        @(posedge vif.aclk);
        forever collect_write_transaction();
    endtask

    task collect_write_transaction();
        axi_write_tx tx = axi_write_tx::type_id::create("tx");

        @(posedge vif.aclk);
        while (!(vif.awvalid && vif.awready)) @(posedge vif.aclk);
        tx.awaddr = vif.awaddr;

        while (!(vif.wvalid && vif.wready)) @(posedge vif.aclk);
        tx.wdata = vif.wdata;
        tx.wstrb = vif.wstrb;

        while (!(vif.bvalid && vif.bready)) @(posedge vif.aclk);
        tx.bresp = vif.bresp;

        `uvm_info("WRITE_MON", tx.convert2string(), UVM_MEDIUM)
        ap.write(tx);
    endtask
endclass

// === axi_read_monitor.sv ===
class axi_read_monitor extends uvm_monitor;
    `uvm_component_utils(axi_read_monitor)

    virtual axi4lite_if vif;
    uvm_analysis_port #(axi_read_tx) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NO_VIF", "Read monitor: virtual interface not found")
    endfunction

    task run_phase(uvm_phase phase);
        @(posedge vif.aresetn);
        @(posedge vif.aclk);
        forever collect_read_transaction();
    endtask

    task collect_read_transaction();
        axi_read_tx tx = axi_read_tx::type_id::create("tx");

        @(posedge vif.aclk);
        while (!(vif.arvalid && vif.arready)) @(posedge vif.aclk);
        tx.araddr = vif.araddr;

        while (!(vif.rvalid && vif.rready)) @(posedge vif.aclk);
        tx.rdata = vif.rdata;
        tx.rresp = vif.rresp;

        `uvm_info("READ_MON", tx.convert2string(), UVM_MEDIUM)
        ap.write(tx);
    endtask
endclass

// === axi_scoreboard.sv ===
`uvm_analysis_imp_decl(_write)
`uvm_analysis_imp_decl(_read)

class axi_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(axi_scoreboard)

    uvm_analysis_imp_write #(axi_write_tx, axi_scoreboard) write_export;
    uvm_analysis_imp_read  #(axi_read_tx,  axi_scoreboard) read_export;

    logic [31:0] reg0;
    logic [31:0] reg1;
    logic [31:0] counter;
    localparam STATUS_VALUE = 32'hCAFE_1234;

    int pass_count;
    int fail_count;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        write_export = new("write_export", this);
        read_export  = new("read_export",  this);
        reg0       = 32'h0;
        reg1       = 32'h0;
        counter    = 32'h0;
        pass_count = 0;
        fail_count = 0;
    endfunction

    function void write_write(axi_write_tx tx);
        `uvm_info("SB_WRITE", tx.convert2string(), UVM_MEDIUM)
        case (tx.awaddr[3:2])
            2'd0: begin
                if (tx.bresp !== 2'b00) begin
                    `uvm_error("SB", "REG0 write got SLVERR - expected OKAY")
                    fail_count++;
                end else begin
                    reg0 = tx.wdata;
                    pass_count++;
                    `uvm_info("SB", $sformatf("REG0 write OKAY, model=0x%08h", reg0), UVM_MEDIUM)
                end
            end
            2'd1: begin
                if (tx.bresp !== 2'b00) begin
                    `uvm_error("SB", "REG1 write got SLVERR - expected OKAY")
                    fail_count++;
                end else begin
                    reg1 = tx.wdata;
                    pass_count++;
                    `uvm_info("SB", $sformatf("REG1 write OKAY, model=0x%08h", reg1), UVM_MEDIUM)
                end
            end
            2'd2: begin
                if (tx.bresp !== 2'b10) begin
                    `uvm_error("SB", $sformatf("STATUS write expected SLVERR, got %0b", tx.bresp))
                    fail_count++;
                end else begin
                    pass_count++;
                    `uvm_info("SB", "STATUS write correctly returned SLVERR", UVM_MEDIUM)
                end
            end
            2'd3: begin
                if (tx.bresp !== 2'b10) begin
                    `uvm_error("SB", $sformatf("COUNTER write expected SLVERR, got %0b", tx.bresp))
                    fail_count++;
                end else begin
                    pass_count++;
                    `uvm_info("SB", "COUNTER write correctly returned SLVERR", UVM_MEDIUM)
                end
            end
        endcase
    endfunction

    function void write_read(axi_read_tx tx);
        logic [31:0] expected;
        `uvm_info("SB_READ", tx.convert2string(), UVM_MEDIUM)
        case (tx.araddr[3:2])
            2'd0: expected = reg0;
            2'd1: expected = reg1;
            2'd2: expected = STATUS_VALUE;
            2'd3: begin
                expected = counter;
                counter  = counter + 1;
            end
            default: expected = 32'hDEAD_DEAD;
        endcase
        if (tx.rdata !== expected) begin
            `uvm_error("SB", $sformatf(
                "READ MISMATCH addr=0x%0h expected=0x%08h actual=0x%08h",
                tx.araddr, expected, tx.rdata))
            fail_count++;
        end else begin
            pass_count++;
            `uvm_info("SB", $sformatf(
                "READ PASS addr=0x%0h data=0x%08h", tx.araddr, tx.rdata), UVM_MEDIUM)
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("SB", $sformatf(
            "\n========================================\nSCOREBOARD SUMMARY\nPASS: %0d\nFAIL: %0d\n%s\n========================================",
            pass_count, fail_count,
            (fail_count == 0) ? "ALL CHECKS PASSED" : "SOME CHECKS FAILED"),
            UVM_NONE)
    endfunction

endclass

// === axi_write_agent.sv ===
class axi_write_agent extends uvm_agent;
    `uvm_component_utils(axi_write_agent)
    axi_write_driver  driver;
    axi_write_monitor monitor;
    uvm_sequencer #(axi_write_tx) sequencer;
    uvm_analysis_port #(axi_write_tx) ap;
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap      = new("ap", this);
        monitor = axi_write_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            driver    = axi_write_driver::type_id::create("driver", this);
            sequencer = uvm_sequencer #(axi_write_tx)::type_id::create("sequencer", this);
        end
    endfunction
    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction
endclass

// === axi_read_agent.sv ===
class axi_read_agent extends uvm_agent;
    `uvm_component_utils(axi_read_agent)
    axi_read_driver  driver;
    axi_read_monitor monitor;
    uvm_sequencer #(axi_read_tx) sequencer;
    uvm_analysis_port #(axi_read_tx) ap;
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap      = new("ap", this);
        monitor = axi_read_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            driver    = axi_read_driver::type_id::create("driver", this);
            sequencer = uvm_sequencer #(axi_read_tx)::type_id::create("sequencer", this);
        end
    endfunction
    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction
endclass

// === axi_sequences.sv ===
// AXI4-Lite UVM Sequences
// Sequences generate stimulus transactions and send them to the sequencer,
// which forwards them to the driver.
//
// Write sequences:
//   axi_write_seq        : single write to a specific address/data
//   axi_write_ro_seq     : write to a read-only register (expects SLVERR)
//   axi_rand_write_seq   : randomized writes across all addresses
//
// Read sequences:
//   axi_read_seq         : single read from a specific address
//   axi_rand_read_seq    : randomized reads across all addresses


// ============================================================
// Base write sequence
// ============================================================
class axi_write_seq extends uvm_sequence #(axi_write_tx);
    `uvm_object_utils(axi_write_seq)

    // Configurable fields — set by the test before starting
    logic [3:0]  addr;
    logic [31:0] data;

    function new(string name = "axi_write_seq");
        super.new(name);
    endfunction

    task body();
        axi_write_tx tx;
        tx = axi_write_tx::type_id::create("tx");
        start_item(tx);
        if (!tx.randomize() with { awaddr == addr; wdata == data; })
            `uvm_fatal("RAND_FAIL", "Write transaction randomization failed")
        finish_item(tx);
    endtask
endclass

// ============================================================
// Write to read-only register (STATUS or COUNTER)
// Expects SLVERR response — scoreboard will verify
// ============================================================
class axi_write_ro_seq extends uvm_sequence #(axi_write_tx);
    `uvm_object_utils(axi_write_ro_seq)

    logic [3:0]  addr; // should be 4'h8 (STATUS) or 4'hC (COUNTER)
    logic [31:0] data;

    function new(string name = "axi_write_ro_seq");
        super.new(name);
    endfunction

    task body();
        axi_write_tx tx;
        tx = axi_write_tx::type_id::create("tx");
        start_item(tx);
        if (!tx.randomize() with { awaddr == addr; wdata == data; })
            `uvm_fatal("RAND_FAIL", "Write RO transaction randomization failed")
        finish_item(tx);
    endtask
endclass

// ============================================================
// Randomized write sequence — multiple writes to random addresses
// ============================================================
class axi_rand_write_seq extends uvm_sequence #(axi_write_tx);
    `uvm_object_utils(axi_rand_write_seq)

    int unsigned num_txns = 8; // configurable number of transactions

    function new(string name = "axi_rand_write_seq");
        super.new(name);
    endfunction

    task body();
        axi_write_tx tx;
        repeat (num_txns) begin
            tx = axi_write_tx::type_id::create("tx");
            start_item(tx);
            if (!tx.randomize())
                `uvm_fatal("RAND_FAIL", "Random write transaction randomization failed")
            finish_item(tx);
        end
    endtask
endclass

// ============================================================
// Base read sequence
// ============================================================
class axi_read_seq extends uvm_sequence #(axi_read_tx);
    `uvm_object_utils(axi_read_seq)

    logic [3:0] addr;

    function new(string name = "axi_read_seq");
        super.new(name);
    endfunction

    task body();
        axi_read_tx tx;
        tx = axi_read_tx::type_id::create("tx");
        start_item(tx);
        if (!tx.randomize() with { araddr == addr; })
            `uvm_fatal("RAND_FAIL", "Read transaction randomization failed")
        finish_item(tx);
    endtask
endclass

// ============================================================
// Randomized read sequence
// ============================================================
class axi_rand_read_seq extends uvm_sequence #(axi_read_tx);
    `uvm_object_utils(axi_rand_read_seq)

    int unsigned num_txns = 8;

    function new(string name = "axi_rand_read_seq");
        super.new(name);
    endfunction

    task body();
        axi_read_tx tx;
        repeat (num_txns) begin
            tx = axi_read_tx::type_id::create("tx");
            start_item(tx);
            if (!tx.randomize())
                `uvm_fatal("RAND_FAIL", "Random read transaction randomization failed")
            finish_item(tx);
        end
    endtask
endclass


// === axi_env.sv ===
// AXI4-Lite UVM Environment
// Top-level UVM component that instantiates and connects:
//   - write_agent (active): drives and monitors AW/W/B channels
//   - read_agent  (active): drives and monitors AR/R channels
//   - scoreboard           : checks read data against reference model
//
// The connect_phase wires monitor analysis ports → scoreboard exports,
// following the "truth, not intent" principle: only observed transactions
// reach the scoreboard, never driver intentions.


class axi_env extends uvm_env;
    `uvm_component_utils(axi_env)

    // Agents
    axi_write_agent write_agent;
    axi_read_agent  read_agent;

    // Scoreboard
    axi_scoreboard  scoreboard;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        write_agent = axi_write_agent::type_id::create("write_agent", this);
        read_agent  = axi_read_agent::type_id::create("read_agent",  this);
        scoreboard  = axi_scoreboard::type_id::create("scoreboard",  this);
    endfunction

    function void connect_phase(uvm_phase phase);
        // Connect write monitor → scoreboard write export
        // (monitor observes AW/W/B channels, reports completed write transactions)
        write_agent.ap.connect(scoreboard.write_export);

        // Connect read monitor → scoreboard read export
        // (monitor observes AR/R channels, reports completed read transactions)
        read_agent.ap.connect(scoreboard.read_export);
    endfunction

endclass


// === axi_test.sv ===
// AXI4-Lite UVM Test
// Top-level test class. Instantiates the environment, sets up the
// virtual interface in config_db, and runs the test sequences.
//
// Test scenario:
//   1. Write known values to REG0 and REG1
//   2. Read back REG0 and REG1 — scoreboard verifies match
//   3. Write to STATUS (read-only) — scoreboard verifies SLVERR
//   4. Write to COUNTER (read-only) — scoreboard verifies SLVERR
//   5. Read STATUS — scoreboard verifies CAFE_1234
//   6. Read COUNTER three times — scoreboard verifies 0, 1, 2
//   7. Randomized writes then reads — scoreboard verifies all
//   8. Overwrite REG0 and REG1, read back — scoreboard verifies update


class axi_test extends uvm_test;
    `uvm_component_utils(axi_test)

    axi_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = axi_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        // Sequences
        axi_write_seq      wr_seq;
        axi_write_ro_seq   wr_ro_seq;
        axi_read_seq       rd_seq;
        axi_rand_write_seq rand_wr_seq;
        axi_rand_read_seq  rand_rd_seq;

        phase.raise_objection(this);

        // Allow reset to complete
        #50;

        // -------------------------------------------------------
        // 1. Write known values to REG0 and REG1
        // -------------------------------------------------------
        wr_seq = axi_write_seq::type_id::create("wr_seq");
        wr_seq.addr = 4'h0; wr_seq.data = 32'hDEAD_BEEF;
        wr_seq.start(env.write_agent.sequencer);

        wr_seq = axi_write_seq::type_id::create("wr_seq");
        wr_seq.addr = 4'h4; wr_seq.data = 32'h1234_5678;
        wr_seq.start(env.write_agent.sequencer);

        // -------------------------------------------------------
        // 2. Read back REG0 and REG1
        // -------------------------------------------------------
        rd_seq = axi_read_seq::type_id::create("rd_seq");
        rd_seq.addr = 4'h0;
        rd_seq.start(env.read_agent.sequencer);

        rd_seq = axi_read_seq::type_id::create("rd_seq");
        rd_seq.addr = 4'h4;
        rd_seq.start(env.read_agent.sequencer);

        // -------------------------------------------------------
        // 3. Write to STATUS (read-only) — expect SLVERR
        // -------------------------------------------------------
        wr_ro_seq = axi_write_ro_seq::type_id::create("wr_ro_seq");
        wr_ro_seq.addr = 4'h8; wr_ro_seq.data = 32'hFFFF_FFFF;
        wr_ro_seq.start(env.write_agent.sequencer);

        // -------------------------------------------------------
        // 4. Write to COUNTER (read-only) — expect SLVERR
        // -------------------------------------------------------
        wr_ro_seq = axi_write_ro_seq::type_id::create("wr_ro_seq");
        wr_ro_seq.addr = 4'hC; wr_ro_seq.data = 32'hFFFF_FFFF;
        wr_ro_seq.start(env.write_agent.sequencer);

        // -------------------------------------------------------
        // 5. Read STATUS — expect CAFE_1234
        // -------------------------------------------------------
        rd_seq = axi_read_seq::type_id::create("rd_seq");
        rd_seq.addr = 4'h8;
        rd_seq.start(env.read_agent.sequencer);

        // -------------------------------------------------------
        // 6. Read COUNTER three times — expect 0, 1, 2
        // -------------------------------------------------------
        repeat(3) begin
            rd_seq = axi_read_seq::type_id::create("rd_seq");
            rd_seq.addr = 4'hC;
            rd_seq.start(env.read_agent.sequencer);
        end

        // -------------------------------------------------------
        // 7. Randomized writes then reads
        // -------------------------------------------------------
        rand_wr_seq = axi_rand_write_seq::type_id::create("rand_wr_seq");
        rand_wr_seq.num_txns = 8;
        rand_wr_seq.start(env.write_agent.sequencer);

        rand_rd_seq = axi_rand_read_seq::type_id::create("rand_rd_seq");
        rand_rd_seq.num_txns = 8;
        rand_rd_seq.start(env.read_agent.sequencer);

        // -------------------------------------------------------
        // 8. Overwrite REG0 and REG1, read back
        // -------------------------------------------------------
        wr_seq = axi_write_seq::type_id::create("wr_seq");
        wr_seq.addr = 4'h0; wr_seq.data = 32'hAAAA_AAAA;
        wr_seq.start(env.write_agent.sequencer);

        wr_seq = axi_write_seq::type_id::create("wr_seq");
        wr_seq.addr = 4'h4; wr_seq.data = 32'hBBBB_BBBB;
        wr_seq.start(env.write_agent.sequencer);

        rd_seq = axi_read_seq::type_id::create("rd_seq");
        rd_seq.addr = 4'h0;
        rd_seq.start(env.read_agent.sequencer);

        rd_seq = axi_read_seq::type_id::create("rd_seq");
        rd_seq.addr = 4'h4;
        rd_seq.start(env.read_agent.sequencer);

        #100;
        phase.drop_objection(this);
    endtask

endclass


