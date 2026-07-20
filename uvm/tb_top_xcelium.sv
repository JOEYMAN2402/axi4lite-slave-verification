`include "uvm_macros.svh"
import uvm_pkg::*;

module tb_top;

    logic aclk;
    logic aresetn;

    initial aclk = 0;
    always #5 aclk = ~aclk;

    initial begin
        aresetn = 0;
        repeat(3) @(posedge aclk);
        @(negedge aclk);
        aresetn = 1;
    end

    axi4lite_if #(.DATA_WIDTH(32), .ADDR_WIDTH(4)) axi_if (
        .aclk    (aclk),
        .aresetn (aresetn)
    );

    axi4lite_slave #(
        .DATA_WIDTH(32),
        .ADDR_WIDTH(4)
    ) dut (
        .aclk     (aclk),
        .aresetn  (aresetn),
        .awvalid  (axi_if.awvalid),
        .awready  (axi_if.awready),
        .awaddr   (axi_if.awaddr),
        .awprot   (axi_if.awprot),
        .wvalid   (axi_if.wvalid),
        .wready   (axi_if.wready),
        .wdata    (axi_if.wdata),
        .wstrb    (axi_if.wstrb),
        .bvalid   (axi_if.bvalid),
        .bready   (axi_if.bready),
        .bresp    (axi_if.bresp),
        .arvalid  (axi_if.arvalid),
        .arready  (axi_if.arready),
        .araddr   (axi_if.araddr),
        .arprot   (axi_if.arprot),
        .rvalid   (axi_if.rvalid),
        .rready   (axi_if.rready),
        .rdata    (axi_if.rdata),
        .rresp    (axi_if.rresp)
    );

    initial begin
        // Set plain virtual interface - works with all components
        uvm_config_db #(virtual axi4lite_if)::set(null, "*", "vif", axi_if);
        run_test("axi_test");
    end

    initial begin
        #500000;
        `uvm_fatal("TIMEOUT", "Simulation exceeded 500us")
    end

    initial begin
        $dumpfile("axi_uvm_sim.vcd");
        $dumpvars(0, tb_top);
    end

endmodule
