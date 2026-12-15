`timescale 1ns / 1ps


module axi_jtag_mst #(
    parameter int CLK_DIV_SZ = 7
) (
    input logic s_axi_aclk,
    input logic s_axi_aresetn,

    axi4lite_if.slave s_axi,

    output logic irq,

    output logic tck,
    output logic tms,
    output logic tdi,
    input logic tdo
);

    localparam int DATA_WIDTH = s_axi.DATA_WIDTH;

    axistream_if #(.DWIDTH(DATA_WIDTH)) axis_tdi_tms (s_axi_aclk);
    axistream_if #(.DWIDTH(DATA_WIDTH)) axis_tdo (s_axi_aclk);
    axistream_if #(.DWIDTH($bits(jtag_pkg::jtag_cmd))) axis_cmd (s_axi_aclk);

    logic jtag_rstn, jtag_enable;
    logic jtag_done;
    logic jtag_transmit;

    logic instant_tdo;
    logic [CLK_DIV_SZ-1:0] scaler;

    axi_jtag_ctrl #(.CLK_DIV_SZ(CLK_DIV_SZ)
     ) axi_jtag_ctrl (
        .s_axi_aclk   (s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .s_axi        (s_axi),
        .axis_tdi_tms (axis_tdi_tms),
        .axis_tdo     (axis_tdo),
        .axis_cmd     (axis_cmd),
        .jtag_rstn    (jtag_rstn),
        .jtag_enable  (jtag_enable),
        .jtag_done    (jtag_done),
        .instant_tdo  (instant_tdo),
        .jtag_transmit(jtag_transmit),
        .scaler       (scaler),
        .irq          (irq)
    );

    jtag_mst #(.CLK_DIV_SZ(CLK_DIV_SZ),
               .DATA_WIDTH(DATA_WIDTH)
     ) jtag_mst (
        .aclk        (s_axi_aclk),
        .aresetn     (jtag_rstn),
        .enable      (jtag_enable),
        .axis_tdi_tms(axis_tdi_tms),
        .axis_tdo    (axis_tdo),
        .axis_cmd    (axis_cmd),
        .scaler      (scaler),
        .tck         (tck),
        .tms         (tms),
        .tdi         (tdi),
        .tdo         (tdo),
        .instant_tdo (instant_tdo),
        .done        (jtag_done),
        .transmit    (jtag_transmit)
    );


endmodule
