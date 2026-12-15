`timescale 1ns / 1ps

module syncram_2p #(
    parameter int DATA_WIDTH = 32,
    parameter int RAM_DEPTH  = 512
) (
    input  logic                          clka,
    input  logic [$clog2(RAM_DEPTH)-1:0]  addra,
    input  logic                          wea,
    input  logic [DATA_WIDTH-1:0]         dina,

    input  logic                          clkb,
    input  logic [$clog2(RAM_DEPTH)-1:0]  addrb,
    input  logic                          enb,
    input  logic                          rstb,
    input  logic                          regceb,
    output logic [DATA_WIDTH-1:0]         doutb
);
    logic [DATA_WIDTH-1:0] mem [0:RAM_DEPTH-1];
    logic [DATA_WIDTH-1:0] ram_out;

    always_ff @(posedge clka) begin
        if (wea) begin
            mem[addra] <= dina;
        end
    end

    always_ff @(posedge clkb) begin
        if (enb) begin
            ram_out <= mem[addrb];
        end
    end

    always_ff @(posedge clkb) begin
        if (rstb) begin
            doutb <= '0;
        end else if (regceb) begin
            doutb <= ram_out;
        end
    end

endmodule
