# =============================================================================
#  femto_UN V3: V2 + banco de registros en una SRAM de OpenRAM (sky130_sram_32x32)
#  Icarus Verilog 12 + GTKWave + Yosys + cocotb
#
#     make sim            -> simula hello_irq (saludo + 4 IRQ) y abre GTKWave
#     make run            -> solo simula
#     make cocotb         -> pruebas cocotb (activar antes el entorno de cocotb)
#     make firmware       -> ensambla ../firmware/hello_irq.S: hex/hello_irq.hex
#                            (simulación) y hex/hello_irq.bin (ESP32, FPGA)
#     make synth          -> Yosys: ../sintesis/tt_um_femto_v3.v + synth_stat.txt
#     make area           -> área de celdas + área de la macro OpenRAM
#     make post_sintesis  -> simula la netlist de Yosys con el mismo testbench
#                            (hasta el saludo; con GL_ARGS= corre también las IRQ)
#     make post_layout    -> simula la netlist de LibreLane (../post_layout, generada
#                            con ../tinytapeout/flujo_tt.sh), con el modelo de la macro
#     make clean
# =============================================================================

IVERILOG ?= iverilog
VVP      ?= vvp

RTL_DIR = ../rtl
SYN_DIR = ../sintesis
FW_DIR  = ../firmware

RTL  = $(RTL_DIR)/femto.v
RTL += $(RTL_DIR)/femtorv32_quark_un_irq.v
RTL += $(RTL_DIR)/MappedSPIBus.v
RTL += $(RTL_DIR)/perip_uart.v
RTL += $(RTL_DIR)/uart.v
RTL += $(RTL_DIR)/regfile_openram.v
SRAM = $(RTL_DIR)/sky130_sram_32x32.v      # modelo de simulación de la macro

# Modelos de las memorias (los mismos de la V1). spiram_estricto.v exige WREN
# antes de cada escritura, como la FM25V02 real (incluye config.v).
MODELS = spiflash.v spiram_estricto.v

TB     = tt_um_femto_TB.v
FW_HEX = hex/hello_irq.hex

all: run

# ----------------------------------------------------------------------------
# Simulación funcional (RTL)
# ----------------------------------------------------------------------------
sim.vvp: $(TB) $(RTL) $(SRAM) $(MODELS) config.v
	$(IVERILOG) -I . -DBENCH -DSIM -o $@ $(TB) $(RTL) $(SRAM) $(MODELS)

run: sim.vvp
	$(VVP) sim.vvp +firmware=$(FW_HEX)

sim: run
	gtkwave tt_um_femto_TB.vcd tt_um_femto_v3.gtkw &

# ----------------------------------------------------------------------------
# Programa (ensamblador mínimo en Python; no hace falta la toolchain RISC-V)
# ----------------------------------------------------------------------------
firmware:
	python3 $(FW_DIR)/rvasm.py $(FW_DIR)/hello_irq.S hex/hello_irq.bin > $(FW_HEX)

# ----------------------------------------------------------------------------
# Síntesis (Yosys) y simulación post-síntesis
#  -DFUNCTIONAL -DUNIT_DELAY=#1: celdas sin tiempos, 1 unidad de retardo
# ----------------------------------------------------------------------------
CELLS   = verilog_model/sky130_fd_sc_hd.v verilog_model/primitives.v
NETLIST = $(SYN_DIR)/tt_um_femto_v3.v
# Macro sky130_sram_32x32: 287,32 x 152,54 µm (LEF generado con OpenRAM)
MACRO_AREA = 43828.79
GL_ARGS ?= +solo_saludo

synth:
	cd $(SYN_DIR) && yosys -q -l synth.log -s synth.ys
	@echo "Netlist: $(NETLIST)   (resumen en $(SYN_DIR)/synth_stat.txt)"
	@$(MAKE) -s area

area:
	@awk -v m=$(MACRO_AREA) '/Chip area/ {c=$$NF} END { \
	  printf "Celdas estándar:     %10.0f um2\n", c; \
	  printf "Macro OpenRAM:       %10.0f um2  (287,32 x 152,54 um)\n", m; \
	  printf "Total:               %10.0f um2\n", c+m; \
	  printf "V2 (banco con flip-flops): 87040 um2\n" }' $(SYN_DIR)/synth_stat.txt

post_sintesis: $(NETLIST)
	$(IVERILOG) -DFUNCTIONAL -DUNIT_DELAY=\#1 -I . -o post_sintesis.vvp -s tt_um_femto_TB \
	  $(TB) $(NETLIST) $(SRAM) $(MODELS) $(CELLS)
	$(VVP) post_sintesis.vvp +firmware=$(FW_HEX) $(GL_ARGS)
	gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw &

# ----------------------------------------------------------------------------
# Simulación post-layout: netlist final de LibreLane (flujo de Tiny Tapeout).
# Cada celda tiene pines de alimentación y la macro recibe vccd1/vssd1, por eso
# -DUSE_POWER_PINS. La macro es una instancia: la simula el mismo modelo.
# ----------------------------------------------------------------------------
PL_NETLIST ?= ../post_layout/tt_um_femto.v

post_layout: $(PL_NETLIST)
	$(IVERILOG) -DUSE_POWER_PINS -DFUNCTIONAL -DUNIT_DELAY=\#1 -I . -o post_layout.vvp -s tt_um_femto_TB \
	  $(TB) $(PL_NETLIST) $(SRAM) $(MODELS) $(CELLS)
	$(VVP) post_layout.vvp +firmware=$(FW_HEX) $(GL_ARGS)
	gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw &

$(PL_NETLIST):
	@echo "No existe $(PL_NETLIST). Generarla con: cd ../tinytapeout && ./flujo_tt.sh todo"; exit 1

# ----------------------------------------------------------------------------
# Pruebas con cocotb (source ~/venvs/cocotb/bin/activate)
# ----------------------------------------------------------------------------
cocotb:
	$(MAKE) -f $(shell cocotb-config --makefiles)/Makefile.sim \
	  SIM=icarus TOPLEVEL_LANG=verilog TOPLEVEL=tb_cocotb COCOTB_TEST_MODULES=test_femto \
	  VERILOG_SOURCES="$(abspath tb_cocotb.v $(RTL) $(SRAM) $(MODELS))" \
	  COMPILE_ARGS="-DBENCH -I$(CURDIR)" \
	  PLUSARGS="+firmware=$(CURDIR)/$(FW_HEX)" \
	  SIM_BUILD=build_cocotb COCOTB_RESULTS_FILE=build_cocotb/results.xml

clean:
	rm -rf build_cocotb __pycache__
	rm -f sim.vvp post_sintesis.vvp post_layout.vvp *.vcd results.xml

.PHONY: all run sim firmware synth area post_sintesis post_layout cocotb clean
