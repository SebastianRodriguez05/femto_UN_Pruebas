# V5 — Memorias ajustadas a 4×2 tiles

La V5 parte de la [V4](../v4_memorias_dualport/) con una meta distinta: que el diseño quepa en el bloque de **4×2 tiles** de Tiny Tapeout (682,64 × 225,76 µm = 154 113 µm²), como un chip pensado para fabricarse y no solo para probar el flujo. La V4 necesitó 4×4 tiles para sus tres macros OpenRAM.

| Memoria | V4 | V5 |
|---|---|---|
| Banco de registros | OpenRAM de dos puertos (`sky130_sram_32x32_1rw1r`) | OpenRAM de un puerto (`sky130_sram_32x32`, la de la V3) |
| Pila (`0x0001_0000`) | OpenRAM, 32 palabras | Celdas estándar, 16 palabras (64 B) |
| RAM de variables (`0x0041_0000`) | OpenRAM, 32 palabras | Celdas estándar, 16 palabras (64 B) |

## 1. Por qué estas memorias: tamaño de las macros

Antes de escribir el RTL se generaron con OpenRAM las macros candidatas ([`macros/`](macros/)):

| Macro | Tamaño (LEF) | Área |
|---|---|---|
| `sky130_sram_32x32` (1 puerto, 32 palabras; V3) | 287,32 × 152,54 µm | 43 829 µm² |
| `sky130_sram_16x32` (1 puerto, 16 palabras) | 286,24 × 145,47 µm | 41 640 µm² |
| `sky130_sram_32x32_1rw1r` (2 puertos; V4) | 373,15 × 201,5 µm | 75 190 µm² |
| `sky130_sram_32x32_1rw1r_w2` (2 puertos, 2 palabras por fila) | 471,85 × 180,475 µm | 85 157 µm² |

- **Las macros pequeñas casi no se reducen.** La de 16 palabras ocupa solo un 5 % menos que la de 32: en memorias tan pequeñas casi todo es circuitería periférica (decodificadores, amplificadores de lectura, control y anillo de alimentación), no celdas de bits.
- **El banco de dos puertos no cabe.** El de la V4 mide 201,5 µm de alto y el bloque 225,76 µm: no quedan canales para sus pines. Con dos palabras por fila baja a 180,5 µm, pero crece a 85 157 µm².
- **Las tres macros juntas** (pila y RAM de 16 palabras + banco de dos puertos) suman 168 437 µm², más que todo el bloque de 4×2.

Por eso la V5 deja en OpenRAM solo el banco de registros, con la macro de un puerto de la V3, y lleva la pila y la RAM de variables a celdas estándar con 16 palabras cada una. El núcleo vuelve a leer rs1 y rs2 en dos ciclos seguidos, como en la V3.

## 2. Arquitectura

| Archivo | Qué es |
|---|---|
| `rtl/femto.v` | Sistema: núcleo, flash SPI, UART, pila, RAM de variables y decodificador |
| `rtl/decodificador.v` (nuevo) | Decodificador de direcciones en un módulo aparte, para probarlo solo |
| `rtl/ram16x32.v` (nuevo) | Memoria de 16 × 32 bits en flip-flops, con un reloj propio por palabra; la usan la pila y la RAM de variables |
| `rtl/icg.v` (nuevo) | Puerta de reloj (*clock gating*): un latch y una AND, como la celda `sky130_fd_sc_hd__dlclkp` |
| `rtl/femtorv32_quark_un_irq.v`, `rtl/regfile_openram.v` | Núcleo y banco de un puerto de la V3 |
| `rtl/sky130_sram_32x32.v`, `_bb.v` | Modelo de simulación y caja negra de la macro del banco |
| `rtl/MappedSPIBus.v`, `perip_uart.v`, `uart.v` | Flash SPI y UART de la V4 |
| `firmware/hello_v5.S` | El programa de la V4 con la pila de 64 B (`sp` = `0x0001_0040`) |

### 2.1 Memoria de 16 palabras con reloj por palabra

