`timescale 1ns / 1ps

interface axi4lite_if #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32
) (
    input logic aclk
);
    localparam int STRB_WIDTH = DATA_WIDTH / 8;

    typedef logic [ADDR_WIDTH-1:0] addr_t;
    typedef logic [DATA_WIDTH-1:0] data_t;
    typedef logic [STRB_WIDTH-1:0] strb_t;

    addr_t       awaddr;
    logic [2:0]  awprot;
    logic        awvalid;
    logic        awready;

    data_t       wdata;
    strb_t       wstrb;
    logic        wvalid;
    logic        wready;

    logic [1:0]  bresp;
    logic        bvalid;
    logic        bready;

    addr_t       araddr;
    logic [2:0]  arprot;
    logic        arvalid;
    logic        arready;

    data_t       rdata;
    logic [1:0]  rresp;
    logic        rvalid;
    logic        rready;

    modport master (
        output awaddr, awprot, awvalid, input awready,
        output wdata, wstrb, wvalid, input wready,
        input  bresp, bvalid, output bready,
        output araddr, arprot, arvalid, input arready,
        input  rdata, rresp, rvalid, output rready
    );

    modport slave (
        input  awaddr, awprot, awvalid, output awready,
        input  wdata, wstrb, wvalid, output wready,
        output bresp, bvalid, input bready,
        input  araddr, arprot, arvalid, output arready,
        output rdata, rresp, rvalid, input rready
    );

endinterface


module axi4lite_slave #(
    parameter int ADDR_WIDTH = 12,
    parameter int DATA_WIDTH = 32
) (
    input  logic                  s_aclk,
    input  logic                  s_aresetn,
    axi4lite_if.slave             s_axi,

    output logic [ADDR_WIDTH-1:0] waddr,
    output logic [DATA_WIDTH-1:0] wdata,
    output logic                  wren,

    output logic [ADDR_WIDTH-1:0] raddr,
    input  logic [DATA_WIDTH-1:0] rdata,
    output logic                  rden
);
    localparam logic [1:0] RESP_OKAY = 2'b00;

    // Write channel
    always_ff @(posedge s_aclk) begin
        if (!s_aresetn) begin
            s_axi.awready <= 1'b0;
            s_axi.wready  <= 1'b0;
            s_axi.bvalid  <= 1'b0;
            s_axi.bresp   <= RESP_OKAY;
            waddr         <= '0;
        end else begin
            s_axi.awready <= 1'b1;

            if (s_axi.awvalid && s_axi.awready) begin
                s_axi.awready <= 1'b0;
                waddr         <= s_axi.awaddr;
                s_axi.wready  <= 1'b1;
            end

            if (s_axi.wvalid && s_axi.wready) begin
                s_axi.wready <= 1'b0;
                s_axi.bresp  <= RESP_OKAY;
                s_axi.bvalid <= 1'b1;
            end

            if (s_axi.bready && s_axi.bvalid) begin
                s_axi.bvalid <= 1'b0;
            end
        end
    end

    assign wdata = s_axi.wdata;
    assign wren  = s_axi.wvalid && s_axi.wready;

    // Read channel
    always_ff @(posedge s_aclk) begin
        if (!s_aresetn) begin
            s_axi.arready <= 1'b0;
            s_axi.rvalid  <= 1'b0;
            s_axi.rdata   <= '0;
            s_axi.rresp   <= RESP_OKAY;
        end else begin
            s_axi.arready <= 1'b1;

            if (s_axi.arvalid && s_axi.arready) begin
                s_axi.arready <= 1'b0;
                s_axi.rdata   <= rdata;
                s_axi.rresp   <= RESP_OKAY;
                s_axi.rvalid  <= 1'b1;
            end

            if (s_axi.rvalid && s_axi.rready) begin
                s_axi.rvalid <= 1'b0;
            end
        end
    end

    assign raddr = s_axi.araddr;
    assign rden  = s_axi.rvalid && s_axi.rready;

endmodule
