## How it works

femto_UN V4 es un procesador RISC-V (femtoRV32, RV32I) que lee el programa de una flash SPI externa (`0x0000_xxxx`) y tiene sus memorias de datos dentro del chip, en tres macros SRAM generadas con OpenRAM: la pila (`0x0001_xxxx`, `sky130_sram_32x32`), la RAM de variables (`0x0041_xxxx`, `sky130_sram_32x32`) y el banco de registros de dos puertos (`sky130_sram_32x32_1rw1r`), que lee rs1 y rs2 en el mismo ciclo. Tiene UART a 115200 baudios (`0x0040_xxxx`), un LED y una entrada de interrupción externa por flanco de subida (`ui[3]`), con los CSR `mtvec`, `mepc` y la instrucción `mret`.

## How to test

Grabar `hello_v4` en la flash y conectar un adaptador USB-UART en TXD/RXD. Al arrancar se imprime un saludo (con una frase guardada en la RAM de variables); cada flanco de subida en `ui[3]` imprime "IRQ n" y cambia el LED.

## External hardware

- Flash SPI (W25Q32 o emulador con ESP32-C6)
- Adaptador USB-UART
- Pulsador o generador para la interrupción