La primera versión de `ram16x32.v` era un arreglo de flip-flops (`reg [31:0] mem [0:15]`). Yosys lo arma con un flip-flop y un multiplexor por bit: cuando no se escribe, el multiplexor devuelve al flip-flop su propio valor. La síntesis mostró de dónde salía el área:

| Celda | Cantidad | Área | Qué es |
|---|---|---|---|
| `dfxtp_2` (flip-flop) | 1 566 | 33 300 µm² | 1 024 bits de las dos memorias + el resto del diseño |
| `mux2_1` | 1 213 | 13 700 µm² | Unos 1 024 son el "habilitador de escritura" de cada bit |
| `a22o_2` | 628 | 6 300 µm² | Multiplexor de lectura (16 a 1 por bit) |

La versión final le da a cada palabra su propio reloj con una puerta de reloj (`icg.v`), como hacen las memorias de celdas estándar industriales (DFFRAM). El reloj de una palabra solo pulsa cuando se escribe en ella, así que sus flip-flops no necesitan el multiplexor. `icg.v` guarda la habilitación en un latch mientras el reloj está en 0, para que un cambio con el reloj en 1 no recorte el pulso; es la estructura de la celda `sky130_fd_sc_hd__dlclkp`, escrita con un latch y una AND porque esa celda no está en el `.lib` de síntesis. El registro de salida de la lectura tiene también su puerta de reloj. En la síntesis local, `sintesis/latch_map.v` lleva el latch a la celda `sky130_fd_sc_hd__dlxtn_1`, como el `latch_map.v` de LibreLane.

`ram16x32.v` se comporta como las macros de OpenRAM: escribe en el flanco de subida y, en una lectura, deja el dato en `dout` desde ese flanco, así que el núcleo lo toma en el siguiente sin cambios. La pila del programa usa como máximo 20 de sus 64 bytes (la calculadora del curso, 40).

## 3. Simulación funcional y post-síntesis

```bash
cd v5_memorias_4x2/sim
export PATH=~/iverilog12/bin:$PATH
make sim                      # simulación funcional (saludo + 4 interrupciones) y GTKWave
make synth                    # síntesis con Yosys y área (celdas + macro del banco)
make post_sintesis GL_ARGS=   # netlist de Yosys con las celdas de sky130, saludo + 4 IRQ
```

Las dos simulaciones dan la misma salida por la UART:

| Línea | Funcional | Post-síntesis |
|---|---|---|
| `femto_UN FPGA` | 2,563 ms | 2,564 ms |
| `Hello World ` | 4,977 ms | 4,977 ms |
| `Esperando IRQ...` | 7,806 ms | 7,806 ms |
| `IRQ 1` a `IRQ 4` | 9,609 a 14,756 ms | 9,609 a 14,756 ms |

Al final el LED queda en 0, después de cuatro cambios. La diferencia de 1 µs en la primera línea viene del retardo unitario de las celdas en la netlist.

![Simulación funcional completa: UART, interrupciones y bus SPI](img/sim_funcional.png)

La entrada de interrupción sube cuatro veces; en cada una `mepc` guarda la dirección de retorno, el PC salta a la rutina (`mtvec` = `0x88`) y la UART escribe "IRQ n". Las dos últimas llegan seguidas: la segunda queda pendiente (`interrupt_request_sticky`) y se atiende al salir de la primera.

![RAM de variables de 16 palabras](img/sim_ram_variables.png)

La RAM de variables guarda la frase "Hello World " en las palabras 4 a 6 (`6C6C6548`, `6F57206F`, `20646C72`), el contador de interrupciones en la palabra 0 (de 1 a 4) y el estado del LED en la palabra 1.

![Pila de 16 palabras y banco de registros de un puerto](img/sim_pila_banco.png)

La pila arranca en `0x0001_0040`: `sp` baja a `0x0001_003C` y `puts` guarda allí `ra` (`0x38`, `0x6C`, `0x7C`). En cada interrupción, la rutina guarda sus registros en `0x30` a `0x38`. El banco de registros es la macro de un puerto: `dout0` se ve en rojo porque el modelo de OpenRAM pone la salida en X 1 ns después de cada flanco, y el núcleo toma el dato justo en el flanco.

