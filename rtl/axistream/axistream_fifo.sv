`timescale 1ns / 1ps

module axistream_fifo #(
    parameter int DATA_WIDTH = 32,
    parameter int FIFO_DEPTH = 1024
) (
    input  logic        s_axis_aclk,
    input  logic        s_axis_aresetn,
    axistream_if.slave  s_axis,

    input  logic        m_axis_aclk,
    axistream_if.master m_axis
);
    localparam int ADDR_WIDTH = $clog2(FIFO_DEPTH);

    logic [ADDR_WIDTH:0] wr_ptr, wr_ptr_next;
    logic [ADDR_WIDTH:0] rd_ptr, rd_ptr_next;

    logic wr_en, rd_en;
    logic empty, full;
    logic pipe_valid, pipe_ce;

    // Write logic
    assign wr_en       = s_axis.tvalid && s_axis.tready;
    assign wr_ptr_next = wr_ptr + wr_en;
    assign full        = (wr_ptr_next[ADDR_WIDTH] != rd_ptr[ADDR_WIDTH]) &&
                         (wr_ptr_next[ADDR_WIDTH-1:0] == rd_ptr[ADDR_WIDTH-1:0]);

    always_ff @(posedge s_axis_aclk) begin
        if (!s_axis_aresetn) begin
            wr_ptr        <= '0;
            s_axis.tready <= 1'b0;
        end else begin
            wr_ptr        <= wr_ptr_next;
            s_axis.tready <= !full;
        end
    end

    // Read logic (with 1-stage BRAM output register)
    assign rd_en       = !empty && (!pipe_valid || !m_axis.tvalid || m_axis.tready);
    assign pipe_ce     = pipe_valid && (!m_axis.tvalid || m_axis.tready);
    assign rd_ptr_next = rd_ptr + rd_en;

    always_ff @(posedge s_axis_aclk) begin
        if (!s_axis_aresetn) begin
            rd_ptr <= '0;
            empty  <= 1'b1;
        end else begin
            rd_ptr <= rd_ptr_next;
            empty  <= (rd_ptr_next == wr_ptr);
        end
    end

    always_ff @(posedge s_axis_aclk) begin
        if (!s_axis_aresetn) begin
            pipe_valid    <= 1'b0;
            m_axis.tvalid <= 1'b0;
        end else begin
            if (rd_en) begin
                pipe_valid <= 1'b1;
            end else if (!m_axis.tvalid || m_axis.tready) begin
                pipe_valid <= 1'b0;
            end

            if (pipe_ce) begin
                m_axis.tvalid <= 1'b1;
            end else if (m_axis.tready) begin
                m_axis.tvalid <= 1'b0;
            end
        end
    end

    syncram_2p #(
        .DATA_WIDTH (DATA_WIDTH),
        .RAM_DEPTH  (FIFO_DEPTH)
    ) mem_inst (
        .clka   (s_axis_aclk),
        .addra  (wr_ptr[ADDR_WIDTH-1:0]),
        .wea    (wr_en),
        .dina   (s_axis.tdata),
        .clkb   (m_axis_aclk),
        .addrb  (rd_ptr[ADDR_WIDTH-1:0]),
        .enb    (rd_en),
        .rstb   (!s_axis_aresetn),
        .regceb (pipe_ce),
        .doutb  (m_axis.tdata)
    );

endmodule
