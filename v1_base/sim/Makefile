# =============================================================================
#  femto_UN V1: chip fabricado (TTSKY25b) con la RAM y la flash corregidas
#  Simulación RTL y post-síntesis con Icarus Verilog 12 + GTKWave
#
#  Simulación funcional (RTL):
#     make sim             -> simula el programa FW_HEX y abre la vista principal
#     make run             -> solo simula (sin GTKWave)
#     make test_ram        -> prueba completa de la RAM (80 ms) + vista de la RAM
#     make test_ram_original -> la misma prueba con la RAM del chip fabricado
#     make test_31bits     -> escribe 0x9ABCDEF0 y lo lee: RAM nueva vs. fabricada
#     make firmware PROG=x -> ensambla ../firmware/asm/x.S y deja hex/x.hex
#     make cocotb          -> pruebas cocotb (test_femto.py) con hex/hello_ram.hex
#
#  Síntesis y simulación post-síntesis (celdas sky130_fd_sc_hd):
#     make synth           -> Yosys: ../sintesis/tt_um_femto_v1.v + synth_stat.txt
#     make post_sintesis   -> simula la netlist de Yosys (Ctrl+C y `finish` para parar)
#
#  Post-layout (netlist de LibreLane, ver ../tinytapeout):
#     make post_layout     -> simula ../post_layout/tt_um_femto.v
#
#     make clean
#
#  Opciones: FW_HEX=archivo  TIEMPO_MS=N (0 = duración del testbench)  RAM_LOG=1
#            VCD_COMPLETO=1 (vuelca cada celda, como el curso: VCD muy grande)
# =============================================================================

IVERILOG ?= iverilog
VVP      ?= vvp

RTL_DIR = ../rtl
REF_DIR = ../referencia
SYN_DIR = ../sintesis
FW_DIR  = ../firmware/asm

RTL  = $(RTL_DIR)/femto.v
RTL += $(RTL_DIR)/femtorv32_quark.v
RTL += $(RTL_DIR)/perip_uart.v
RTL += $(RTL_DIR)/uart.v
RTL += $(RTL_DIR)/MappedSPIFlash.v
RTL += $(RTL_DIR)/MappedSPIRAM.v

# Modelos de las memorias externas. spiram_estricto.v exige WREN antes de
# cada escritura, como la FM25V02 real (incluye config.v).
MODELS = spiflash.v spiram_estricto.v

TB      = tt_um_femto_TB.v
DEFS    = -DBENCH -DSIM -DPASSTHROUGH_PLL -DBOARD_FREQ=27 -DCPU_FREQ=27
FW_HEX ?= hex/hello_ram.hex
TIEMPO_MS ?= 0
RAM_LOG ?= 0
ifeq ($(RAM_LOG),1)
  PLUSARGS_EXTRA = +ram_log
endif

all: run

# ----------------------------------------------------------------------------
# Simulación funcional (RTL)
# ----------------------------------------------------------------------------
sim.vvp: $(TB) $(RTL) $(MODELS) config.v
	$(IVERILOG) -I . $(DEFS) -o $@ $(TB) $(RTL) $(MODELS)

run: sim.vvp
	$(VVP) sim.vvp +firmware=$(FW_HEX) +tiempo_ms=$(TIEMPO_MS) $(PLUSARGS_EXTRA)

sim: run
	gtkwave tt_um_femto_TB.vcd tt_um_femto_v1.gtkw &

ver_ram:
	gtkwave tt_um_femto_TB.vcd tt_um_femto_ram.gtkw &

PROG ?= hello_ram
firmware:
	$(MAKE) -C $(FW_DIR) clean
	$(MAKE) -C $(FW_DIR) PROG=$(PROG)
	cp $(FW_DIR)/firmware_flash.hex hex/$(PROG).hex

test_ram:
	$(MAKE) run FW_HEX=hex/test_ram_bytes.hex TIEMPO_MS=80 RAM_LOG=1
	$(MAKE) ver_ram

# Misma prueba con la RAM del chip fabricado (referencia/MappedSPIRAM_fabricado.v).
# femto.v se adapta a sus puertos (word_address, sin wmask).
RTL_ORIG = $(filter-out $(RTL_DIR)/femto.v $(RTL_DIR)/MappedSPIRAM.v,$(RTL)) femto_ram_original.v $(REF_DIR)/MappedSPIRAM_fabricado.v

femto_ram_original.v: $(RTL_DIR)/femto.v
	sed -e 's/\.address(mem_address/.word_address(mem_address/' \
	    -e '/\.wmask(mem_wmask)/d' $< > $@

test_ram_original: femto_ram_original.v
	$(IVERILOG) -I . $(DEFS) -o sim_original.vvp $(TB) $(RTL_ORIG) $(MODELS)
	mkdir -p build_original
	cd build_original && $(VVP) ../sim_original.vvp +firmware=../hex/test_ram_bytes.hex +tiempo_ms=80 +ram_log
	mv build_original/tt_um_femto_TB.vcd tt_um_femto_TB_original.vcd
	mv build_original/ram_log.txt ram_log_original.txt
	rmdir build_original
	gtkwave tt_um_femto_TB_original.vcd tt_um_femto_ram_original.gtkw &