![Inicio: el núcleo lee el programa de la flash](img/sim_inicio.png)

Al soltar el reset, el núcleo pide la instrucción de la dirección 0 y la siguiente (`0x4`) por el bus SPI; `flash_cs_n` baja en cada lectura y la RAM SPI nunca se selecciona.

![Simulación post-síntesis completa](img/post_sintesis.png)

![Inicio de la simulación post-síntesis](img/post_sintesis_inicio.png)

### 3.1 Área

| | V3 | V4 | V5 (flip-flops) | V5 (reloj por palabra) |
|---|---|---|---|---|
| Celdas estándar | 36 535 µm² | 34 664 µm² | 78 848 µm² | **67 166 µm²** |
| Macros OpenRAM | 43 829 µm² | 162 848 µm² | 43 829 µm² | **43 829 µm²** |
| **Total** | **80 364 µm²** | **197 512 µm²** | **122 677 µm²** | **110 994 µm²** |
| Ocupación del bloque 4×2 (154 113 µm²) | 52 % | — (4×4) | 80 % | **72 %** |

El reloj por palabra quita 11 682 µm² (−15 % de las celdas estándar). Las dos memorias de 16 palabras siguen costando unos 32 000 µm²: casi tanto como toda la lógica de la V4.

## 4. Pruebas por bloques con cocotb

Las versiones anteriores probaban el sistema completo con el programa del saludo. La V5 prueba cada bloque por separado, como se verifica un chip antes de fabricarlo: si algo falla, la prueba dice qué bloque es. Cada archivo de [`pruebas/`](pruebas/) es corto y se lee de arriba abajo.

| Comando | Archivo | Qué prueba |
|---|---|---|
| `make ram` | `test_ram16x32.py` | Escribe un valor distinto en las 16 palabras de `ram16x32` y las lee |
| `make banco` | `test_banco.py` | Escribe x1 a x31 en el banco (macro OpenRAM) y los lee; x0 se lee como 0 aunque se escriba |
| `make decodificador` | `test_decodificador.py` | Cada zona del mapa de memoria activa su chip select |
| `make uart` | `test_uart.py` + `tb_uart.v` | Envía `'A'` por TX (bit de inicio, 8 datos, parada), con la bandera de ocupado; enciende y apaga el LED |
| `make cpu` | `test_cpu.py` + `tb_cpu.v` | Núcleo completo con `prueba_cpu.S`: `add`, `sub`, `and`, `or`, `xor`, `slli`, `slt`, `lw`, `blt`, `call` con la pila y dos interrupciones; revisa los resultados en la RAM de variables |
| `make calculadora` | `test_calculadora.py` + `tb_cpu.v` | `calculator.S` del repositorio del curso, sin cambios (ver 4.1) |

```bash
source ~/venvs/cocotb/bin/activate
export PATH=~/iverilog12/bin:$PATH
cd v5_memorias_4x2/pruebas
make todas
```

Resultado: las 8 pruebas pasan (1 de la RAM, 2 del banco, 1 del decodificador, 2 de la UART, 1 del núcleo y 1 de la calculadora). `tb_uart.v` y `tb_cpu.v` solo conectan el bloque con los parámetros del chip (la UART a 27 MHz, el chip completo con el modelo de la flash); el resto de las pruebas maneja los puertos del módulo directamente.

### 4.1 La calculadora del curso

