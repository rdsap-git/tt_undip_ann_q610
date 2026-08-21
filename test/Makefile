# SPDX-License-Identifier: Apache-2.0
SIM ?= icarus
TOPLEVEL_LANG ?= verilog

SRC_DIR = $(PWD)/../src

PROJECT_SOURCES = \
	af.v \
	pe.v \
	ann.v \
	spi_to_axis_deserializer.v \
	axis_to_spi_serializer.v \
	ann_axis_wrapper.v \
	tt_um_undip_ann_q610.v

ifneq ($(GATES),yes)

# RTL simulation
SIM_BUILD = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
VERILOG_SOURCES += $(PWD)/tb.v
COMPILE_ARGS += -DSIM

else

# Gate-level simulation (dijalankan otomatis oleh action gl_test TT
# dengan netlist hasil sintesis + PDK sky130)
SIM_BUILD = sim_build/gl
COMPILE_ARGS += -DGL_TEST
COMPILE_ARGS += -DFUNCTIONAL
COMPILE_ARGS += -DUSE_POWER_PINS
COMPILE_ARGS += -DSIM
COMPILE_ARGS += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/$(PDK)/libs.ref/sky130_fd_sc_hd/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/$(PDK)/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v
VERILOG_SOURCES += $(PWD)/tb.v

endif

# TOPLEVEL = tb (wrapper), BUKAN langsung nama top module -- lihat tb.v
TOPLEVEL = tb

# Nama file test python (tanpa .py)
MODULE = test

export PDK ?= sky130A

include $(shell cocotb-config --makefiles)/Makefile.sim
