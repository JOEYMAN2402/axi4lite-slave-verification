// AXI4-Lite Slave — 4-Register Map
// Same register layout as the APB slave for direct protocol comparison:
//   Offset 0x00 : REG0    — read/write
//   Offset 0x04 : REG1    — read/write
//   Offset 0x08 : STATUS  — read-only (fixed 32'hCAFE_1234)
//   Offset 0x0C : COUNTER — increments on every read
//
// AXI4-Lite has 5 channels, each with independent VALID/READY handshake:
//   AW  (Write Address) : AWVALID/AWREADY, AWADDR, AWPROT
//   W   (Write Data)    : WVALID/WREADY,   WDATA,  WSTRB
//   B   (Write Response): BVALID/BREADY,   BRESP
//   AR  (Read Address)  : ARVALID/ARREADY, ARADDR, ARPROT
//   R   (Read Data)     : RVALID/RREADY,   RDATA,  RRESP
//
// A transfer on any channel occurs when both VALID and READY are high
// on the same rising clock edge.
//
// RESP encoding (AXI4-Lite uses 2-bit response):
//   2'b00 = OKAY   — normal successful completion
//   2'b10 = SLVERR — slave error (e.g. write to read-only register)

module axi4lite_slave #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4
)(
    input  wire                   aclk,
    input  wire                   aresetn,    // active-low synchronous reset

    // Write Address Channel
    input  wire                   awvalid,
    output reg                    awready,
    input  wire [ADDR_WIDTH-1:0]  awaddr,
    input  wire [2:0]             awprot,     // protection type (ignored here)

    // Write Data Channel
    input  wire                   wvalid,
    output reg                    wready,
    input  wire [DATA_WIDTH-1:0]  wdata,
    input  wire [DATA_WIDTH/8-1:0] wstrb,     // byte strobes (ignored here, full word writes)

    // Write Response Channel
    output reg                    bvalid,
    input  wire                   bready,
    output reg  [1:0]             bresp,

    // Read Address Channel
    input  wire                   arvalid,
    output reg                    arready,
    input  wire [ADDR_WIDTH-1:0]  araddr,
    input  wire [2:0]             arprot,     // protection type (ignored here)

    // Read Data Channel
    output reg                    rvalid,
    input  wire                   rready,
    output reg  [DATA_WIDTH-1:0]  rdata,
    output reg  [1:0]             rresp
);

    // Register file
    reg [DATA_WIDTH-1:0] reg0;
    reg [DATA_WIDTH-1:0] reg1;
    reg [DATA_WIDTH-1:0] counter;
    localparam STATUS_VALUE = 32'hCAFE_1234;

    // Internal write address register (captured when AW handshake completes)
    reg [ADDR_WIDTH-1:0] wr_addr_reg;
    reg                  wr_addr_valid; // AW handshake done, waiting for W

    // RESP encoding
    localparam OKAY   = 2'b00;
    localparam SLVERR = 2'b10;

    // -----------------------------------------------------------------------
    // Write Address Channel (AW)
    // Accept write address immediately when presented
    // -----------------------------------------------------------------------
    always @(posedge aclk) begin
        if (!aresetn) begin
            awready      <= 1'b0;
            wr_addr_reg  <= 0;
            wr_addr_valid <= 1'b0;
        end else begin
            if (awvalid && awready) begin
                // Handshake complete — capture address, deassert ready
                wr_addr_reg   <= awaddr;
                wr_addr_valid <= 1'b1;
                awready       <= 1'b0;
            end else if (!wr_addr_valid) begin
                // Ready to accept a new write address
                awready <= 1'b1;
            end else begin
                awready <= 1'b0;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Write Data Channel (W) + Write Response Channel (B)
    // -----------------------------------------------------------------------
    always @(posedge aclk) begin
        if (!aresetn) begin
            wready  <= 1'b0;
            bvalid  <= 1'b0;
            bresp   <= OKAY;
            reg0    <= 0;
            reg1    <= 0;
            wr_addr_valid <= 1'b0;
        end else begin
            // Deassert bvalid once master accepts response
            if (bvalid && bready) begin
                bvalid        <= 1'b0;
                wr_addr_valid <= 1'b0;
            end

            // Accept write data when address is already captured
            if (wr_addr_valid && !bvalid) begin
                wready <= 1'b1;
                if (wvalid && wready) begin
                    wready <= 1'b0;
                    bvalid <= 1'b1;
                    case (wr_addr_reg[3:2])
                        2'd0: begin reg0 <= wdata; bresp <= OKAY;   end
                        2'd1: begin reg1 <= wdata; bresp <= OKAY;   end
                        2'd2: begin               bresp <= SLVERR; end // STATUS: read-only
                        2'd3: begin               bresp <= SLVERR; end // COUNTER: read-only
                        default: bresp <= SLVERR;
                    endcase
                end
            end else if (!wr_addr_valid) begin
                wready <= 1'b0;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Read Address Channel (AR) + Read Data Channel (R)
    // -----------------------------------------------------------------------
    always @(posedge aclk) begin
        if (!aresetn) begin
            arready <= 1'b0;
            rvalid  <= 1'b0;
            rdata   <= 0;
            rresp   <= OKAY;
            counter <= 0;
        end else begin
            // Deassert rvalid once master accepts data
            if (rvalid && rready) begin
                rvalid  <= 1'b0;
            end

            // Accept read address and return data
            if (!rvalid) begin
                arready <= 1'b1;
                if (arvalid && arready) begin
                    arready <= 1'b0;
                    rvalid  <= 1'b1;
                    rresp   <= OKAY;
                    case (araddr[3:2])
                        2'd0: rdata <= reg0;
                        2'd1: rdata <= reg1;
                        2'd2: rdata <= STATUS_VALUE;
                        2'd3: begin
                            rdata   <= counter;
                            counter <= counter + 1'b1;
                        end
                        default: begin rdata <= 32'hDEAD_DEAD; rresp <= SLVERR; end
                    endcase
                end
            end else begin
                arready <= 1'b0;
            end
        end
    end

endmodule
