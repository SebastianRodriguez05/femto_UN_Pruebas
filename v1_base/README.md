# V1 — femto_UN fabricado, con los errores corregidos

La V1 es el procesador **femto_UN** que se envió a fabricar en el shuttle TTSKY25b de Tiny Tapeout (commit [`baab83f`](https://github.com/cicamargoba/femto_UN/commit/baab83f5b7fe16083744b88fc54fe699873517e1) de `cicamargoba/femto_UN`), con la misma arquitectura y los errores encontrados en las pruebas del chip ya corregidos. Se verifica en cuatro niveles: simulación funcional (Icarus Verilog), pruebas con cocotb, simulación post-síntesis con celdas sky130 y simulación post-layout de la netlist que entrega el flujo de Tiny Tapeout (LibreLane).

**Resultado:** el programa `hello_ram.S` escribe "Hello World" en la RAM SPI, lo lee byte por byte y lo envía por la UART. Sale correcto en la simulación funcional, en cocotb (2/2 pruebas), en la netlist post-síntesis y en la netlist post-layout, que además pasa DRC y LVS sin errores.

## 1. Arquitectura

![Diagrama de bloques de femto_UN V1](img/diagrama_bloques_v1.png)

El CPU pone una dirección en `mem_address`. El decodificador usa los 16 bits altos para activar un solo periférico (`cs[0]` flash, `cs[6]` RAM, `cs[5]` UART), y el multiplexor devuelve al CPU el dato de ese periférico por `mem_rdata`. Colores: azul, datos hacia el CPU; verde, datos hacia los periféricos; rojo oscuro, dirección; naranja, control. Fuente editable: [`img/diagrama_bloques_v1.svg`](img/diagrama_bloques_v1.svg).

| Dirección | Periférico | Uso |
|---|---|---|
| `0x0000_xxxx` | Flash SPI | Programa (instrucciones) |
| `0x0001_xxxx` | RAM SPI (FM25V02) | Datos |
| `0x0040_xxxx` | UART | `+0x08` dato, `+0x10` control y estado |

Cada memoria tiene su propio bus SPI (CLK, CS_N, MOSI, MISO). El CPU no tiene memoria interna: cada instrucción se lee de la flash.

## 2. Cambios respecto al chip fabricado

Los archivos originales están en [`referencia/`](referencia/) para comparar.

| Archivo | Problema en el chip fabricado | Corrección en la V1 |
|---|---|---|
| `rtl/MappedSPIFlash.v` | El reloj SPI corría siempre y, según el momento, el comando `03` llegaba corrido un bit | Reloj solo durante la transferencia y conteo de bits corregido (corrección posterior del profesor, commit `b28ff83`) |
| `rtl/MappedSPIFlash.v` | Al salir del reset pasaba un ciclo por `START` y **se perdía la primera instrucción** del programa | Sale del reset directamente a `WAIT_STRB` |
| `rtl/MappedSPIRAM.v` | Solo guardaba **31 bits** de cada lectura | Lee los 32 bits, muestreando MISO en el flanco de subida |
| `rtl/MappedSPIRAM.v` | **No enviaba WREN**: la FM25V02 rechazaba las escrituras | Envía `06` (WREN) antes de cada `02` (WRITE) |
| `rtl/MappedSPIRAM.v` | El reloj SPI corría siempre | SCK solo durante la transferencia |
| `rtl/MappedSPIRAM.v` | Enviaba 3 bytes de dirección; la FM25V02 usa 2 | Dirección de 16 bits |
| `rtl/MappedSPIRAM.v` | Solo escribía palabras: `sb` y `sh` dañaban los bytes vecinos | Respeta `mem_wmask`: escribe 1, 2 o 4 bytes |
| `rtl/MappedSPIRAM.v` | Bytes en orden inverso: `lb`/`lbu` leían el byte equivocado | *Little-endian*, igual que RISC-V y la flash |
| `rtl/femtorv32_quark.v` | El bloque combinacional de `mem_rstrb`, `aluWr` y `writeBack` no tenía `default`: la síntesis infería **3 latches** (están en la netlist fabricada como celdas `dlxtn`) | Rama `default` y asignaciones bloqueantes: 0 latches |
| `rtl/femto.v` | Puertos de la RAM nueva (`address`, `wmask`); el modelo de la RAM estaba dentro del procesador; señales usadas antes de declararse | Conecta `mem_wmask`, el modelo pasa al testbench, declaraciones al inicio |
| `rtl/femto.v` (solo simulación) | El `$write` imprimía también las escrituras al registro de control (`0x08` = retroceso) y borraba el texto | Imprime solo el registro de datos `0x00400008` |

En la simulación, el modelo de la memoria también se ajustó:
- **`sim/spiram_estricto.v`:** el modelo del curso volvía a habilitar la escritura en cada pulso de reloj, así que nunca detectaba la falta de WREN. El modelo estricto se comporta como la datasheet: arranca con WEL = 0, WREN lo pone en 1 y cada escritura lo vuelve a 0.
- **`sim/config.v`:** configura el modelo como la FM25V02 (32 KB, 2 bytes de dirección).

## 3. Estructura

```
v1_base/
├── rtl/          Verilog del procesador (6 archivos, los mismos que lista info.yaml)
├── referencia/   Originales del chip fabricado (femto.v, MappedSPIFlash.v, MappedSPIRAM.v)
├── firmware/asm/ Programas en ensamblador (hello_ram.S, test_ram_bytes.S, test_ram_31bits.S…)
├── sim/          Testbench, modelos de flash y RAM, Makefile, vistas de GTKWave, cocotb
│   └── hex/      Programas ensamblados que se cargan en la flash
├── sintesis/     synth.ys, librería sky130_fd_sc_hd (tt, 25 °C, 1,8 V) y synth_stat.txt
├── tinytapeout/  Proyecto Tiny Tapeout de la V1 y flujo local con LibreLane (flujo_tt.sh)
├── post_layout/  Netlist post-layout, resumen y render del layout que deja flujo_tt.sh
└── img/          Capturas
```

## 4. Cómo correrla

Requisitos: Icarus Verilog 12, GTKWave, Yosys y, para cocotb, un entorno de Python con cocotb 2.

```bash
cd v1_base/sim
export PATH=~/iverilog12/bin:$PATH
```

| Comando | Qué hace |
|---|---|
| `make sim` | Simulación funcional con `hello_ram` y vista principal de GTKWave |
| `make test_ram` | 13 pruebas de lectura y escritura en la RAM (`sw`, `sh`, `sb`, `lw`, `lh`, `lb`…) |
| `make test_ram_original` | La misma prueba con la RAM del chip fabricado |
| `make test_31bits` | Escribe `0x9ABCDEF0` y lo lee con las dos RAM |
| `make cocotb` | Pruebas cocotb (activar antes el entorno de cocotb) |
| `make synth` | Síntesis con Yosys a celdas sky130 |
| `make post_sintesis TIEMPO_MS=3` | Simulación de la netlist post-síntesis |
| `make post_layout TIEMPO_MS=3` | Simulación de la netlist post-layout (antes: `cd ../tinytapeout && ./flujo_tt.sh todo`) |
| `make firmware PROG=x` | Ensambla `firmware/asm/x.S` en `sim/hex/x.hex` (requiere `riscv-none-elf-gcc`) |

## 5. Simulación funcional

### Programa `hello_ram.S`

Escribe "Hello World\n" en la RAM con cuatro `sw` y luego lo recorre con `lbu`, enviando cada byte por la UART. Si el texto sale bien, funcionan a la vez la escritura con WREN, la lectura de 32 bits y el orden de los bytes.

La vista `sim/tt_um_femto_v1.gtkw` agrupa reloj y reset, CPU, flash, RAM (lo que pide el CPU y el bus hacia la memoria), UART y registros. Las señales `uart_texto` y `uart_line` las arma el testbench leyendo el pin TXD, como lo haría un terminal: `uart_line` crece letra por letra y `uart_texto` guarda la última línea completa.

![Hello World en la simulación funcional](img/sim_hello_world.png)

**Escritura en la RAM.** Cada `sw` produce dos tramas: `CS_N` baja un instante para el WREN (`06`, estado 1), sube y vuelve a bajar para el WRITE (`02` + dirección de 2 bytes + 4 bytes de dato, estado 3). En la captura se escribe `6C6C6548` ("Hell").

![Escritura en la RAM: WREN y WRITE](img/sim_ram_escritura.png)

**Lectura de la RAM.** Cada `lbu` produce una trama `03` + dirección; la memoria responde por MISO y el byte aparece en `rdata` y luego en `tx_data`.

![Lectura de la RAM y transmisión por la UART](img/sim_ram_lectura.png)

### Pruebas de la RAM

| Prueba | RAM de la V1 | RAM del chip fabricado |
|---|---|---|
| `test_31bits` (escribe `0x9ABCDEF0`) | Lee `9abcdef0` | Lee `7fffffff` |
| `test_ram` (13 pruebas) | `T1 OK` … `T13 OK`, `FIN` | Se cuelga en la primera prueba |
| Contenido final de `0x100`–`0x10B` | `11 AA EF BE 78 56 34 12 F0 DE BC 9A` | Sin cambios (`FF`) |

![Salida de test_ram en la terminal](img/test_ram_terminal.png)

![test_ram con la RAM de la V1](img/ram_nueva_contenido.png)

![test_ram con la RAM del chip fabricado](img/ram_original_contenido.png)

## 6. Pruebas con cocotb

`sim/tb_cocotb.v` conecta el chip con los modelos de la flash y la RAM; `sim/test_femto.py` maneja el reloj y el reset desde Python, lee el pin TXD y revisa la memoria.

![Proceso de las pruebas con cocotb](img/cocotb_v1.png)

Las dos pruebas:

| Prueba | Qué verifica | Resultado |
|---|---|---|
| `hello_world_desde_ram` | Recibe la UART bit a bit (208 ciclos por bit) y compara con `"Hello World\n"` | PASS (1,88 ms simulados) |
| `contenido_de_la_ram` | Los bytes `H e l l o …` quedaron en la FM25V02 en orden | PASS |

![Resultado de cocotb](img/cocotb_resultado.png)

## 7. Síntesis y simulación post-síntesis

`sintesis/synth.ys` sintetiza el RTL con Yosys a celdas de la librería `sky130_fd_sc_hd` (esquina típica): síntesis genérica y aplanado, flip-flops con `dfflibmap`, lógica combinacional con ABC y constantes con `conb_1`.

| Resultado | Valor |
|---|---|
| Celdas | 7 938 |
| Área de celdas | 8,98 × 10⁴ µm² |
| Latches | 0 (el chip fabricado tiene 3) |

El resumen completo está en [`sintesis/synth_stat.txt`](sintesis/synth_stat.txt).

La simulación post-síntesis reemplaza el RTL por esa netlist y usa los modelos de celdas de sky130 (`-DFUNCTIONAL -DUNIT_DELAY=#1`), con el mismo testbench y los mismos modelos de memoria. La UART imprime `[1.879 ms] UART: Hello World`, igual que el RTL.

![Hello World en la simulación post-síntesis](img/post_sintesis_hello_world.png)

## 8. Flujo de Tiny Tapeout y simulación post-layout

La carpeta [`tinytapeout/`](tinytapeout/) convierte la V1 en un proyecto de Tiny Tapeout y corre en el computador el mismo proceso que las GitHub Actions de Tiny Tapeout aplicaron al chip fabricado: pruebas del RTL, generación del GDS con LibreLane, resúmenes, imagen del layout y pruebas sobre la netlist post-layout. Se usan las versiones del shuttle TTSKY25b: tt-support-tools `690a4c8`, LibreLane 2.4.2 (en Docker) y el PDK sky130A, con la misma configuración (`config.json`), el mismo tamaño (4×2 tiles) y los mismos pines (`info.yaml`) del chip fabricado.

### Qué hace LibreLane

LibreLane toma el RTL y entrega el layout físico listo para fabricar. Las etapas principales son:

1. **Síntesis** (Yosys): RTL → celdas `sky130_fd_sc_hd`.
2. **Floorplan y red de alimentación** (OpenROAD): área de 4×2 tiles, filas de celdas y franjas de VPWR/VGND.
3. **Colocación** de las celdas y **árbol de reloj** (CTS).
4. **Ruteo** global y detallado (OpenROAD): conexiones en las capas de metal.
5. **Antenas:** detecta pistas largas conectadas a compuertas, que pueden dañarlas por carga acumulada durante la fabricación, e inserta diodos de protección.
6. **Extracción de parásitos y análisis de tiempos** (STA) en 9 esquinas: proceso (tt, ss, ff), temperatura, voltaje y parásitos mínimos, nominales y máximos.
7. **Verificación física:** DRC (Magic y KLayout) contra las reglas de sky130 y LVS (Netgen), que compara el layout con la netlist.

### Cómo correrlo

```bash
cd v1_base/tinytapeout
./flujo_tt.sh instalar   # una sola vez: venv con Python 3.12, tt-support-tools, LibreLane e imagen de Docker
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

| Paso | Acción de Tiny Tapeout | Qué hace |
|---|---|---|
| `preparar` | checkout | Arma el proyecto en `~/tt_femto_v1` con `rtl/`, los modelos de memoria y `hello_ram.hex` |
| `test` | `test` | Pruebas cocotb sobre el RTL (`tinytapeout/test`, plantilla de Tiny Tapeout) |
| `gds` | `gds` | `tt_tool.py --create-user-config` y `--harden` (LibreLane), resúmenes, `--create-tt-submission` y `--create-png` |
| `gl_test` | `gl_test` | Las mismas pruebas cocotb sobre la netlist post-layout (`make GATES=yes`) |
| `copiar` | — | Deja en `post_layout/` la netlist, `resumen.md`, `metrics.csv` y `gds_render.png` |

Las corridas completas (una carpeta por etapa en `runs/wokwi/`, con sus logs y reportes) y el GDS (`tt_submission/tt_um_femto.gds`) quedan en `~/tt_femto_v1`, fuera del repositorio. Requisitos y detalles en [`tinytapeout/README.md`](tinytapeout/README.md).

### Layout

![Layout de femto_UN V1 (4×2 tiles)](post_layout/gds_render.png)

### Resultados

| Resultado | Valor |
|---|---|
| Área del bloque (4×2 tiles) | 154 113 µm² |
| Área de celdas | 116 238 µm² |
| Celdas (sin relleno ni tap) | 11 342 |
| Flip-flops | 1 559 (sin latches) |
| Cable ruteado | 362 mm |
| DRC del ruteo / Magic | 0 / 0 |
| LVS | 0 errores |
| Pruebas cocotb (RTL y post-layout) | 2/2 y 2/2 |

El ruteo detallado empieza con 7 641 violaciones de reglas y las corrige en 9 iteraciones hasta llegar a 0, que es el comportamiento normal de OpenROAD.

**Antenas:** se insertaron 122 diodos; después de la reparación quedan 19 redes (23 pines) con aviso de antena, un número similar al del chip fabricado. En Tiny Tapeout son avisos, no impiden el envío. Reportes: `runs/wokwi/*-checkantennas*/reports/antenna_summary.rpt`.

**Tiempos:** el flujo restringe el reloj a 25 ns (40 MHz).

| Esquina | Setup (peor holgura) | Hold (peor holgura) | Violaciones de setup |
|---|---|---|---|
| tt, 25 °C, 1,80 V | +3,56 ns | +0,31 ns | 0 |
| ff, −40 °C, 1,95 V | +6,17 ns | +0,10 ns | 0 |
| ss, 100 °C, 1,60 V | −4,30 ns (−4,67 ns con parásitos máximos) | +0,87 ns | 1 160 |

No hay violaciones de hold en ninguna esquina. Las violaciones de setup aparecen solo en la esquina lenta (ss, 100 °C) y a 40 MHz: el camino más lento necesita unos 29,7 ns, así que el diseño cumple en todas las esquinas con relojes de hasta unos 33 MHz, por encima de los 25 MHz de la simulación. También quedan avisos de *max slew* (20 en tt, 128 en el peor caso), principalmente en la esquina ss.

### Simulación post-layout

```bash
cd v1_base/sim
make post_layout TIEMPO_MS=3
```

Simula `post_layout/tt_um_femto.v`, la netlist final de LibreLane con los pines de alimentación de cada celda (`-DUSE_POWER_PINS -DFUNCTIONAL -DUNIT_DELAY=#1`), con el mismo testbench, los mismos modelos de memoria y el mismo programa que la simulación funcional y la post-síntesis. La UART imprime `[1.879 ms] UART: Hello World`, en el mismo instante que el RTL y la post-síntesis.

![Hello World en la simulación post-layout](img/post_layout_hello_world.png)

La RAM (modelo estricto de la FM25V02, fuera del chip) queda con `48 65 6C 6C 6F 20 57 6F 72 6C 64 0A` en las direcciones 0x000 a 0x00B, es decir "Hello World\n" en orden.

![Contenido de la RAM en la simulación post-layout](img/post_layout_ram.png)

Esta simulación comprueba el funcionamiento lógico del layout con un retardo fijo de 1 ns por celda; los retardos reales del layout se revisan en el análisis de tiempos de LibreLane.
