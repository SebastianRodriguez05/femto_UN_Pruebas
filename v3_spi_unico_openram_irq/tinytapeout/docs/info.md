## How it works

femto_UN V3 es un procesador RISC-V (femtoRV32, RV32I) sin memoria interna. La flash (programa, `0x0000_xxxx`) y la RAM FM25V02 (datos, `0x0001_xxxx`) comparten un solo bus SPI (SCK, MOSI y MISO), con un chip select para cada memoria, manejado por un único controlador (`MappedSPIBus.v`). Tiene UART a 115200 baudios (`0x0040_xxxx`), un LED y una entrada de interrupción externa por flanco de subida (`ui[3]`), atendida con los CSR `mtvec`, `mepc` y la instrucción `mret`. El banco de registros de 32 × 32 bits es una SRAM generada con OpenRAM (`sky130_sram_32x32`, un puerto).

## How to test

Grabar `hello_irq` en la flash, conectar la RAM FM25V02 al mismo bus y un adaptador USB-UART en TXD/RXD. Al arrancar se imprime un saludo (con una frase que se escribe y se lee de la RAM); cada flanco de subida en `ui[3]` imprime "IRQ n" y cambia el LED.

## External hardware

- Flash SPI (W25Q32 o emulador con ESP32-C6)
- RAM SPI FM25V02
- Adaptador USB-UART
- Pulsador o generador para la interrupción