`pruebas/calculadora/` tiene los `.S` del repositorio del curso ([cicamargoba/VLSI](https://github.com/cicamargoba/VLSI), `tinytapeout/firmware/asm`) copiados sin cambios: `calculator.S`, `getchar.S`, `putchar.S`, `mult.S` y `bin_to_bcd.S`. Se agregan dos archivos:

- `inicio.S`: un `nop` en la dirección 0, porque el núcleo no ejecuta la primera instrucción después del reset; la ejecución sigue en `calculator.S`.
- `calculadora.ld`: pone el programa y los textos en la flash.

El programa envía "Hello World", recibe por la UART un dígito, un operador y otro dígito, devuelve cada uno (eco), los multiplica por software (`mult`) y escribe el producto en decimal con 4 cifras (`bin_to_bcd`). Usa la flash para el código y los textos, la pila para las llamadas anidadas (arranca en `0x0001_0030` y baja hasta 40 bytes) y la UART en los dos sentidos. El hardware de la V5 no cambia: el mapa de memoria es el mismo del curso.

```bash
export PATH=~/herramientas/xpack-riscv-none-elf-gcc-13.2.0-2/bin:$PATH
make -C calculadora          # calculadora.hex con riscv-none-elf-gcc
make calculadora
```

| Tiempo | UART | Qué muestra |
|---|---|---|
| 3,87 ms | `Hello World` | Texto leído de la flash |
| 19,6 ms | `7*5` → `0035` | Eco de cada letra recibida, multiplicación y conversión a decimal |
| 23,9 ms | `Hello World` | El programa vuelve al inicio |
| 39,6 ms | `9*9` → `0081` | Segunda operación |

## 5. Intento de layout en 4×2 tiles

La carpeta [`tinytapeout/`](tinytapeout/) tiene el flujo de Tiny Tapeout listo para la V5, con lo aprendido en la V3 y la V4: la misma macro, posición, red de alimentación y avisos de Magic que la V3 (que llegó a DRC 0 y LVS 0 en este bloque), el `pdn_cfg.tcl` de la V4, que recorta las franjas junto a los pines de la macro, una prueba de TT que solo mira los pines del chip y un paso nuevo, `./flujo_tt.sh colocar`, que corre LibreLane hasta la colocación en unos minutos para ver si la lógica cabe antes del ruteo.

Resultados:

1. **Linter:** Verilator marcaba como error (`LATCH`) el latch de cada puerta de reloj (34). Es intencional, así que `icg.v` lo indica con `/* verilator lint_off LATCH */`.
2. **Red de alimentación:** a la primera. La macro queda alineada con las franjas, VPWR y VGND caen sobre sus columnas vccd1 y vssd1, y ninguna forma de alimentación toca sus pines.
3. **Colocación:** con la densidad de la plantilla de TT (70 %) falla con GPL-0302; OpenROAD sugiere 0,73. Con `PL_TARGET_DENSITY_PCT` = 76 coloca.
4. **Ruteo:** no converge. Después de 40 minutos, en la iteración 9 del ruteo detallado quedaban 3 559 violaciones (4 168 → 3 728 → 3 559). La V3, con la misma macro y la mitad de celdas estándar, terminó en pocas iteraciones.

**Conclusión:** en 4×2 tiles el diseño completo cabe en la síntesis (72 % del bloque) pero no se puede rutear. Alrededor de la macro, la lógica queda al 73–76 % de densidad, demasiado para los canales que dejan la macro y sus pines. La V5 se cierra en la post-síntesis. Para llevarla al layout hay dos caminos: un bloque de 6×2 tiles, con el mismo diseño a cerca del 50 % de densidad, o memorias más pequeñas en 4×2 (pila de 12 palabras, que alcanzan para los 40 bytes de la calculadora, y RAM de 8 variables).

## 6. Limitaciones

- **Sin layout:** ver la sección 5.
- **Banco de un puerto:** el banco de dos puertos de la V4 no cabe en 4×2, así que el núcleo vuelve a leer rs1 y rs2 en dos ciclos, como en la V3.
- **Puerta de reloj:** `icg.v` se arma con un latch y una AND de la biblioteca, no con la celda `dlclkp`. Funciona igual, pero el análisis de tiempos de LibreLane la ve como lógica en el camino del reloj y no como una celda de *clock gating*.
- **Pila de 64 bytes:** alcanza para `hello_v5.S` (20 bytes) y para la calculadora (40 bytes). No hay detección de desborde: una pila más profunda se escribe encima de las palabras más bajas sin aviso.
- **Solo escrituras de palabra** en la pila y en la RAM de variables (`sw`), como en la V4.
- No hay prueba en FPGA: el banco es una macro de sky130.
