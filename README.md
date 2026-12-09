# femto_UN — versiones del procesador

Evolución del procesador RISC-V **femto_UN** (Universidad Nacional de Colombia), partiendo del diseño fabricado en el shuttle TTSKY25b de Tiny Tapeout. Cada versión es una carpeta independiente con su RTL, simulación funcional, pruebas con cocotb, síntesis y simulación post-síntesis, y un README con la arquitectura y los cambios respecto a la versión anterior.

**Autores:** Daniel Mauricio Mejia Hoyos y Jhon Sebastian Rodriguez — Universidad Nacional de Colombia, Sede Manizales.

| Versión | Carpeta | Qué agrega | Estado |
|---|---|---|---|
| V1 | [`v1_base/`](v1_base/) | Diseño fabricado con los errores corregidos: RAM con WREN, 32 bits y 2 bytes de dirección; flash sin pérdida de la primera instrucción; núcleo sin latches | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con LibreLane: DRC 0, LVS 0) |
| V2 | [`v2_spi_unico_irq/`](v2_spi_unico_irq/) | Bus SPI único para flash y RAM, e interrupciones (`mtvec`, `mepc`, `mret`) | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con LibreLane); probada en FPGA con la flash y la RAM de la placa tester |
| V3 | [`v3_spi_unico_openram_irq/`](v3_spi_unico_openram_irq/) | Banco de registros en una SRAM de OpenRAM (`sky130_sram_32x32`) y comparación de área | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con la macro: LVS 0, DRC 0 fuera de la macro); 84 818 µm² después del layout (−20,6 % frente a la V2) |
| V4 | [`v4_memorias_dualport/`](v4_memorias_dualport/) | Pila y RAM de variables en OpenRAM, banco de registros de dos puertos | Verificada en simulación, cocotb, post-síntesis y post-layout (flujo de Tiny Tapeout con tres macros en 4×4 tiles: LVS 0, DRC 0 fuera de las macros); 204 110 µm² después del layout, 80 % en las memorias |
| V5 | [`v5_memorias_4x2/`](v5_memorias_4x2/) | Memorias ajustadas a 4×2 tiles: banco en OpenRAM (un puerto), pila y RAM de 16 palabras en celdas estándar con reloj por palabra; pruebas cocotb por bloques y `calculator.S` del curso | Verificada en simulación, cocotb por bloques y post-síntesis; 110 994 µm² (72 % de 4×2). El layout en 4×2 no rutea (sección 5 de su README) |

## Pruebas del chip fabricado

