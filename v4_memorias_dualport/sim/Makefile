# =============================================================================
#  femto_UN V4: pila y RAM de variables en OpenRAM + banco de registros de dos puertos
#  Icarus Verilog 12 + GTKWave + Yosys + cocotb
#
#     make sim            -> simula hello_irq (saludo + 4 IRQ) y abre GTKWave
#     make run            -> solo simula
#     make cocotb         -> pruebas cocotb (activar antes el entorno de cocotb)
#     make firmware       -> ensambla ../firmware/hello_v4.S en hex/hello_v4.hex
#     make synth          -> Yosys: ../sintesis/tt_um_femto_v4.v + synth_stat.txt
#     make area           -> área de celdas + macros (DP_AREA: área de la macro de 2 puertos)
#     make post_sintesis  -> simula la netlist de Yosys con el mismo testbench
#                            (hasta el saludo; con GL_ARGS= corre también las IRQ)
#     make post_layout    -> simula la netlist de LibreLane (../post_layout, generada
#                            con ../tinytapeout/flujo_tt.sh), con los modelos de las macros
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
RTL += $(RTL_DIR)/regfile_dualport.v
# Modelos de simulación de las macros OpenRAM (1 puerto y 2 puertos)
SRAM = $(RTL_DIR)/sky130_sram_32x32.v $(RTL_DIR)/sky130_sram_32x32_1rw1r.v

# Modelo de la flash (el de la V1). La V4 ya no usa la RAM SPI.
MODELS = spiflash.v

TB     = tt_um_femto_TB.v
FW_HEX = hex/hello_v4.hex

all: run

# ----------------------------------------------------------------------------
# Simulación funcional (RTL)
# ----------------------------------------------------------------------------
sim.vvp: $(TB) $(RTL) $(SRAM) $(MODELS)
	$(IVERILOG) -I . -DBENCH -DSIM -o $@ $(TB) $(RTL) $(SRAM) $(MODELS)

run: sim.vvp
	$(VVP) sim.vvp +firmware=$(FW_HEX)

sim: run
	gtkwave tt_um_femto_TB.vcd tt_um_femto_v4.gtkw &

# ----------------------------------------------------------------------------
# Programa (ensamblador mínimo en Python; no hace falta la toolchain RISC-V)
# ----------------------------------------------------------------------------
firmware:
	python3 $(FW_DIR)/rvasm.py $(FW_DIR)/hello_v4.S > $(FW_HEX)

# ----------------------------------------------------------------------------
# Síntesis (Yosys) y simulación post-síntesis
#  -DFUNCTIONAL -DUNIT_DELAY=#1: celdas sin tiempos, 1 unidad de retardo
# ----------------------------------------------------------------------------
CELLS   = verilog_model/sky130_fd_sc_hd.v verilog_model/primitives.v
NETLIST = $(SYN_DIR)/tt_um_femto_v4.v
# Macro sky130_sram_32x32: 287,32 x 152,54 µm (LEF generado con OpenRAM); hay dos.
MACRO_AREA = 43828.79
# Macro de dos puertos sky130_sram_32x32_1rw1r: 373,15 x 201,5 µm (LEF de OpenRAM)
DP_AREA ?= 75189.72
GL_ARGS ?= +solo_saludo

synth:
	cd $(SYN_DIR) && yosys -q -l synth.log -s synth.ys
	@echo "Netlist: $(NETLIST)   (resumen en $(SYN_DIR)/synth_stat.txt)"
	@$(MAKE) -s area

area:
	@awk -v m=$(MACRO_AREA) -v dp=$(DP_AREA) '/Chip area/ {c=$$NF} END { \
	  printf "Celdas estándar:            %10.0f um2\n", c; \
	  printf "Pila (sky130_sram_32x32):   %10.0f um2\n", m; \
	  printf "RAM  (sky130_sram_32x32):   %10.0f um2\n", m; \
	  if (dp > 0) printf "Banco 2 puertos (1rw1r):    %10.0f um2\n", dp; \
	  else        printf "Banco 2 puertos (1rw1r):    sin dato (make area DP_AREA=...)\n"; \
	  printf "Total:                      %10.0f um2\n", c+2*m+dp; \
	  printf "V3: 80364 um2   V2: 87040 um2\n" }' $(SYN_DIR)/synth_stat.txt

post_sintesis: $(NETLIST)
	$(IVERILOG) -DFUNCTIONAL -DUNIT_DELAY=\#1 -I . -o post_sintesis.vvp -s tt_um_femto_TB \
	  $(TB) $(NETLIST) $(SRAM) $(MODELS) $(CELLS)
	$(VVP) post_sintesis.vvp +firmware=$(FW_HEX) $(GL_ARGS)
	gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw &

# ----------------------------------------------------------------------------
# Simulación post-layout: netlist final de LibreLane (flujo de Tiny Tapeout).
# Cada celda tiene pines de alimentación y las macros reciben vccd1/vssd1, por
# eso -DUSE_POWER_PINS. Las tres macros son instancias: las simulan los modelos.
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
