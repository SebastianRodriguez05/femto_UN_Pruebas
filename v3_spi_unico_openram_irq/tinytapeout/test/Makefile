# Makefile de pruebas de Tiny Tapeout (plantilla de TT) para femto_UN V3
#   make             -> RTL
#   make GATES=yes   -> netlist post-layout (gate_level_netlist.v)
# flujo_tt.sh copia aquí los modelos de memoria y el programa.

SIM ?= icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = femto.v femtorv32_quark_un_irq.v MappedSPIBus.v perip_uart.v uart.v regfile_openram.v

# Modelos de la flash y de la RAM (FM25V02 estricta: exige WREN)
MODELOS = $(PWD)/spiflash.v $(PWD)/spiram_estricto.v
# Modelo de la macro OpenRAM (en RTL y en post-layout, donde es una instancia)
MODELOS += $(PWD)/sky130_sram_32x32.v

ifneq ($(GATES),yes)

# Simulación RTL
SIM_BUILD        = sim_build/rtl
COMPILE_ARGS    += -DBENCH
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))

else

# Simulación post-layout
SIM_BUILD        = sim_build/gl
COMPILE_ARGS    += -DGL_TEST
COMPILE_ARGS    += -DFUNCTIONAL
COMPILE_ARGS    += -DUSE_POWER_PINS
COMPILE_ARGS    += -DSIM
COMPILE_ARGS    += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

# config.v de la RAM está en esta carpeta
COMPILE_ARGS    += -I$(PWD) -I$(SRC_DIR)

VERILOG_SOURCES += $(MODELOS) $(PWD)/tb.v
TOPLEVEL = tb
COCOTB_TEST_MODULES = test
PLUSARGS += +firmware=$(PWD)/hello_irq.hex

include $(shell cocotb-config --makefiles)/Makefile.sim
