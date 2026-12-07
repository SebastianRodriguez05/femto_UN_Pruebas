# =============================================================================
#  femto_UN V5: banco de registros en OpenRAM (un puerto), pila y RAM de variables
#  de 16 palabras en celdas estándar; meta: 4x2 tiles de Tiny Tapeout.
#  Icarus Verilog 12 + GTKWave + Yosys
#
#     make sim            -> simula hello_v5 (saludo + 4 IRQ) y abre GTKWave
#     make run            -> solo simula
#     make firmware       -> ensambla ../firmware/hello_v5.S en hex/hello_v5.hex
#     make synth          -> Yosys: ../sintesis/tt_um_femto_v5.v + synth_stat.txt
#     make area           -> área de celdas + macro del banco
#     make post_sintesis  -> simula la netlist de Yosys con el mismo testbench
#                            (hasta el saludo; con GL_ARGS= corre también las IRQ)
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
RTL += $(RTL_DIR)/ram16x32.v
RTL += $(RTL_DIR)/icg.v
RTL += $(RTL_DIR)/decodificador.v
# Modelo de simulación de la macro OpenRAM del banco
SRAM = $(RTL_DIR)/sky130_sram_32x32.v

# Modelo de la flash (el de la V1). Como en la V4, no hay RAM SPI.
MODELS = spiflash.v

TB     = tt_um_femto_TB.v
FW_HEX = hex/hello_v5.hex

all: run

# ----------------------------------------------------------------------------
# Simulación funcional (RTL)
# ----------------------------------------------------------------------------
sim.vvp: $(TB) $(RTL) $(SRAM) $(MODELS)
	$(IVERILOG) -I . -DBENCH -DSIM -o $@ $(TB) $(RTL) $(SRAM) $(MODELS)

run: sim.vvp
	$(VVP) sim.vvp +firmware=$(FW_HEX)

sim: run
	gtkwave tt_um_femto_TB.vcd tt_um_femto_v5.gtkw &

# ----------------------------------------------------------------------------
# Programa (ensamblador mínimo en Python; no hace falta la toolchain RISC-V)
# ----------------------------------------------------------------------------
firmware:
	python3 $(FW_DIR)/rvasm.py $(FW_DIR)/hello_v5.S > $(FW_HEX)

# ----------------------------------------------------------------------------
# Síntesis (Yosys) y simulación post-síntesis
#  -DFUNCTIONAL -DUNIT_DELAY=#1: celdas sin tiempos, 1 unidad de retardo
# ----------------------------------------------------------------------------
CELLS   = verilog_model/sky130_fd_sc_hd.v verilog_model/primitives.v
NETLIST = $(SYN_DIR)/tt_um_femto_v5.v
# Macro sky130_sram_32x32 del banco: 287,32 x 152,54 µm (LEF de OpenRAM, la de la V3)
MACRO_AREA = 43828.79
GL_ARGS ?= +solo_saludo

synth:
	cd $(SYN_DIR) && yosys -q -l synth.log -s synth.ys
	@echo "Netlist: $(NETLIST)   (resumen en $(SYN_DIR)/synth_stat.txt)"
	@! grep -q 'DLATCH' $(NETLIST) || { echo "ERROR: quedaron latches sin mapear a celdas"; exit 1; }
	@$(MAKE) -s area

area:
	@awk -v m=$(MACRO_AREA) '/Chip area/ {c=$$NF} END { \
	  printf "Celdas estándar (con pila y RAM): %10.0f um2\n", c; \
	  printf "Banco (sky130_sram_32x32):        %10.0f um2\n", m; \
	  printf "Total:                            %10.0f um2\n", c+m; \
	  printf "Bloque 4x2 tiles:                     154113 um2\n"; \
	  printf "V4: 197512 um2   V3: 80364 um2\n" }' $(SYN_DIR)/synth_stat.txt

post_sintesis: $(NETLIST)
	$(IVERILOG) -DFUNCTIONAL -DUNIT_DELAY=\#1 -I . -o post_sintesis.vvp -s tt_um_femto_TB \
	  $(TB) $(NETLIST) $(SRAM) $(MODELS) $(CELLS)
	$(VVP) post_sintesis.vvp +firmware=$(FW_HEX) $(GL_ARGS)
	gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw &

clean:
	rm -f sim.vvp post_sintesis.vvp *.vcd

.PHONY: all run sim firmware synth area post_sintesis clean
