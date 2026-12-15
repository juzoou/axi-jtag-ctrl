`timescale 1ns / 1ps


module axi_jtag_ctrl #(
    parameter int CLK_DIV_SZ = 7,
    parameter int SCALER_VALUE = 10
) (
    input logic s_axi_aclk,
    input logic s_axi_aresetn,

    axi4lite_if.slave s_axi,

    axistream_if.master axis_tdi_tms,
    axistream_if.slave axis_tdo,

    axistream_if.master axis_cmd,

    output logic jtag_rstn,
    output logic jtag_enable,

    input logic jtag_done,
    input logic instant_tdo,
    input logic jtag_transmit,

    output logic [CLK_DIV_SZ-1:0] scaler,

    output logic irq
);

    typedef logic [11:0] laddr_t;

    enum laddr_t {
        C_CTRL_REG = 'h000,
        C_STAT_REG = 'h004,
        C_CMD_REG = 'h008,
        C_DATA_REG = 'h100
    } Regs_t;

    typedef struct packed {
        logic [CLK_DIV_SZ-1:0] scaler;
        logic enable;
        logic reset;
    } reg_ctrl_t;

    typedef struct packed {
        logic cmd_ready;   // <--- 1 = в cmd_fifo есть место
        logic tx_ready;    // <--- 1 = в txfifo есть место
        logic transmit;
        logic done;
        logic instant_tdo;
        logic tdo_valid;
    } reg_stat_t;

    typedef struct packed {
        jtag_pkg::jtag_cmd cmd;
    } reg_cmd_t;

    reg_ctrl_t ctrl, ctrl_in;
    reg_stat_t stat;
    
    logic cfg_reset_i;
    reg_cmd_t cmd_reg;

    // AXI4-Lite decoder:
    laddr_t s_axi_waddr, s_axi_raddr;
    logic [31:0] s_axi_wdata, s_axi_rdata;
    logic s_axi_wren, s_axi_rden;

    axi4lite_slave axi4lite_inst (
        .s_aclk(s_axi_aclk), .s_aresetn(s_axi_aresetn), .s_axi(s_axi),
        .waddr(s_axi_waddr), .wdata(s_axi_wdata), .wren(s_axi_wren),
        .raddr(s_axi_raddr), .rdata(s_axi_rdata), .rden(s_axi_rden));

    assign ctrl_in = s_axi_wdata;

    always_ff @(posedge s_axi_aclk) begin : write_regs
        if (!s_axi_aresetn) begin
            cfg_reset_i <= 0;

            ctrl.enable <= 0;
            ctrl.scaler <= SCALER_VALUE;

            cmd_reg <= '0;
        end
        else begin
            cfg_reset_i <= 0;

            if (s_axi_wren) begin
                case (s_axi_waddr)
                C_CTRL_REG: begin
                    if (ctrl_in.reset) begin
                        cfg_reset_i <= 1;
                    end

                    ctrl.enable <= ctrl_in.enable;
                    ctrl.scaler <= ctrl_in.scaler;
                end
                C_CMD_REG: begin
                    cmd_reg <= s_axi_wdata;
                end
                endcase
            end
        end
    end : write_regs

    always_comb begin : read_regs
        case (s_axi_raddr)
            C_CTRL_REG: s_axi_rdata = ctrl;
            C_STAT_REG: s_axi_rdata = stat;
            C_CMD_REG:  s_axi_rdata = cmd_reg;
            C_DATA_REG: s_axi_rdata = axis_tdo.tdata; 
            default: s_axi_rdata = 0;
        endcase
    end : read_regs


    // Reset controller
    jtag_mst_reset resetgen (.axi_clk(s_axi_aclk), .axi_aresetn(s_axi_aresetn),
        .cfg_reset_i(cfg_reset_i), .cfg_reset_o(ctrl.reset),
        .resetn_o(jtag_rstn));


    // DATA_REG -> AXISTREAM (TDI_TMS)
    always_ff @(posedge s_axi_aclk) begin
        if (!jtag_rstn) begin
            axis_tdi_tms.tvalid <= 0;
            axis_tdi_tms.tdata <= '0;
        end
        else begin
            if (s_axi_wren && (s_axi_waddr == C_DATA_REG)) begin
                axis_tdi_tms.tvalid <= 1'b1;
                axis_tdi_tms.tdata  <= s_axi_wdata;
            end
            else if (axis_tdi_tms.tready) begin
                axis_tdi_tms.tvalid <= 1'b0;
            end
        end
    end

    // AXISTREAM (TDO) -> DATA_REG
    always_ff @(posedge s_axi_aclk) begin
        if (!jtag_rstn) begin
            axis_tdo.tready <= 0;
        end
        else begin 
            if (axis_tdo.tvalid && s_axi_rden && (s_axi_raddr == C_DATA_REG)) begin
                axis_tdo.tready <= 1;
            end
            else begin
                axis_tdo.tready <= 0;
            end
        end
    end

    // CMD_REG -> AXISTREAM (CMD)
    always_ff @(posedge s_axi_aclk) begin
        if (!jtag_rstn) begin
            axis_cmd.tvalid <= 0;
            axis_cmd.tdata <= 0;
        end
        else begin 
            if (s_axi_wren && (s_axi_waddr == C_CMD_REG)) begin
                axis_cmd.tvalid <= 1'b1;
                axis_cmd.tdata  <= s_axi_wdata;
            end
            else if (axis_cmd.tready) begin
                axis_cmd.tvalid <= 1'b0;
            end
        end
    end

    logic pirq, pirq_r;
    assign pirq = jtag_done; 

    always_ff @(posedge s_axi_aclk) begin
        if (!jtag_rstn) begin
            irq <= '0;
            pirq_r <= '0;
        end
        else begin
            pirq_r <= pirq;
            irq <= {pirq_r, pirq} == 2'b01; // it twitches at the end of each command. a rework is needed to twitch at the end of all commands in the FIFO(!cmdfifo_dout.tvalid;)
        end
    end 
    
    assign stat.cmd_ready = axis_cmd.tready && !axis_cmd.tvalid;
    assign stat.tx_ready  = axis_tdi_tms.tready && !axis_tdi_tms.tvalid;

    assign stat.tdo_valid = axis_tdo.tvalid;
    assign stat.done = jtag_done;
    assign stat.instant_tdo = instant_tdo;
    assign stat.transmit = jtag_transmit;

    assign scaler = ctrl.scaler;
    assign jtag_enable = ctrl.enable;

endmodule


module jtag_mst_reset #(
    parameter int RESET_LENGTH = 8
) (
    input logic axi_clk,        // Axi4Lite clock
    input logic axi_aresetn,    // Axi4Lite aresetn
    input logic cfg_reset_i,    // Axi4Lite config reset input
    output logic cfg_reset_o,   // Axi4Lite config reset output
    
    output logic resetn_o
);

    logic [RESET_LENGTH-1:0] resetn_shift;

    // Generate reset
    always_ff @(posedge axi_clk) begin : reset_int
        if (!axi_aresetn) begin
            resetn_shift <= 0;

            resetn_o <= 0;
            cfg_reset_o <= 1;
        end
        else if (cfg_reset_i) begin
            resetn_shift <= 0;

            resetn_o <= 0;
            cfg_reset_o <= 1;
        end
        else begin
            resetn_shift <= { resetn_shift, 1'b1 };

            resetn_o    <=  resetn_shift[RESET_LENGTH-1];
            cfg_reset_o <= ~resetn_shift[RESET_LENGTH-1];
        end
    end

endmodule
