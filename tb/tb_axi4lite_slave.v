// Directed testbench for axi4lite_slave
// Tests:
//   1. Reset behavior
//   2. Write to REG0, read back
//   3. Write to REG1, read back
//   4. Write to STATUS (read-only) — expect SLVERR response
//   5. Read STATUS — expect CAFE_1234
//   6. Read COUNTER — expect it increments on each read
//   7. Write to COUNTER (read-only) — expect SLVERR response

`timescale 1ns/1ps

module tb_axi4lite_slave;

    parameter DATA_WIDTH = 32;
    parameter ADDR_WIDTH = 4;
    parameter CLK_PERIOD = 10;

    // Clock and reset
    reg aclk;
    reg aresetn;

    // Write Address Channel
    reg                    awvalid;
    wire                   awready;
    reg  [ADDR_WIDTH-1:0]  awaddr;
    reg  [2:0]             awprot;

    // Write Data Channel
    reg                    wvalid;
    wire                   wready;
    reg  [DATA_WIDTH-1:0]  wdata;
    reg  [DATA_WIDTH/8-1:0] wstrb;

    // Write Response Channel
    wire                   bvalid;
    reg                    bready;
    wire [1:0]             bresp;

    // Read Address Channel
    reg                    arvalid;
    wire                   arready;
    reg  [ADDR_WIDTH-1:0]  araddr;
    reg  [2:0]             arprot;

    // Read Data Channel
    wire                   rvalid;
    reg                    rready;
    wire [DATA_WIDTH-1:0]  rdata;
    wire [1:0]             rresp;

    // DUT instantiation
    axi4lite_slave #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH)
    ) dut (
        .aclk    (aclk),
        .aresetn (aresetn),
        .awvalid (awvalid), .awready(awready), .awaddr(awaddr), .awprot(awprot),
        .wvalid  (wvalid),  .wready (wready),  .wdata (wdata),  .wstrb (wstrb),
        .bvalid  (bvalid),  .bready (bready),  .bresp (bresp),
        .arvalid (arvalid), .arready(arready), .araddr(araddr), .arprot(arprot),
        .rvalid  (rvalid),  .rready (rready),  .rdata (rdata),  .rresp (rresp)
    );

    // Clock generation
    initial aclk = 0;
    always #(CLK_PERIOD/2) aclk = ~aclk;

    // Test tracking
    integer pass_count = 0;
    integer fail_count = 0;

    task check;
        input [127:0] name;
        input         condition;
        begin
            if (condition) begin
                $display("PASS: %s", name);
                pass_count = pass_count + 1;
            end else begin
                $display("FAIL: %s", name);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // AXI4-Lite write task
    // Drives AW and W channels, waits for B response
    task axi_write;
        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] data;
        output [1:0]           resp;
        begin
            // Drive AW and W simultaneously
            @(negedge aclk);
            awvalid = 1; awaddr = addr; awprot = 0;
            wvalid  = 1; wdata  = data; wstrb = 4'hF;

            // Wait for AW handshake
            @(posedge aclk);
            while (!awready) @(posedge aclk);
            @(negedge aclk);
            awvalid = 0;

            // Wait for W handshake
            @(posedge aclk);
            while (!wready) @(posedge aclk);
            @(negedge aclk);
            wvalid = 0;

            // Wait for B response
            bready = 1;
            @(posedge aclk);
            while (!bvalid) @(posedge aclk);
            resp = bresp;
            @(negedge aclk);
            bready = 0;
        end
    endtask

    // AXI4-Lite read task
    task axi_read;
        input  [ADDR_WIDTH-1:0] addr;
        output [DATA_WIDTH-1:0] data;
        output [1:0]            resp;
        begin
            @(negedge aclk);
            arvalid = 1; araddr = addr; arprot = 0;

            // Wait for AR handshake
            @(posedge aclk);
            while (!arready) @(posedge aclk);
            @(negedge aclk);
            arvalid = 0;

            // Wait for R response
            rready = 1;
            @(posedge aclk);
            while (!rvalid) @(posedge aclk);
            data = rdata;
            resp = rresp;
            @(negedge aclk);
            rready = 0;
        end
    endtask

    reg [DATA_WIDTH-1:0] rd_data;
    reg [1:0]            rd_resp, wr_resp;

    initial begin
        // Initialise all master signals
        aresetn = 0;
        awvalid = 0; awaddr = 0; awprot = 0;
        wvalid  = 0; wdata  = 0; wstrb  = 4'hF;
        bready  = 0;
        arvalid = 0; araddr = 0; arprot = 0;
        rready  = 0;

        // ---------------------------------------------------------------
        // TEST 1: Reset
        // ---------------------------------------------------------------
        repeat(3) @(posedge aclk);
        aresetn = 1;
        // Wait one cycle for slave to come out of reset and assert awready
        @(posedge aclk); #1;
        check("T1: awready asserted after reset", awready == 1);
        check("T1: rvalid deasserted after reset",  rvalid  == 0);
        check("T1: bvalid deasserted after reset",  bvalid  == 0);

        // ---------------------------------------------------------------
        // TEST 2: Write REG0, read back
        // ---------------------------------------------------------------
        axi_write(4'h0, 32'hDEAD_BEEF, wr_resp);
        check("T2: write REG0 OKAY response", wr_resp == 2'b00);

        axi_read(4'h0, rd_data, rd_resp);
        check("T2: read REG0 = 0xDEADBEEF", rd_data == 32'hDEAD_BEEF);
        check("T2: read REG0 OKAY response", rd_resp == 2'b00);

        // ---------------------------------------------------------------
        // TEST 3: Write REG1, read back
        // ---------------------------------------------------------------
        axi_write(4'h4, 32'h1234_5678, wr_resp);
        check("T3: write REG1 OKAY response", wr_resp == 2'b00);

        axi_read(4'h4, rd_data, rd_resp);
        check("T3: read REG1 = 0x12345678", rd_data == 32'h1234_5678);
        check("T3: read REG1 OKAY response", rd_resp == 2'b00);

        // ---------------------------------------------------------------
        // TEST 4: Write to STATUS (read-only) — expect SLVERR
        // ---------------------------------------------------------------
        axi_write(4'h8, 32'hFFFF_FFFF, wr_resp);
        check("T4: write STATUS returns SLVERR", wr_resp == 2'b10);

        // STATUS should still return CAFE_1234 unchanged
        axi_read(4'h8, rd_data, rd_resp);
        check("T4: STATUS unchanged = 0xCAFE1234", rd_data == 32'hCAFE_1234);
        check("T4: read STATUS OKAY response",     rd_resp == 2'b00);

        // ---------------------------------------------------------------
        // TEST 5: COUNTER increments on each read
        // ---------------------------------------------------------------
        axi_read(4'hC, rd_data, rd_resp);
        check("T5: first COUNTER read = 0",  rd_data == 32'h0);
        check("T5: read COUNTER OKAY",        rd_resp == 2'b00);

        axi_read(4'hC, rd_data, rd_resp);
        check("T5: second COUNTER read = 1", rd_data == 32'h1);

        axi_read(4'hC, rd_data, rd_resp);
        check("T5: third COUNTER read = 2",  rd_data == 32'h2);

        // ---------------------------------------------------------------
        // TEST 6: Write to COUNTER (read-only) — expect SLVERR
        // ---------------------------------------------------------------
        axi_write(4'hC, 32'hFFFF_FFFF, wr_resp);
        check("T6: write COUNTER returns SLVERR", wr_resp == 2'b10);

        // COUNTER should continue from where it was (3 reads done, next = 3)
        axi_read(4'hC, rd_data, rd_resp);
        check("T6: COUNTER continues at 3 after failed write", rd_data == 32'h3);

        // ---------------------------------------------------------------
        // TEST 7: REG0 and REG1 are independent
        // ---------------------------------------------------------------
        axi_write(4'h0, 32'hAAAA_AAAA, wr_resp);
        axi_write(4'h4, 32'hBBBB_BBBB, wr_resp);

        axi_read(4'h0, rd_data, rd_resp);
        check("T7: REG0 = 0xAAAAAAAA", rd_data == 32'hAAAA_AAAA);

        axi_read(4'h4, rd_data, rd_resp);
        check("T7: REG1 = 0xBBBBBBBB", rd_data == 32'hBBBB_BBBB);

        // ---------------------------------------------------------------
        // SUMMARY
        // ---------------------------------------------------------------
        $display("");
        $display("========================================");
        $display("SIMULATION COMPLETE");
        $display("PASS: %0d", pass_count);
        $display("FAIL: %0d", fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED");
        $display("========================================");
        $finish;
    end

    // Timeout watchdog
    initial begin
        #200000;
        $display("TIMEOUT");
        $finish;
    end

    // Waveform dump
    initial begin
        $dumpfile("axi_sim.vcd");
        $dumpvars(0, tb_axi4lite_slave);
    end

endmodule
