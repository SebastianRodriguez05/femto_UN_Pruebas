# =============================================================================
#  calculator.S del repositorio del curso (cicamargoba/VLSI, tinytapeout/firmware/asm)
#  en femto_UN V5. Los .S del curso se copian sin cambios; solo se agregan
#  inicio.S (nop inicial) y calculadora.ld (todo en la flash).
#  Toolchain: xPack riscv-none-elf-gcc (otro: make CROSS=riscv64-unknown-elf)
#
#     make          -> calculadora.hex (para spiflash.v) y calculadora.lst
# =============================================================================
CROSS   ?= riscv-none-elf
AFLAGS   = -march=rv32i -mabi=ilp32
# inicio.o primero: el nop queda en la dirección 0 y luego sigue calculator.S
OBJECTS  = inicio.o calculator.o getchar.o putchar.o mult.o bin_to_bcd.o

all: calculadora.hex calculadora.lst

calculadora.elf: $(OBJECTS) calculadora.ld
	$(CROSS)-ld -T calculadora.ld -m elf32lriscv -nostdlib -N -o $@ $(OBJECTS)

calculadora.hex: calculadora.elf
	$(CROSS)-objcopy -O verilog $< $@

calculadora.lst: calculadora.elf
	$(CROSS)-objdump -d $< > $@

%.o: %.S
	$(CROSS)-as $(AFLAGS) -c $< -o $@

clean:
	rm -f *.o *.elf

.PHONY: all clean
