add_wave_group "1_SYS_&_IRQ"
add_wave -into "1_SYS_&_IRQ" /jtag_ctrl_tb/s_axi_aclk
add_wave -into "1_SYS_&_IRQ" /jtag_ctrl_tb/s_axi_aresetn
add_wave -into "1_SYS_&_IRQ" /jtag_ctrl_tb/DUT/jtag_rstn
add_wave -into "1_SYS_&_IRQ" /jtag_ctrl_tb/DUT/jtag_enable
add_wave -into "1_SYS_&_IRQ" /jtag_ctrl_tb/irq

add_wave_group "2_JTAG_PINS"
add_wave -into "2_JTAG_PINS" /jtag_ctrl_tb/tck
add_wave -into "2_JTAG_PINS" /jtag_ctrl_tb/tms
add_wave -into "2_JTAG_PINS" /jtag_ctrl_tb/tdi
add_wave -into "2_JTAG_PINS" /jtag_ctrl_tb/tdo

add_wave_group "3_CMD_FIFO"
add_wave -into "3_CMD_FIFO" /jtag_ctrl_tb/DUT/axis_cmd/tvalid
add_wave -into "3_CMD_FIFO" /jtag_ctrl_tb/DUT/axis_cmd/tready
add_wave -into "3_CMD_FIFO" -radix hex /jtag_ctrl_tb/DUT/axis_cmd/tdata
add_wave -into "3_CMD_FIFO" /jtag_ctrl_tb/DUT/jtag_mst/cmd_fifo_dout/tvalid
add_wave -into "3_CMD_FIFO" /jtag_ctrl_tb/DUT/jtag_mst/cmd_fifo_dout/tready
add_wave -into "3_CMD_FIFO" -radix unsigned /jtag_ctrl_tb/DUT/jtag_mst/cmd_r

add_wave_group "4_JTAG_FSM"
add_wave -into "4_JTAG_FSM" /jtag_ctrl_tb/DUT/jtag_mst/state
add_wave -into "4_JTAG_FSM" -radix unsigned /jtag_ctrl_tb/DUT/jtag_mst/cycles_remaining
add_wave -into "4_JTAG_FSM" -radix unsigned /jtag_ctrl_tb/DUT/jtag_mst/tx_bit_idx
add_wave -into "4_JTAG_FSM" -radix bin /jtag_ctrl_tb/DUT/jtag_mst/tx_shreg
add_wave -into "4_JTAG_FSM" -radix unsigned /jtag_ctrl_tb/DUT/jtag_mst/rx_bit_cnt
add_wave -into "4_JTAG_FSM" -radix bin /jtag_ctrl_tb/DUT/jtag_mst/rx_shreg

add_wave_group "5_DATA_FIFOS"
add_wave -into "5_DATA_FIFOS" /jtag_ctrl_tb/DUT/axis_tdi_tms/tvalid
add_wave -into "5_DATA_FIFOS" /jtag_ctrl_tb/DUT/axis_tdi_tms/tready
add_wave -into "5_DATA_FIFOS" -radix hex /jtag_ctrl_tb/DUT/axis_tdi_tms/tdata
add_wave -into "5_DATA_FIFOS" /jtag_ctrl_tb/DUT/axis_tdo/tvalid
add_wave -into "5_DATA_FIFOS" /jtag_ctrl_tb/DUT/axis_tdo/tready
add_wave -into "5_DATA_FIFOS" -radix hex /jtag_ctrl_tb/DUT/axis_tdo/tdata

add_wave_group "6_STATUS_REG"
add_wave -into "6_STATUS_REG" /jtag_ctrl_tb/DUT/axi_jtag_ctrl/stat

run all