# =============================================================================
#  Pruebas por bloques de femto_UN V5 con cocotb (Icarus Verilog)
#  Antes: source ~/venvs/cocotb/bin/activate ; export PATH=~/iverilog12/bin:$PATH
#
#     make ram             ram16x32.v: 16 palabras de la pila / RAM de variables
#     make banco           banco de registros (regfile_openram.v + macro OpenRAM)
#     make decodificador   chip select de cada zona del mapa de memoria
#     make uart            envío de un byte por TX y LED
#     make cpu             núcleo completo con prueba_cpu.S (instrucciones e IRQ)
#     make calculadora     calculator.S del curso: UART en los dos sentidos, pila, flash
#     make todas           las seis, una tras otra
#     make firmware        ensambla prueba_cpu.S en prueba_cpu.hex
#     make clean
# =============================================================================

RTL = ../rtl
COCOTB_MK = $(shell cocotb-config --makefiles)/Makefile.sim

# $(1) módulo de nivel superior, $(2) archivo de pruebas, $(3) fuentes Verilog,
# $(4) opciones extra (variables de entorno delante de make)
define correr
	$(4) $(MAKE) -f $(COCOTB_MK) SIM=icarus TOPLEVEL_LANG=verilog \
	  COCOTB_TOPLEVEL=$(1) COCOTB_TEST_MODULES=$(2) \
	  VERILOG_SOURCES="$(abspath $(3))" \
	  SIM_BUILD=build/$(2) COCOTB_RESULTS_FILE=build/$(2)/results.xml
endef

ram:
	$(call correr,ram16x32,test_ram16x32,$(RTL)/ram16x32.v $(RTL)/icg.v)

banco:
	$(call correr,regfile_openram,test_banco,$(RTL)/regfile_openram.v $(RTL)/sky130_sram_32x32.v)

decodificador:
	$(call correr,decodificador,test_decodificador,$(RTL)/decodificador.v)

# tb_uart.v pone la UART con los parámetros del chip (27 MHz, 208 ciclos por bit)
uart:
	$(call correr,tb_uart,test_uart,tb_uart.v $(RTL)/perip_uart.v $(RTL)/uart.v)

CPU_RTL = tb_cpu.v ../sim/spiflash.v $(RTL)/femto.v $(RTL)/femtorv32_quark_un_irq.v \
          $(RTL)/MappedSPIBus.v $(RTL)/perip_uart.v $(RTL)/uart.v $(RTL)/regfile_openram.v \
          $(RTL)/ram16x32.v $(RTL)/icg.v $(RTL)/decodificador.v $(RTL)/sky130_sram_32x32.v

cpu: prueba_cpu.hex
	$(call correr,tb_cpu,test_cpu,$(CPU_RTL),PLUSARGS="+firmware=$(CURDIR)/prueba_cpu.hex")

# calculadora/calculadora.hex se genera con: make -C calculadora (riscv-none-elf-gcc)
calculadora: calculadora/calculadora.hex
	$(call correr,tb_cpu,test_calculadora,$(CPU_RTL),PLUSARGS="+firmware=$(CURDIR)/calculadora/calculadora.hex")

calculadora/calculadora.hex:
	$(MAKE) -C calculadora

todas:
	$(MAKE) ram banco decodificador uart cpu calculadora
	@if grep -l "<failure" build/*/results.xml; then echo "Fallaron las pruebas de los archivos de arriba"; exit 1; \
	 else echo "Todas las pruebas pasaron"; fi

firmware prueba_cpu.hex: prueba_cpu.S
	python3 ../firmware/rvasm.py prueba_cpu.S > prueba_cpu.hex

clean:
	rm -rf build __pycache__ results.xml *.vcd

.PHONY: ram banco decodificador uart cpu calculadora todas firmware clean
