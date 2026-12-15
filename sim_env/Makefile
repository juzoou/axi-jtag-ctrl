TOP = jtag_ctrl_tb

RTL_DIR = ../rtl
TB_DIR  = ../testbench

AXI_DIR = $(RTL_DIR)/axi
AXISTREAM_DIR = $(RTL_DIR)/axistream
GENERIC_DIR = $(RTL_DIR)/generic

AXI_SRC = $(AXI_DIR)/axi4lite.sv 
AXISTREAM_SRC = $(AXISTREAM_DIR)/axistream.sv $(AXISTREAM_DIR)/axistream_fifo.sv 
GENERIC_SRC = $(GENERIC_DIR)/syncram_2p.sv

JTAG_SRC = $(RTL_DIR)/jtagmst/jtag_mst.sv $(RTL_DIR)/jtagmst/axi_jtag_ctrl.sv $(RTL_DIR)/jtagmst/axi_jtag_mst.sv

RTL_SRC = $(GENERIC_SRC) $(AXI_SRC) $(AXISTREAM_SRC) $(JTAG_SRC)

TB_SRC  = $(TB_DIR)/jtag_ctrl_tb.sv

SNAPSHOT = $(TOP)_snap
OUT_DIR  = out

SEED ?= 
SEED_FLAG = $(if $(SEED),-sv_seed $(SEED),)

#verbosity
v = @

.PHONY: run gui clean

all: run

$(OUT_DIR):
	mkdir -p $(OUT_DIR)

$(OUT_DIR)/compile.stamp: $(RTL_SRC) $(TB_SRC) | $(OUT_DIR)
	$(v)xvlog -sv $(RTL_SRC) $(TB_SRC) --log $(OUT_DIR)/compile.log
	@touch $(OUT_DIR)/compile.stamp

$(OUT_DIR)/elab.stamp: $(OUT_DIR)/compile.stamp
	$(v)xelab -debug typical -s $(SNAPSHOT) $(TOP) -timescale 1ns/1ps --log $(OUT_DIR)/elab.log
	@touch $(OUT_DIR)/elab.stamp

run: $(OUT_DIR)/elab.stamp
	xsim $(SNAPSHOT) $(SEED_FLAG) -runall --log $(OUT_DIR)/sim.log

gui: $(OUT_DIR)/elab.stamp
	xsim $(SNAPSHOT) $(SEED_FLAG) -gui -tclbatch wave.tcl --log $(OUT_DIR)/sim.log

clean:
	rm -rf $(OUT_DIR) xsim.dir *.log *.jou *.pb *.str *.wdb transcript .Xil