Antes de las versiones nuevas, el chip femto_UN fabricado en TTSKY25b se probó en hardware sobre la placa de demostración de Tiny Tapeout, con la flash y la RAM SPI externas (FM25V02), la UART leída con un adaptador USB-UART y un analizador lógico en los buses. El chip funciona, pero las pruebas confirmaron los problemas de los controladores SPI que ya se describen en la sección 10 del repositorio del curso, [cicamargoba/VLSI](https://github.com/cicamargoba/VLSI#10-análisis-de-bugs-spi-en-tt_um_femto). Esos problemas son los que corrige la [V1](v1_base/).

### Problemas del chip fabricado

| Problema | Efecto en las pruebas |
|---|---|
| La flash se lee con un bit de más (65 flancos) | El programa se graba corrido un bit (`firmware_shifted.bin`) |
| El controlador de la RAM nunca envía WREN | La FM25V02 rechaza todas las escrituras |
| La lectura de la RAM captura 31 bits | El bit 31 de cada palabra leída no es válido; los programas lo descartan |
| Las cargas de datos desde la flash no funcionan | Los programas usan valores inmediatos |

Las pruebas se hicieron con el reloj del chip en 100 kHz. La UART del chip divide el reloj entre 208, así que trabaja a 481 baudios.

### Arranque y Hello World

El chip arrancó desde la flash y envió `Hello World from femto UN` por la UART. La placa de demostración se configura desde su consola (`mpremote`, `femto_setup.py` con `FREQ=100000`) y la UART se lee con `minicom` a 481 baudios.

![Hello World en minicom y configuración de la placa de demostración](img/chip_fabricado/hello_minicom.png)

En el analizador se ve el bus de la flash leyendo instrucciones todo el tiempo y la línea TX con el mensaje decodificado:

![Bus de la flash y UART durante el Hello World](img/chip_fabricado/hello_pulseview.png)

![Decodificación de la UART: Hello World from femto UN](img/chip_fabricado/hello_pulseview_uart.png)

**Arranque.** Las dos primeras lecturas después del reset llegan como `06 00 00 00` y `06 00 00 08`: el primer bit del comando se pierde y la memoria no contesta, así que MISO queda en `FF`. El procesador interpreta `FFFFFFFF` como un salto hacia atrás, vuelve a pedir la dirección 0, esta vez con `03 00 00 00`, y recibe `1B 81 A0 00`, el inicio del programa. Por eso la memoria debe responder solo a `03` y dejar MISO en alto cuando no contesta.

![Arranque: dos lecturas perdidas (06) y lectura correcta desde la dirección 0](img/chip_fabricado/flash_arranque.png)

**Fase mala.** Cuando CS baja junto con un pulso del reloj, ese pulso no cuenta para la memoria y el comando se corre un bit: en MOSI se decodifica `06` en lugar de `03`.

![CS conmutando junto con un pulso del reloj SPI](img/chip_fabricado/flash_fase2_zoom.png)

### Escritura en la RAM forzando el WREN

Como el controlador no envía WREN, ninguna escritura llegaba a la FM25V02. La solución sale del mismo defecto del reloj: justo antes de cada escritura, el programa hace una lectura de la RAM que cae a propósito en fase mala. La memoria recibe `06`, que es exactamente el WREN que necesita, y la escritura siguiente, en fase buena, llega como un WRITE válido.

```asm
    PAD 6
    lw t0, 0(s8)   # lectura en fase mala: la F-RAM recibe 06 = WREN
    PAD 7
    sw s6, 0(s8)   # escritura
```

Una instrucción normal tarda 198 ciclos (múltiplo de 11, el divisor del reloj de la RAM), así que no cambia la fase; `slli zero, zero, 2` tarda 201 ciclos y la adelanta 3 posiciones. La macro `PAD n` inserta n de esas instrucciones para que cada acceso caiga en la fase deseada. Los valores se calcularon con un modelo ciclo a ciclo del chip, y hay que recalcularlos si cambian los accesos a la RAM.

**`ram_test.S`: lectura, escritura y persistencia.** El programa imprime cuatro líneas:

| Línea | Dirección | Qué hace |
|---|---|---|
| L1 | `0x0000` | Lee la posición e imprime su valor |
| L2 | `0x1000` | Igual, en otra posición |
| E1 | `0x2000` | Lee un contador, le suma 1, lo escribe **con** el WREN forzado y lo relee |
| E2 | `0x3000` | Lo mismo, **sin** el WREN forzado (prueba de control) |

En cada reinicio, E1 sube en uno (`00000001 00000002`, `00000002 00000003`…), mientras que E2 nunca cambia (`4ECDCCCB`): sin WREN la memoria rechaza la escritura. Después de desconectar y volver a conectar la alimentación, el contador sigue desde el último valor (`00000005 00000006`), porque la FM25V02 es no volátil. La primera ejecución dio ceros por un mal contacto en el cable de 3,3 V de la RAM.

![Ejecuciones de ram_test.S: el contador E1 sube en cada reinicio](img/chip_fabricado/ram_contador.png)

![El contador se conserva después de perder la alimentación](img/chip_fabricado/ram_desconexion.png)

En el bus de la RAM (reloj de 9,09 kHz) se ven las transacciones de cada línea:

| # | MOSI | MISO | Interpretación |
|---|---|---|---|
| 1 | `03 00 00 00 …` | `FF FE FD FC FB` | L1: lectura de `0x0000` |
| 2 | `03 00 10 00 …` | `EF EE ED EC EB` | L2: lectura de `0x1000` |
| 3 | `03 00 20 00 …` | `… 00 01` | E1: lectura del contador |
| 4 | `06 00 40 00 …` | — | Lectura en fase mala = **WREN** |
| 5 | `02 00 20 00 00 00 00 02` | — | E1: escritura del valor 2 |
| 6 | `03 00 20 00 …` | `… 00 02` | E1: relectura, devuelve 2 |
| 7 | `03 00 30 00 …` | `CF CE CD CC CB` | E2: lectura del contador |
| 8 | `02 00 30 00 4E CD CC CC` | — | E2: escritura **sin** WREN |
| 9 | `03 00 30 00 …` | `CF CE CD CC CB` | E2: relectura, el valor no cambió |

![L1: lectura de la posición 0x0000](img/chip_fabricado/ram1_l1.png)

![E1: lectura del contador, que vale 01](img/chip_fabricado/ram1_e1_lectura.png)

![E1: lectura en fase mala (06 = WREN), escritura del valor 2 (02) y relectura (03)](img/chip_fabricado/ram1_e1_secuencia.png)

![E2: escritura sin WREN y relectura: el valor no cambia](img/chip_fabricado/ram1_e2_escritura.png)

**`mayus2.S`: texto a mayúsculas guardado en la RAM.** El programa muestra `>`, recibe caracteres por la UART, guarda cada uno en la RAM (con su WREN forzado) y, al recibir Enter, los lee de la RAM y los devuelve en mayúsculas. Para no depender de que la fase del reloj nunca se desalinee, relee cada escritura y la repite corriendo la fase si no coincide, guarda cada carácter repetido en cuatro bytes y calibra la fase con una letra de prueba antes de cada `>`. La mayoría de las palabras se devolvieron bien, incluidas frases con espacios; unas pocas (`broom`, `fest`, `bruno`) salieron incompletas o vacías.

![Sesión de mayus2.S: consola de la placa de demostración y minicom](img/chip_fabricado/ram_mayus_terminal.png)

![Bus de la RAM durante la conversión a mayúsculas: cada grupo guarda o lee un carácter](img/chip_fabricado/ram_mayus_pulseview.png)

Con la palabra `hola`, cada carácter produce una lectura en fase mala (WREN), una escritura con el carácter repetido cuatro veces (`68 68 68 68`, `6F 6F 6F 6F`…) y una relectura que devuelve lo mismo. Al pulsar Enter se leen las cuatro posiciones y se escribe la letra de calibración `Z` (`5A`) en `0x00FA`.

## Placa de pruebas

[`placa_tester/`](placa_tester/): placa **femto_UN tester v1.0** (KiCad 10) para probar el chip fabricado en Tiny Tapeout. Tiene la flash y la RAM SPI, la UART y puntos de prueba en los dos buses SPI, y se conecta a la placa de Tiny Tapeout por sus PMOD. Con la placa de demostración ETR, que lleva el chip femto_UN en el QFN breakout, la placa tester encaja en los tres conectores de abajo: IN (`ui_in`), BIDIR (`uio`, sin usar) y OUT (`uo_out`).

![Placa tester conectada a la placa de demostración de Tiny Tapeout con el chip femto_UN](placa_tester/img/placa_tester_demoboard.jpeg)

Las memorias de la placa también sirvieron para probar la [V2](v2_spi_unico_irq/README.md#9-prueba-en-fpga-tang-primer-20k-dock) en una FPGA, uniendo sus dos buses en una protoboard.

## Layouts (GDS)

Las versiones que cambian la arquitectura del chip pasaron por el flujo de Tiny Tapeout en el computador (LibreLane, PDK sky130A) hasta el GDS. La V1 no se incluye aquí porque su layout es prácticamente el del chip ya fabricado ([cicamargoba/femto_UN](https://github.com/cicamargoba/femto_UN)). Cada imagen es el render del GDS que genera Tiny Tapeout; los detalles están en la sección de flujo físico del README de cada versión.

| | V2 | V3 | V4 |
|---|---|---|---|
| Bloque | 4×2 tiles (154 113 µm²) | 4×2 tiles (154 113 µm²) | 4×4 tiles (349 075 µm²) |
| Área de celdas | 106 774 µm² | 84 818 µm² | 204 110 µm² |
| de ellas, macros OpenRAM | — | 43 828 µm² (banco de registros) | 162 845 µm² (pila, RAM de variables y banco de 2 puertos) |
| Celdas (sin relleno ni tap) | 9 933 | 4 335 | 4 436 |
| Flip-flops | 1 537 | 516 | 478 |
| Cable ruteado | 406 mm | 177 mm | 289 mm |
| DRC de ruteo | 0 | 0 | 0 |
| DRC de Magic | 0 | 0 fuera de la macro | 0 fuera de las macros |
| LVS | 0 errores | 0 errores | 0 errores |
| Reloj máximo en la peor esquina | ≈ 36,4 MHz | ≈ 36,4 MHz | ≈ 36,8 MHz |

En la V3 y la V4, Magic reporta errores solo dentro de las macros de OpenRAM; fuera de ellas no hay ninguno (`revisar_drc.py` de cada versión los separa).

### V2 — Bus SPI único e interrupciones

El banco de registros es de flip-flops: la lógica llena el bloque de forma pareja (69 % de ocupación).

![Layout de la V2 (4×2 tiles)](v2_spi_unico_irq/post_layout/gds_render.png)

### V3 — Banco de registros en OpenRAM

La macro `sky130_sram_32x32` reemplaza los 1 024 flip-flops del banco. Ocupa el 28,4 % del bloque; la lógica queda a su izquierda y en los canales de arriba y de abajo. El área de celdas baja un 20,6 % frente a la V2.

![Layout de la V3 (4×2 tiles)](v3_spi_unico_openram_irq/post_layout/gds_render.png)

![Espacio que ocupa la memoria OpenRAM en el bloque de la V3](v3_spi_unico_openram_irq/post_layout/mapa_memoria.svg)

### V4 — Pila, RAM y banco de registros en OpenRAM

Las tres macros no caben en 4×2 tiles, así que la V4 usa 4×4. Ocupan el 46,6 % del bloque: la pila y la RAM de variables abajo, el banco de dos puertos arriba y la lógica en la franja central.

![Layout de la V4 (4×4 tiles)](v4_memorias_dualport/post_layout/gds_render.png)

![Espacio que ocupan las memorias OpenRAM en el bloque de la V4](v4_memorias_dualport/post_layout/mapa_memoria.svg)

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
