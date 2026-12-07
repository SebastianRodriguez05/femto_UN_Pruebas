## How it works

femto_UN V5 es un procesador RISC-V (femtoRV32, RV32I) que lee el programa de una flash SPI externa (`0x0000_xxxx`). El banco de registros está en una macro SRAM de OpenRAM (`sky130_sram_32x32`, un puerto: lee rs1 y rs2 en dos ciclos). La pila (`0x0001_xxxx`) y la RAM de variables (`0x0041_xxxx`) son memorias de 16 palabras de 32 bits en celdas estándar, con un reloj propio por palabra. Tiene UART a 115200 baudios (`0x0040_xxxx`), un LED y una entrada de interrupción externa por flanco de subida (`ui[3]`), con los CSR `mtvec`, `mepc` y la instrucción `mret`.

## How to test

Grabar `hello_v5` en la flash y conectar un adaptador USB-UART en TXD/RXD. Al arrancar se imprime un saludo (con una frase guardada en la RAM de variables); cada flanco de subida en `ui[3]` imprime "IRQ n" y cambia el LED. Con `calculator.S` del curso, el chip recibe por RXD un dígito, un operador y otro dígito, y responde con el producto.

## External hardware

- Flash SPI (W25Q32 o emulador con ESP32-C6)
- Adaptador USB-UART
- Pulsador o generador para la interrupción