test_31bits: femto_ram_original.v
	$(IVERILOG) -I . $(DEFS) -o sim_31_nueva.vvp $(TB) $(RTL) $(MODELS)
	$(IVERILOG) -I . $(DEFS) -o sim_31_original.vvp $(TB) $(RTL_ORIG) $(MODELS)
	mkdir -p build_31
	cd build_31 && $(VVP) ../sim_31_nueva.vvp +firmware=../hex/test_ram_31bits.hex +tiempo_ms=1 +ram_log > /dev/null && \
	  mv tt_um_femto_TB.vcd ../tt_um_femto_TB_31_nueva.vcd && mv ram_log.txt ../ram_log_31_nueva.txt
	cd build_31 && $(VVP) ../sim_31_original.vvp +firmware=../hex/test_ram_31bits.hex +tiempo_ms=1 +ram_log > /dev/null && \
	  mv tt_um_femto_TB.vcd ../tt_um_femto_TB_31_original.vcd && mv ram_log.txt ../ram_log_31_original.txt
	rmdir build_31
	@echo ""
	@echo "Se escribió 0x9ABCDEF0 y se leyó:"
	@echo "  RAM nueva:     $$(grep ' RD ' ram_log_31_nueva.txt)"
	@echo "  RAM fabricada: $$(grep ' RD ' ram_log_31_original.txt)"

# ----------------------------------------------------------------------------
# Síntesis (Yosys) y simulación post-síntesis
#  -DFUNCTIONAL     modelos de celdas sin tiempos (solo la función lógica)
#  -DUNIT_DELAY=#1  cada celda tarda 1 unidad de tiempo
#  Sin BENCH ni SIM: el testbench conecta VPWR/VGND y decodifica TXD.
# ----------------------------------------------------------------------------
CELLS    = verilog_model/sky130_fd_sc_hd.v verilog_model/primitives.v
NETLIST ?= $(SYN_DIR)/tt_um_femto_v1.v
GL_HEX  ?= hex/hello_ram.hex
GL_DEFS  = -DFUNCTIONAL -DUNIT_DELAY=\#1
VCD_COMPLETO ?= 0
ifeq ($(VCD_COMPLETO),1)
  GL_PLUSARGS = +vcd_completo
endif

synth:
	cd $(SYN_DIR) && yosys -q -l synth.log -s synth.ys
	@echo "Netlist: $(NETLIST)   (resumen en $(SYN_DIR)/synth_stat.txt)"

# Ctrl+C pausa vvp; escribir `finish` cierra bien el VCD y se abre GTKWave.
post_sintesis: $(NETLIST)
	$(IVERILOG) $(GL_DEFS) -I . -o post_sintesis.vvp -s tt_um_femto_TB $(TB) $(NETLIST) $(MODELS) $(CELLS)
	trap '' INT; $(VVP) post_sintesis.vvp +firmware=$(GL_HEX) +tiempo_ms=$(TIEMPO_MS) $(GL_PLUSARGS); \
	setsid -f gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw

# ----------------------------------------------------------------------------
# Simulación post-layout: netlist de LibreLane (flujo de Tiny Tapeout de la V1,
# ../tinytapeout/flujo_tt.sh). Es la netlist con pines de alimentación (.pnl):
# cada celda recibe VPWR/VGND/VPB/VNB, por eso -DUSE_POWER_PINS.
# ----------------------------------------------------------------------------
PL_NETLIST ?= ../post_layout/tt_um_femto.v
PL_DEFS     = -DUSE_POWER_PINS $(GL_DEFS)

post_layout: $(PL_NETLIST)
	$(IVERILOG) $(PL_DEFS) -I . -o post_layout.vvp -s tt_um_femto_TB $(TB) $(PL_NETLIST) $(MODELS) $(CELLS)
	trap '' INT; $(VVP) post_layout.vvp +firmware=$(GL_HEX) +tiempo_ms=$(TIEMPO_MS) $(GL_PLUSARGS); \
	setsid -f gtkwave tt_um_femto_TB.vcd tt_um_femto_gl.gtkw

$(PL_NETLIST):
	@echo "No existe $(PL_NETLIST). Generarla con: cd ../tinytapeout && ./flujo_tt.sh todo"; exit 1

# ----------------------------------------------------------------------------
# Pruebas con cocotb (activar antes el entorno: source ~/venvs/cocotb/bin/activate)
# ----------------------------------------------------------------------------
cocotb:
	$(MAKE) -f $(shell cocotb-config --makefiles)/Makefile.sim \
	  SIM=icarus TOPLEVEL_LANG=verilog TOPLEVEL=tb_cocotb COCOTB_TEST_MODULES=test_femto \
	  VERILOG_SOURCES="$(abspath tb_cocotb.v $(RTL) $(MODELS))" \
	  COMPILE_ARGS="-DBENCH -I$(CURDIR)" \
	  PLUSARGS="+firmware=$(CURDIR)/hex/hello_ram.hex" \
	  SIM_BUILD=build_cocotb COCOTB_RESULTS_FILE=build_cocotb/results.xml

clean:
	rm -rf build_cocotb __pycache__ tb_cocotb.vcd
	rm -f sim.vvp sim_original.vvp sim_31_*.vvp post_sintesis.vvp post_layout.vvp a.out *.vcd ram_log*.txt femto_ram_original.v
	rm -rf build_original build_31

.PHONY: all run sim ver_ram firmware test_ram test_ram_original test_31bits synth post_sintesis post_layout cocotb clean
