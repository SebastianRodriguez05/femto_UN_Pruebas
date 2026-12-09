# femto_UN V2 en la Tang Primer 20K Dock
#
#   make imagen     build/flash.bin: ../sim/hex/hello_irq.bin relleno con FF hasta 2 MB
#   make flash      graba build/flash.bin en la flash con un CH341A (flashrom)
#   make bitstream  síntesis, place & route y bitstream con Gowin (gw_sh)
#   make prog       carga el bitstream en la FPGA (se pierde al apagar)
#
# El programa se ensambla con:  cd ../sim && make firmware

FS       = build/femto_tang20k/impl/pnr/femto_tang20k.fs
BIN     ?= ../sim/hex/hello_irq.bin
IMG      = build/flash.bin
FLASH_KB = 2048
FLASHROM ?= sudo flashrom -p ch341a_spi

.PHONY: bitstream prog imagen flash clean

bitstream:
	QT_QPA_PLATFORM=offscreen gw_sh build.tcl
	@ls -la $(FS)

prog:
	openFPGALoader -b tangprimer20k $(FS)

imagen:
	mkdir -p build
	python3 -c "d=open('$(BIN)','rb').read(); open('$(IMG)','wb').write(d+b'\xff'*($(FLASH_KB)*1024-len(d)))"
	@ls -la $(IMG)

flash: imagen
	$(FLASHROM) -w $(IMG)

clean:
	rm -rf build
