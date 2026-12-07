## How it works

femto_UN V1 es un procesador RISC-V (femtoRV32 quark, RV32I) sin memoria interna. Lee las instrucciones de una flash SPI externa (`0x0000_xxxx`), guarda los datos en una RAM SPI FM25V02 (`0x0001_xxxx`) y se comunica por una UART a 115200 baudios (`0x0040_xxxx`). Es el diseño enviado a TTSKY25b con los errores corregidos: la RAM envía WREN antes de cada escritura, lee los 32 bits, usa 2 bytes de dirección y respeta `wmask`; la flash no pierde la primera instrucción y el CPU no tiene latches.

## How to test

Grabar el programa en la flash SPI, conectar la RAM FM25V02 y un adaptador USB-UART en TXD/RXD. El programa de prueba `hello_ram` escribe "Hello World" en la RAM, lo lee y lo envía por la UART.

## External hardware

- Flash SPI (W25Q32 o emulador con ESP32-C6)
- RAM SPI FM25V02
- Adaptador USB-UART
