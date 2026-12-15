`timescale 1ns / 1ps

interface axistream_if #(
    parameter int DWIDTH = 32
) (
    input logic aclk
);
    logic              tvalid;
    logic              tready;
    logic [DWIDTH-1:0] tdata;

    modport master (
        output tvalid, tdata,
        input  tready
    );

    modport slave (
        input  tvalid, tdata,
        output tready
    );

endinterface
