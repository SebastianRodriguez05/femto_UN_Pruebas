# femto_UN V2 en la Tang Primer 20K Dock
#
#   make esp-firmware  esp32_flash_emu/firmware.h desde ../sim/hex/hello_irq.bin
#   make esp-upload    compila y sube el emulador de flash al ESP32-C6 (arduino-cli)
#   make bitstream     síntesis, place & route y bitstream con Gowin (gw_sh)
#   make prog          carga el bitstream en la FPGA (se pierde al apagar)
#
# El programa se ensambla con:  cd ../sim && make firmware

FS      = build/femto_tang20k/impl/pnr/femto_tang20k.fs
BIN    ?= ../sim/hex/hello_irq.bin
ESP     = $(CURDIR)/esp32_flash_emu
ARDUINO ?= $(HOME)/arduino-cli/arduino-cli
PORT    ?= /dev/ttyACM0

.PHONY: bitstream prog esp-firmware esp-upload clean

bitstream:
	QT_QPA_PLATFORM=offscreen gw_sh build.tcl
	@ls -la $(FS)

prog:
	openFPGALoader -b tangprimer20k $(FS)

esp-firmware:
	python3 bin2h.py $(BIN) $(ESP)/firmware.h

esp-upload:
	$(ARDUINO) compile --fqbn esp32:esp32:esp32c6 $(ESP)
	$(ARDUINO) upload -p $(PORT) --fqbn esp32:esp32:esp32c6 $(ESP)

clean:
	rm -rf build
