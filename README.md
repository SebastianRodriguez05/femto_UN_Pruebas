# femto_UN — versiones del procesador

Evolución del procesador RISC-V **femto_UN** (Universidad Nacional de Colombia), partiendo del diseño fabricado en el shuttle TTSKY25b de Tiny Tapeout. Cada versión es una carpeta independiente con su RTL, simulación funcional, pruebas con cocotb, síntesis y simulación post-síntesis, y un README con la arquitectura y los cambios respecto a la versión anterior.

| Versión | Carpeta | Qué agrega | Estado |
|---|---|---|---|
| V1 | [`v1_base/`](v1_base/) | Diseño fabricado con los errores corregidos: RAM con WREN, 32 bits y 2 bytes de dirección; flash sin pérdida de la primera instrucción; núcleo sin latches | Verificada en simulación |
| V2 | [`v2_spi_unico_irq/`](v2_spi_unico_irq/) | Bus SPI único para flash y RAM, e interrupciones (`mtvec`, `mepc`, `mret`) | Verificada en simulación, cocotb y post-síntesis; probada en FPGA |
| V3 | [`v3_spi_unico_openram_irq/`](v3_spi_unico_openram_irq/) | Banco de registros en una SRAM de OpenRAM (`sky130_sram_32x32`) y comparación de área | Verificada en simulación, cocotb y post-síntesis; 80 364 µm² (−7,7 % frente a la V2) |
| V4 | [`v4_memorias_dualport/`](v4_memorias_dualport/) | Pila y RAM de variables en OpenRAM, banco de registros de dos puertos | Verificada en simulación, cocotb y post-síntesis; pila y RAM: 122 322 µm² sin el banco de 2 puertos |

## Placa de pruebas

[`placa_tester/`](placa_tester/): placa **femto_UN tester v1.0** (KiCad 10) para probar el chip fabricado en Tiny Tapeout. Tiene la flash y la RAM SPI, la UART y puntos de prueba en los dos buses SPI, y se conecta a la placa de Tiny Tapeout por sus PMOD.

## Herramientas

Icarus Verilog 12, GTKWave, Yosys, cocotb 2 (Python) y, para ensamblar programas, la toolchain `riscv-none-elf-gcc` (xPack).

## Referencias

- Diseño fabricado: [cicamargoba/femto_UN](https://github.com/cicamargoba/femto_UN)
- Repositorio del curso: [cicamargoba/VLSI](https://github.com/cicamargoba/VLSI)
