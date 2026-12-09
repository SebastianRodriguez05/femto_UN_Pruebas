# femto_UN — versiones del procesador

Evolución del procesador RISC-V **femto_UN** (Universidad Nacional de Colombia), partiendo del diseño fabricado en el shuttle TTSKY25b de Tiny Tapeout. Cada versión es una carpeta independiente con su RTL, simulación funcional, pruebas con cocotb, síntesis y simulación post-síntesis, y un README con la arquitectura y los cambios respecto a la versión anterior.

| Versión | Carpeta | Qué agrega | Estado |
|---|---|---|---|
| V1 | [`v1_base/`](v1_base/) | Diseño fabricado con los errores corregidos: RAM con WREN, 32 bits y 2 bytes de dirección; flash sin pérdida de la primera instrucción; núcleo sin latches | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con LibreLane: DRC 0, LVS 0) |
| V2 | [`v2_spi_unico_irq/`](v2_spi_unico_irq/) | Bus SPI único para flash y RAM, e interrupciones (`mtvec`, `mepc`, `mret`) | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con LibreLane); probada en FPGA con la flash y la RAM de la placa tester |
| V3 | [`v3_spi_unico_openram_irq/`](v3_spi_unico_openram_irq/) | Banco de registros en una SRAM de OpenRAM (`sky130_sram_32x32`) y comparación de área | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con la macro: LVS 0, DRC 0 fuera de la macro); 84 818 µm² después del layout (−20,6 % frente a la V2) |
| V4 | [`v4_memorias_dualport/`](v4_memorias_dualport/) | Pila y RAM de variables en OpenRAM, banco de registros de dos puertos | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con tres macros en 4×4 tiles: LVS 0, DRC 0 fuera de las macros); 204 110 µm² después del layout, 80 % en las memorias |
| V5 | [`v5_memorias_4x2/`](v5_memorias_4x2/) | Memorias ajustadas a 4×2 tiles: banco en OpenRAM (un puerto), pila y RAM de 16 palabras en celdas estándar con reloj por palabra; pruebas cocotb por bloques y `calculator.S` del curso | Verificada en simulación, cocotb por bloques y post-síntesis; 110 994 µm² (72 % de 4×2). El layout en 4×2 no rutea (sección 5 de su README) |

## Placa de pruebas

[`placa_tester/`](placa_tester/): placa **femto_UN tester v1.0** (KiCad 10) para probar el chip fabricado en Tiny Tapeout. Tiene la flash y la RAM SPI, la UART y puntos de prueba en los dos buses SPI, y se conecta a la placa de Tiny Tapeout por sus PMOD.

## Herramientas

Icarus Verilog 12, GTKWave, Yosys, cocotb 2 (Python) y, para ensamblar programas, la toolchain `riscv-none-elf-gcc` (xPack).

Para el flujo físico (V1 a V4, y el intento de la V5; carpeta `tinytapeout/` de cada versión), las mismas herramientas que usa Tiny Tapeout:

- **tt-support-tools** (`tt_tool.py`): scripts de Tiny Tapeout que preparan la configuración, lanzan LibreLane y generan resúmenes, la netlist de entrega y la imagen del layout.
- **LibreLane 2.4.2** (en Docker): flujo de RTL a GDS. Usa Yosys (síntesis), OpenROAD (floorplan, colocación, árbol de reloj, ruteo, antenas y análisis de tiempos), Magic y KLayout (DRC y GDS) y Netgen (LVS).
- **PDK sky130A** de SkyWater, descargado con ciel.
- **Docker** y Python 3.12 para el entorno de LibreLane.
- **OpenRAM** (V3 y V4): genera las macros SRAM `sky130_sram_32x32` y `sky130_sram_32x32_1rw1r` (GDS, LEF, `.lib` y modelo Verilog) con su propio PDK sky130 (`macros/generar_macro.sh` de cada versión).

## Referencias

- Diseño fabricado: [cicamargoba/femto_UN](https://github.com/cicamargoba/femto_UN)
- Repositorio del curso: [cicamargoba/VLSI](https://github.com/cicamargoba/VLSI)
