`timescale 1ns / 1ps


package jtag_pkg;

    parameter int BIT_CNT_WIDTH = 14;
    
    typedef enum logic[2:0] {
        TDI, TMS, TMS_TDI, CLOCK, SET_TDI_TMS
    } cmd_type;

    typedef struct packed {
        logic en_tdo;
        cmd_type cmd;
        logic [BIT_CNT_WIDTH - 1: 0] size;
        logic set_tdi;
        logic set_tms;
    } jtag_cmd;

endpackage


module jtag_mst #(
    parameter int DATA_WIDTH = 32,
    parameter int CLK_DIV_SZ = 7,
    parameter int FIFO_DEPTH = 512
) (
    input logic aclk,
    input logic aresetn,

    input logic enable,

    axistream_if.slave axis_tdi_tms,
    axistream_if.master axis_tdo,

    axistream_if.slave axis_cmd,

    input logic [CLK_DIV_SZ-1:0] scaler, 

    output logic tck,
    output logic tms,
    output logic tdi,
    input logic tdo,

    output logic instant_tdo, // status reg
    output logic done,
    output logic transmit
);

    assign instant_tdo = tdo;

    axistream_if #(.DWIDTH(DATA_WIDTH)) txfifo_dout (aclk);
    axistream_if #(.DWIDTH(DATA_WIDTH)) rxfifo_din (aclk);
    axistream_if #(.DWIDTH($bits(jtag_pkg::jtag_cmd))) cmd_fifo_dout (aclk);

    jtag_pkg::jtag_cmd fifo_cmd;
    assign fifo_cmd = cmd_fifo_dout.tdata;

    // FIFOs

    axistream_fifo #(
        .DATA_WIDTH        (DATA_WIDTH),
        .FIFO_DEPTH        (FIFO_DEPTH)
    ) txfifo (
        .s_axis_aclk   (aclk),
        .s_axis_aresetn(aresetn),
        .s_axis        (axis_tdi_tms),
        .m_axis_aclk   (aclk),
        .m_axis        (txfifo_dout)
    );

    axistream_fifo #(
        .DATA_WIDTH        (DATA_WIDTH),
        .FIFO_DEPTH        (FIFO_DEPTH)
    ) rxfifo (
        .s_axis_aclk   (aclk),
        .s_axis_aresetn(aresetn),
        .s_axis        (rxfifo_din),
        .m_axis_aclk   (aclk),
        .m_axis        (axis_tdo)
    );

    axistream_fifo #(
        .DATA_WIDTH        ($bits(jtag_pkg::jtag_cmd)),
        .FIFO_DEPTH        (FIFO_DEPTH)
    ) cmdfifo (
        .s_axis_aclk   (aclk),
        .s_axis_aresetn(aresetn),
        .s_axis        (axis_cmd),
        .m_axis_aclk   (aclk),
        .m_axis        (cmd_fifo_dout)
    );

	typedef enum logic[2:0] {
        IDLE,
        TRANSFER,
        WAIT,
        DONE
    } state_t;

    state_t state;

    logic [CLK_DIV_SZ-1:0] tck_cnt;
    
    logic [jtag_pkg::BIT_CNT_WIDTH-1:0] cycles_remaining;   // JTAG cycles left
    logic [DATA_WIDTH-1:0]    tx_shreg;           // current word from TX FIFO
    logic [$clog2(DATA_WIDTH):0] tx_bit_idx;    // tx_shreg bit index 
    logic [DATA_WIDTH-1:0]    rx_shreg;           // accumulate TDO
    logic [$clog2(DATA_WIDTH):0] rx_bit_cnt;    // number of bits collected in rx_shreg

    jtag_pkg::jtag_cmd cmd_r;

    always_comb begin
        cmd_fifo_dout.tready = enable && (state == IDLE) && 
                    ((fifo_cmd.cmd == jtag_pkg::SET_TDI_TMS) || 
                    (fifo_cmd.cmd == jtag_pkg::CLOCK) || 
                    (txfifo_dout.tvalid && rxfifo_din.tready));
    end
    
    always_comb begin
        case (cmd_r.cmd)
            jtag_pkg::TDI: begin
                tms = 0;
                tdi = tx_shreg[DATA_WIDTH - 1];
            end
            jtag_pkg::TMS: begin
                tms = tx_shreg[DATA_WIDTH - 1];
                tdi = 0;
            end
            jtag_pkg::TMS_TDI: begin
                tms = tx_shreg[DATA_WIDTH - 1];
                tdi = tx_shreg[DATA_WIDTH - 2];
            end
            jtag_pkg::CLOCK, jtag_pkg::SET_TDI_TMS: begin
                tms = cmd_r.set_tms;
                tdi = cmd_r.set_tdi;
            end
            default: begin
                tms = tx_shreg[DATA_WIDTH - 1];
                tdi = 0;
            end
        endcase
    end     

    logic tdo_hold, holding;

    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            state <= IDLE;
            cycles_remaining <= '0;
            tx_shreg <= '0;
            tx_bit_idx <= '0;
            rx_shreg <= '0;
            rx_bit_cnt <= '0;
            done <= 1'b0;
            txfifo_dout.tready <= 1'b0;
            rxfifo_din.tvalid <= 1'b0;
            rxfifo_din.tdata <= '0;
            cmd_r <= 0;            
            tck_cnt <= 0;
            tck <= 0;
            transmit <= 0;

            tdo_hold <= 0;
            holding <= 0;
        end
        else begin
            if (enable) begin
                txfifo_dout.tready <= 1'b0;
                rxfifo_din.tvalid <= 1'b0;

                case(state)
                    IDLE: begin
                        tck <= 0;
                        tck_cnt <= 0;
                        if(cmd_fifo_dout.tvalid && cmd_fifo_dout.tready) begin
                            done <= 1'b0;
                            cmd_r <= fifo_cmd;
                            cycles_remaining <= fifo_cmd.size;

                            if (fifo_cmd.cmd == jtag_pkg::CLOCK) begin
                                state <= TRANSFER;
                            end
                            else if (txfifo_dout.tvalid && rxfifo_din.tready && fifo_cmd.cmd != jtag_pkg::SET_TDI_TMS) begin
                                rx_bit_cnt <= '0;
                                rx_shreg <= '0;
                                tx_bit_idx <= '0;
                                tx_shreg <= txfifo_dout.tdata;
                                txfifo_dout.tready <= 1;
                                state <= TRANSFER;
                            end
                        end
                    end

                    TRANSFER: begin
                        tck_cnt <= tck_cnt + 1;
                        transmit <= 1;

                        if(tck_cnt == scaler) begin
                            tck_cnt <= 0;

                            tck <= ~tck;

                            if (~tck) begin  // transition 0 -> 1
                                if(cmd_r.en_tdo && cmd_r.cmd != jtag_pkg::CLOCK) begin
                                    if(rx_bit_cnt < DATA_WIDTH) begin
                                        rx_bit_cnt <= rx_bit_cnt + 1;
                                        rx_shreg <= {tdo, rx_shreg[DATA_WIDTH - 1 : 1]};
                                    end
                                    else begin
                                        tdo_hold <= tdo;
                                        holding <= 1;
                                    end
                                end
                            end

                            if (tck) begin   // transition 1 -> 0
                                cycles_remaining <= cycles_remaining - 1;

                                if (rx_bit_cnt == DATA_WIDTH) begin
                                    if (rxfifo_din.tready) begin
                                        rxfifo_din.tdata  <= rx_shreg;
                                        rxfifo_din.tvalid <= 1'b1;

                                        if (holding) begin
                                            rx_shreg   <= {tdo_hold, {(DATA_WIDTH - 1){1'b0}}};
                                            rx_bit_cnt <= 1;
                                            holding    <= 0;
                                        end else begin
                                            rx_bit_cnt <= 0;
                                            rx_shreg   <= '0;
                                        end
                                    end else if (cycles_remaining != 0) begin
                                        state <= WAIT;
                                    end
                                end

                                case (cmd_r.cmd)
                                    jtag_pkg::CLOCK: begin
                                        // nothing changes
                                    end
                                    jtag_pkg::TDI, jtag_pkg::TMS: begin
                                        if (tx_bit_idx < DATA_WIDTH - 1) begin
                                            tx_bit_idx <= tx_bit_idx + 1;
                                            tx_shreg   <= {tx_shreg[DATA_WIDTH - 2: 0], 1'b0};
                                        end else if (cycles_remaining != 0) begin
                                            if (txfifo_dout.tvalid) begin
                                                tx_bit_idx         <= 0;
                                                txfifo_dout.tready <= 1'b1;
                                                tx_shreg           <= txfifo_dout.tdata;
                                            end else begin
                                                state <= WAIT;
                                            end
                                        end
                                    end

                                    jtag_pkg::TMS_TDI: begin
                                        if (tx_bit_idx < DATA_WIDTH - 2) begin
                                            tx_bit_idx <= tx_bit_idx + 2;
                                            tx_shreg   <= {tx_shreg[DATA_WIDTH - 3:0], 2'b0};
                                        end else if (cycles_remaining != 0) begin
                                            if (txfifo_dout.tvalid) begin
                                                tx_bit_idx         <= 0;
                                                txfifo_dout.tready <= 1'b1;
                                                tx_shreg           <= txfifo_dout.tdata;
                                            end else begin
                                                state <= WAIT;
                                            end
                                        end
                                    end
                                endcase

                                if (cycles_remaining == 0) begin
                                    state <= DONE;
                                end
                            end

                        end
                    end

                    WAIT: begin
                        if (txfifo_dout.tvalid && rxfifo_din.tready) begin
                            state <= TRANSFER;
                        end
                    end

                    DONE: begin
                    if (cmd_r.en_tdo && cmd_r.cmd != jtag_pkg::CLOCK && rx_bit_cnt != 0) begin
                            if (rxfifo_din.tready) begin
                                rxfifo_din.tdata <= rx_shreg;
                                rxfifo_din.tvalid <= 1;
                                
                                rx_bit_cnt <= 0;
                                rx_shreg <= '0;

                                done <= 1'b1;
                                transmit <= 0;
                                state <= IDLE;
                            end else begin
                                state <= DONE;
                            end
                        end else begin
                            done <= 1'b1;
                            transmit <= 0;
                            state <= IDLE;
                        end
                    end

                    default: state <= IDLE;
                endcase
            end 
        end
    end

endmodule
