# V2 — Bus SPI único e interrupciones

La V2 parte de la [V1](../v1_base/) y cambia dos cosas de la arquitectura:

- **Un solo bus SPI** para la flash y la RAM. SCK, MOSI y MISO son compartidos y cada memoria tiene su propio chip select. Un controlador (`MappedSPIBus.v`) reemplaza a `MappedSPIFlash.v` y `MappedSPIRAM.v`, y quedan libres tres pines del chip.
- **Interrupciones.** El núcleo `femtorv32_quark_un_irq.v` agrega una entrada de IRQ, los CSR `mstatus`, `mtvec`, `mepc` y `mcause`, y la instrucción `mret`.

Se verifica en simulación funcional (Icarus Verilog), pruebas con cocotb (2/2), simulación post-síntesis con celdas sky130 y simulación post-layout de la netlist del flujo de Tiny Tapeout (LibreLane), que dan la misma salida; además se probó en FPGA (Tang Primer 20K, con la flash ZD25WQ16B y la RAM FM25V02 de la [placa tester](../placa_tester/)).

**Programa de prueba:** `hello_irq.S` envía un saludo leído de la flash, escribe "Hello World " en la RAM, lo lee y lo envía. Después habilita las interrupciones: cada flanco de subida en IRQ imprime `IRQ n` y cambia el LED. Es el mismo programa en simulación y en la FPGA.

## 1. Arquitectura

![Diagrama de bloques de femto_UN V2](img/diagrama_bloques_v2.png)

El decodificador de direcciones y el multiplexor son los de la V1. La diferencia es que `cs[0]` (flash) y `cs[6]` (RAM) van al mismo controlador, que elige con cuál CS hablar, y que ese controlador devuelve un solo dato (`spi_rdata`) y una sola señal de ocupado (`busy`). Colores: azul, datos hacia el CPU; verde, datos hacia los periféricos; rojo oscuro, dirección; naranja, control; gris, bus SPI externo; magenta, interrupciones. Fuente editable: [`img/diagrama_bloques_v2.svg`](img/diagrama_bloques_v2.svg).

| Dirección | Periférico | Uso |
|---|---|---|
| `0x0000_xxxx` | Flash SPI (CS en `uo2`) | Programa y constantes |
| `0x0001_xxxx` | RAM SPI FM25V02 (CS en `uo3`) | Datos |
| `0x0040_xxxx` | UART | `+0x08` dato, `+0x10` control y estado |

### Tramas del bus (`MappedSPIBus.v`, modo 0)

| Operación | Trama |
|---|---|
| Leer de la flash | CS flash = 0 · `03` + 3 bytes de dirección + 4 bytes de dato · CS = 1 |
| Leer de la RAM | CS RAM = 0 · `03` + 2 bytes de dirección + 4 bytes de dato · CS = 1 |
| Escribir en la RAM | CS RAM = 0 · `06` (WREN) · CS = 1 · CS RAM = 0 · `02` + 2 bytes de dirección + 4 bytes · CS = 1 |

El dato viaja en *little-endian*. Estados: `IDLE` (0), `WREN` (1), `GAP` (2, CS en alto entre WREN y WRITE), `XFER` (3, comando + dirección + dato) y `DONE` (4, CS en alto antes de aceptar otro pedido). Parámetros: `SPI_DIV` (SCK = clk / (2·`SPI_DIV`)) y `SPI_CS_WAIT` (espera antes del primer flanco de SCK y después de cada trama, para memorias lentas).

### Interrupciones

- La entrada IRQ (`ui3`) pasa por dos flip-flops de sincronización. El núcleo atiende el **flanco de subida**, no el nivel: un botón presionado produce una sola interrupción.
- La petición queda guardada hasta que se atiende. Se atiende al terminar una instrucción si `mstatus.MIE = 1` y no hay otra en curso (`mcause = 0`).
- Al atenderla: `mepc` ← PC siguiente, PC ← `mtvec`, `mcause` ← 1. La instrucción `mret` vuelve a `mepc` y pone `mcause` en 0. Una IRQ que llega durante la rutina se atiende al salir.

## 2. Cambios respecto a la V1

| Archivo | V1 | V2 |
|---|---|---|
| `rtl/MappedSPIBus.v` (nuevo) | Dos controladores, cada uno con su bus | Un controlador para las dos memorias: registro de salida, registro de entrada, contador de bits y FSM de 5 estados. Todos sus registros tienen reset |
| `rtl/femtorv32_quark_un_irq.v` | `femtorv32_quark.v`, sin interrupciones | CSR `mstatus`, `mtvec`, `mepc`, `mcause`, `cycle` y `cycleh`; `CSRRW/S/C(I)` y `mret`; IRQ sincronizada y por flanco |
| `rtl/perip_uart.v` | `tx_wr` y `rx_ack` eran niveles | Son pulsos de un ciclo. Con el bus lento de la FPGA, el nivel repetía cada byte |
| `rtl/uart.v` | `tx_bitcount`, `txd_reg` y `rx_data` sin reset | Con reset: sin él, la netlist post-síntesis dejaba TXD en X |
| `rtl/femto.v` | Instancia `MappedSPIFlash` y `MappedSPIRAM` | Instancia `MappedSPIBus`; parámetros `SPI_DIV` y `SPI_CS_WAIT`; IRQ en `ui3` |

| Pin | V1 | V2 |
|---|---|---|
| `uo0` | MOSI flash | MOSI (compartido) |
| `uo1` | MOSI RAM | Libre (0) |
| `uo2` | CS flash | CS flash |
| `uo3` | CS RAM | CS RAM |
| `uo4` | SCK RAM | Libre (0) |
| `uo5` | SCK flash | SCK (compartido) |
| `uo6`, `uo7` | LED, TXD | LED, TXD |
| `ui0` | MISO flash | MISO (compartido) |
| `ui1` | MISO RAM | Libre |
| `ui2` | RXD | RXD |
| `ui3` | Sin uso | IRQ |

**Lo que se mantiene de la V1:** WREN antes de cada escritura, lectura de 32 bits, dirección de 2 bytes para la FM25V02, SCK solo durante la trama, datos en *little-endian* y núcleo sin latches.

**Lo que no se mantiene:** el bus de la V2 escribe siempre la palabra completa (4 bytes), así que `sb` y `sh` sobrescriben los bytes vecinos. La V1 sí respetaba `mem_wmask`. Los programas de la V2 escriben en la RAM solo con `sw`.

## 3. Estructura

```
v2_spi_unico_irq/
├── rtl/        Verilog del procesador (5 archivos)
├── firmware/   hello_irq.S y rvasm.py (ensamblador mínimo RV32I + CSR, en Python)
├── sim/        Testbench, modelos de flash y RAM (los de la V1), Makefile, vistas de GTKWave, cocotb
│   └── hex/    hello_irq.hex (simulación) y hello_irq.bin (flash)
├── sintesis/   synth.ys, librería sky130_fd_sc_hd y synth_stat.txt
├── fpga/       Top para la Tang Primer 20K, pines, scripts de Gowin, grabación de la flash y captura de PulseView
├── tinytapeout/ Proyecto Tiny Tapeout de la V2 y flujo local con LibreLane (flujo_tt.sh, resumen_tt.py)
├── post_layout/ Netlist post-layout, resumen, métricas y render del layout que deja flujo_tt.sh
└── img/        Diagramas y capturas
```

## 4. Cómo correrla

```bash
cd v2_spi_unico_irq/sim
export PATH=~/iverilog12/bin:$PATH
```

| Comando | Qué hace |
|---|---|
| `make sim` | Simulación funcional: saludo + 4 interrupciones, y vista de GTKWave |
| `make cocotb` | Pruebas cocotb (activar antes el entorno de cocotb) |
| `make synth` | Síntesis con Yosys a celdas sky130 |
| `make post_sintesis` | Simulación de la netlist hasta el saludo (`GL_ARGS=` para correr también las IRQ; `GL_ARGS=+max_us=N` para cortarla a los N µs) |
| `make post_layout` | Simulación de la netlist post-layout, con los mismos `GL_ARGS` (antes: `cd ../tinytapeout && ./flujo_tt.sh todo`) |
| `make firmware` | Ensambla `firmware/hello_irq.S` en `hex/hello_irq.hex` y `hex/hello_irq.bin` (no hace falta la toolchain RISC-V) |

## 5. Programa `hello_irq.S`

| Dirección | Qué hay |
|---|---|
| `0x00` | `nop` (el núcleo no ejecuta la primera instrucción después del reset) |
| `0x04`–`0x78` | Inicio: `mtvec` = `0x80`, saludo desde la flash, "Hello World " en la RAM (3 × `sw`) y de vuelta con `lbu`, `mstatus.MIE` = 1 |
| `0x7C` | `bucle: j bucle` (aquí espera las interrupciones; `mepc` = `0x7C`) |
| `0x80` | Rutina de atención: contador de 0 a 9, envía `IRQ n`, cambia el LED y `mret` |
| `0xC8`, `0xE8` | `puts` (cadena terminada en 0, desde la flash o la RAM) y `putc` |
| `0x108` | Textos |

Salida esperada en la UART:

```
femto_UN FPGA
Hello World
Esperando IRQ...
IRQ 1
IRQ 2
...
```

## 6. Simulación funcional

El testbench (`sim/tt_um_femto_TB.v`) espera las tres líneas del saludo y luego genera las interrupciones:

1. un pulso de 4 ciclos → `IRQ 1`;
2. IRQ en 1 durante 300 µs → una sola `IRQ 2`;
3. dos pulsos separados 2000 ciclos → `IRQ 3` e `IRQ 4`; el segundo llega durante la rutina y se atiende al salir.

El MISO es una sola línea: el modelo de la flash la deja en alta impedancia con su CS en alto, y el de la RAM se aísla con su CS, como en la placa.

La vista `sim/tt_um_femto_v2.gtkw` agrupa la UART (`uart_texto` y `uart_line` en ASCII), las interrupciones (`IRQ`, petición pendiente, `mstatus`, `mcause`, `mtvec`, `mepc`, PC), los pines del bus, el estado de `MappedSPIBus`, los primeros bytes de la RAM y los registros del programa.

**Salida en la terminal.** Las tres líneas del saludo y una línea `IRQ n` por cada interrupción; al final el LED queda en 0 (cuatro cambios).

![Salida de make sim en la terminal](img/sim_terminal.png)

**Arranque (0 a 1,3 ms).** El programa carga `s0` = `0x0040_0000` (UART) y `s1` = `0x0001_0000` (RAM), y `a0` recorre el texto del saludo en la flash (`0x108`, `0x109`…). Solo se mueve el CS de la flash; la RAM todavía tiene `FF`.

![Arranque: registros y lectura del texto desde la flash](img/sim_arranque.png)

**Saludo (1,5 a 3,3 ms).** `uart_line` arma "femto_UN FPGA" letra por letra y `uart_texto` lo muestra completo a los 2,5 ms. Después aparece la actividad del CS de la RAM: las tres escrituras (`06` WREN + `02` WRITE) y las lecturas con `lbu`, por el mismo SCK, MOSI y MISO que usa la flash. `mtvec` ya vale `0x80`.

![Saludo y primeros accesos a la RAM en el bus compartido](img/sim_saludo.png)

**"Hello World" leído de la RAM (5,6 a 7,4 ms).** `uart_texto` muestra "Hello World" y `uart_line` arma "Esperando IRQ...".

![Hello World y Esperando IRQ](img/sim_hello_world.png)

**Contenido de la RAM.** Los primeros bytes de la FM25V02 quedan en `48 65 6C 6C` ("Hell"): la escritura con WREN y el orden *little-endian* funcionan con el bus compartido.

![Bytes de Hello World en la FM25V02](img/sim_ram.png)

## 7. Pruebas con cocotb

`sim/tb_cocotb.v` conecta el chip con los modelos de la flash y la RAM en el bus compartido. `sim/test_femto.py` maneja el reloj, el reset y la IRQ desde Python, lee el pin TXD y revisa la RAM y el LED.

![Proceso de las pruebas con cocotb](img/cocotb_v2.png)

| Prueba | Qué verifica | Resultado |
|---|---|---|
| `saludo_flash_y_ram` | Las tres líneas del saludo y los bytes de "Hello World " en la FM25V02 | PASS (7,81 ms simulados) |
| `interrupciones` | Un pulso → `IRQ 1` y LED en 1; 300 µs en 1 → una sola `IRQ 2` y LED en 0; dos pulsos seguidos → `IRQ 3` e `IRQ 4` | PASS (13,36 ms simulados) |

Las dos pruebas tardan unos 28 s en total. La lectura de la UART se arranca en paralelo (`cocotb.start_soon`) antes de mover IRQ, porque la rutina empieza a enviar texto unos 100 µs después del flanco.

![Resultado de cocotb](img/cocotb_resultado.png)

## 8. Síntesis y simulación post-síntesis

Mismo flujo que la V1 (`sintesis/synth.ys`): Yosys a celdas `sky130_fd_sc_hd`, esquina típica.

| Resultado | V1 | V2 |
|---|---|---|
| Celdas | 7 938 | 7 209 |
| Área de celdas | 8,98 × 10⁴ µm² | 8,70 × 10⁴ µm² |
| Flip-flops (`dfxtp_2`) | 1 527 | 1 503 |
| Latches | 0 | 0 |

La V2 ocupa un 3 % menos que la V1: un solo controlador SPI reemplaza a dos, aunque el núcleo crece con los CSR y la lógica de interrupciones. El resumen completo está en [`sintesis/synth_stat.txt`](sintesis/synth_stat.txt).

La simulación post-síntesis usa el mismo testbench y los modelos de celdas de sky130 (`-DFUNCTIONAL -DUNIT_DELAY=#1`). La netlist da la misma salida que el RTL, en los mismos tiempos: `femto_UN FPGA` a los 2,515 ms, `Hello World` a los 5,005 ms, `Esperando IRQ...` a los 7,815 ms e `IRQ 1` a `IRQ 4` entre 9,126 y 13,059 ms, con el LED en 0 al final.

![Síntesis y post-síntesis en la terminal](img/post_sintesis_terminal.png)

En las ondas de la netlist se ven el texto de la UART, la actividad del CS de la RAM durante el saludo, los pulsos de IRQ (corto, 300 µs y dos seguidos) y el LED, que cambia con cada interrupción.

![Ondas de la simulación post-síntesis](img/post_sintesis_ondas.png)

## 9. Prueba en FPGA (Tang Primer 20K Dock)

La prueba usa las memorias de la [placa tester](../placa_tester/) del femto_UN. La placa tiene dos buses SPI, uno por memoria (la arquitectura del chip fabricado); para la V2 los dos buses se unen en una protoboard: SCK, MOSI y MISO de la flash con los de la RAM, y un CS para cada memoria. Las dos memorias dejan MISO en alta impedancia cuando su CS está en alto, así que pueden compartir ese cable.

| Elemento | Función |
|---|---|
| Tang Primer 20K Dock (GW2A-LV18PG256C8/I7) | femto_UN V2; PLL de 27 a 24 MHz |
| Flash ZD25WQ16B (placa tester, U1) | Programa `hello_irq.bin`, grabado con un programador CH341A |
| FM25V02 (placa tester, U2) | RAM SPI (32 KB, dirección de 2 bytes) |
| FTDI FT232R | UART a 115 200 baud |
| Analizador lógico (Saleae Logic compatible, PulseView) | Bus SPI: SCK, MOSI, MISO, CS flash y CS RAM |

![Montaje: Tang Primer 20K, placa tester, protoboard y FTDI](img/fpga_montaje.jpg)

### Grabación de la flash

La flash se graba fuera del montaje, con el CH341A conectado al conector J5 (J_PROG) de la placa tester: CS, MOSI, MISO, CLK, 3V3 y GND. flashrom no tiene la ZD25WQ16B en su lista, pero la reconoce por SFDP (`SFDP-capable chip`, 2048 kB). flashrom pide un archivo del tamaño de la flash, así que el programa se rellena con `FF` hasta 2 MB:

```bash
cd v2_spi_unico_irq/sim && make firmware          # hex/hello_irq.bin
cd ../fpga
make imagen                                       # build/flash.bin (2 MB)
make flash                                        # flashrom: borra, graba y verifica
```

Los primeros bytes de la flash deben ser `13 00 00 00 37 04 40 00` (`nop`, `lui s0, 0x400`). Antes de conectar el CH341A conviene medir que sus líneas trabajen a 3,3 V: algunas versiones sacan 5 V en CS, CLK y MOSI.

### Conexiones

Todo el bus va en el PMOD0 del Dock. El bus de la flash sale por J5 y el de la RAM por los puntos de prueba:

| Señal | Pin FPGA | Placa tester | Analizador |
|---|---|---|---|
| SCK | T7 | J5 CLK + TP9 (SCK RAM) | D0 |
| MOSI | T8 | J5 MOSI + TP8 (MOSI RAM) | D1 |
| MISO | P9 | J5 MISO + TP7 (MISO RAM) | D2 |
| CS flash | P8 | J5 CS | D3 |
| CS RAM | T6 | TP10 | D4 |
| 3V3 / GND | 3V3 / GND del Dock | J5 3V3 / J5 GND | GND |
| UART TX / RX | P6 / R8 (FTDI) | — | — |

- **Botones:** S0 = reset (sin rebotes), S1 = IRQ (con antirrebote).
- **LEDs:** L14 = LED del femto, L16 = latido, N14 = acceso a la RAM, N16 = acceso a la flash.
- **Bus:** 30 kHz (`SPI_DIV = 400`) con `SPI_CS_WAIT = 6`. Cada lectura de instrucción tarda unos 2,3 ms.

```bash
cd v2_spi_unico_irq/fpga
make bitstream && make prog                       # Gowin + openFPGALoader (switch 1 del DIP en ON)
sudo minicom -b 115200 -D /dev/ttyUSB0            # luego S0 (reset) y S1 (IRQ)
```

![Salida en minicom](img/fpga_flash_minicom.png)

Con S0 aparecen `femto_UN FPGA`, `Hello World` (leído de la RAM) y `Esperando IRQ...`; cada pulsación de S1 imprime una sola línea `IRQ n`.

### Captura del bus en PulseView

La captura completa está en [`fpga/prueba_flash_ram.sr`](fpga/prueba_flash_ram.sr) (2 MHz, 5 s). Empieza en la primera escritura en la RAM (disparo en el flanco de bajada de CS_RAM). Para ver las tramas se agregan dos decodificadores SPI, uno con CS# = CS_FLASH y otro con CS# = CS_RAM (CS activo en bajo, CPOL = 0, CPHA = 0, MSB primero, 8 bits).

**Vista general (5 s).** CS_FLASH está activo casi todo el tiempo: el femto no tiene caché y lee cada instrucción de la flash, incluso en `bucle: j bucle`. CS_RAM solo se mueve en los primeros 450 ms, cuando el programa guarda "Hello World " y lo vuelve a leer; después la RAM no se usa, porque el contador de IRQ va en un registro. Los dos CS nunca están en bajo al mismo tiempo.

![Vista general de la captura](img/fpga_pulseview_general.png)

**Escrituras en la RAM (0 a 25 ms).** Cada `sw` produce dos tramas en CS_RAM: `06` (WREN), el CS sube (estado `GAP`) y luego `02` + 2 bytes de dirección + 4 bytes de dato en *little-endian*. Entre una y otra escritura aparecen lecturas de la flash (las instrucciones siguientes). MISO queda en `FF` durante las escrituras porque la RAM no contesta.

| Tiempo | MOSI |
|---|---|
| 0 / 0,5 ms | `06` (coincide con el disparo) · `02 00 00 48 65 6C 6C` ("Hell") |
| 9,5 / 9,9 ms | `06` · `02 00 04 6F 20 57 6F` ("o Wo") |
| 18,9 / 19,4 ms | `06` · `02 00 08 72 6C 64 20` ("rld ") |
| 23,7 / 24,2 ms | `06` · `02 00 0C 00 00 00 00` (fin de la cadena) |

![Escrituras en la RAM](img/fpga_pulseview_escrituras_ram.png)

**Lecturas de la RAM (38 a 452 ms).** `puts` lee la cadena con `lbu`, un byte por vez. El bus siempre trae la palabra completa, así que cada dirección se lee cuatro veces (una por letra): `03 00 00` devuelve `48 65 6C 6C`, `03 00 04` devuelve `6F 20 57 6F`, `03 00 08` devuelve `72 6C 64 20` y `03 00 0C` devuelve `00 00 00 00`, que termina el texto. Son 13 lecturas, separadas unos 34 ms (el `putc` de cada letra, ejecutado desde la flash).

![Lecturas de la RAM](img/fpga_pulseview_lecturas_ram.png)

**Lecturas de la flash.** Cada trama es `03` + 3 bytes de dirección + 4 bytes de dato. En el acercamiento se ven `03 00 01 04` → `67 80 00 00` (`ret` de `putc`), `03 00 00 DC` → `13 05 15 00` (`addi a0, a0, 1` de `puts`) y `03 00 00 E0` → `6F F0 DF FE` (`j puts_sig`). Durante los primeros 4 bytes MISO no lleva información: la flash todavía está recibiendo el comando.

![Lecturas de la flash](img/fpga_pulseview_flash.png)

Al comparar las 2 142 lecturas de la flash de la captura con `hello_irq.bin`, 2 137 coinciden. Desde los 1 179 ms el procesador queda en `0x7C` (`bucle`), y a los 2 748, 3 802 y 4 988 ms salta a `0x80`: son tres interrupciones (S1) atendidas por la rutina, que lee `txt_irq` de la flash y vuelve con `mret` a `0x7C`.

Recursos de Gowin para este diseño: 2 627 LUT + ALU (13 %), 1 613 registros (10 %, 0 latches), 1 rPLL; Fmax de 33,1 MHz con el reloj de 24 MHz. La mayor parte de los registros es el banco de 32 × 32 bits, hecho con flip-flops.

## 10. Flujo de Tiny Tapeout y simulación post-layout

Igual que en la [V1](../v1_base/README.md#8-flujo-de-tiny-tapeout-y-simulación-post-layout), la carpeta [`tinytapeout/`](tinytapeout/) convierte la V2 en un proyecto de Tiny Tapeout y corre en el computador los mismos pasos que las GitHub Actions de Tiny Tapeout: pruebas del RTL, GDS con LibreLane (tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker, PDK sky130A), resúmenes, imagen del layout y pruebas sobre la netlist post-layout. Se mantienen el tamaño (4×2 tiles) y la configuración del chip fabricado; `info.yaml` cambia los pines por el bus único (`ui[0]`, `uo[0]`, `uo[5]`) y la interrupción (`ui[3]`), y deja libres `ui[1]`, `uo[1]` y `uo[4]`.

```bash
cd v2_spi_unico_irq/tinytapeout
./flujo_tt.sh instalar   # una sola vez (si ya se hizo para la V1, solo crea el entorno de Python)
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Las corridas quedan en `~/tt_femto_v2`. El paso `copiar` deja en `post_layout/` la netlist, `resumen.md`, `metrics.csv` y `gds_render.png`, y `resumen_tt.py` llena las tablas de esta sección a partir de `metrics.csv` y `resumen.md`, con la V1 al lado para comparar. La prueba cocotb de Tiny Tapeout (`tinytapeout/test`) es una sola: saludo, contenido de la RAM y las cuatro interrupciones, en el RTL y en la netlist post-layout.

### Layout

![Layout de femto_UN V2 (4×2 tiles)](post_layout/gds_render.png)

### Resultados

<!-- inicio resultados_tt -->
| Resultado | V1 | V2 |
|---|---|---|
| Área del bloque (4×2 tiles) | 154 113 µm² | 154 113 µm² |
| Área de celdas | 116 238 µm² | 106 774 µm² |
| Ocupación del bloque (celdas / bloque) | 75,4 % | 69,3 % |
| Utilización del núcleo (resumen de TT) | 65,5 % | 60,8 % |
| Celdas (sin relleno ni tap) | 11 342 | 9 933 |
| Flip-flops / latches | 1 559 / 0 | 1 537 / 0 |
| Cable ruteado | 362 mm | 406 mm |
| DRC ruteo / Magic | 0 / 0 | 0 / 0 |
| LVS | 0 errores | 0 errores |
| Diodos de antena | 122 | 145 |
| Redes con aviso de antena | 19 (23 pines) | 30 (39 pines) |
| Violaciones de hold (todas las esquinas) | 0 | 0 |
| Reloj máximo en la peor esquina | ≈ 33,7 MHz | ≈ 36,4 MHz |

Tiempos con el reloj de 25 ns (40 MHz) que fija el flujo:

| Esquina | Setup (peor holgura) | Hold (peor holgura) | Violaciones de setup |
|---|---|---|---|
| tt, 25 °C, 1,80 V | +4,94 ns | +0,31 ns | 0 |
| ff, −40 °C, 1,95 V | +6,12 ns | +0,11 ns | 0 |
| ss, 100 °C, 1,60 V | −2,07 ns | +0,87 ns | 1082 |
<!-- fin resultados_tt -->

- **Ocupación del bloque:** área de las celdas lógicas dividida por el área de 4×2 tiles. La "utilización del núcleo" es la que muestra el resumen de Tiny Tapeout y se calcula sobre el área útil, sin el borde; por eso no coinciden.
- **Antenas:** en Tiny Tapeout son avisos, no impiden el envío.
- **Tiempos:** el flujo restringe el reloj a 40 MHz. Las violaciones de setup aparecen solo en la esquina lenta (ss, 100 °C); la fila "Reloj máximo en la peor esquina" es el reloj con el que el diseño cumple en todas las esquinas, frente a los 25 MHz de la simulación y los 24 MHz de la FPGA.

### Simulación post-layout

```bash
cd v2_spi_unico_irq/sim
make post_layout              # hasta el saludo
make post_layout GL_ARGS=     # saludo + cuatro interrupciones
```

Simula `post_layout/tt_um_femto.v`, la netlist final de LibreLane con pines de alimentación en cada celda (`-DUSE_POWER_PINS -DFUNCTIONAL -DUNIT_DELAY=#1`), con el mismo testbench, modelos de memoria y programa que la simulación funcional y la post-síntesis. El testbench conecta VPWR y VGND solo cuando se compila con `USE_POWER_PINS`. Los tiempos coinciden con el RTL: `femto_UN FPGA` hacia los 2,5 ms e `IRQ 1` a `IRQ 4` entre 9,1 y 13,1 ms.

**Saludo.** `uart_line` arma "femto_UN FPGA" letra por letra mientras el bus lee el texto de la flash.

![Saludo en la simulación post-layout](img/post_layout_saludo.png)

**IRQ 1 (pulso corto).** Tras "Esperando IRQ..." llega un pulso de 4 ciclos en IRQ; la rutina imprime `IRQ 1` y al final pone el LED en 1.

![IRQ 1 en la simulación post-layout](img/post_layout_irq1.png)

**IRQ 2 (IRQ en 1 durante 300 µs).** Se atiende una sola vez, porque la interrupción es por flanco. El LED baja poco después del flanco y no al final de la rutina: el LED es el bit 2 del registro de control de la UART, y el primer `putc` de la nueva rutina escribe ese registro (pulso de enviar). Al terminar, la rutina escribe el LED en 0. Lo mismo ocurre en el RTL, porque es el mismo programa.

![IRQ 2 en la simulación post-layout](img/post_layout_irq2.png)

**IRQ 3 e IRQ 4 (dos pulsos seguidos).** Los dos pulsos están separados 2000 ciclos (80 µs) a propósito: el segundo llega mientras la rutina de la IRQ 3 sigue enviando texto, queda pendiente y se atiende apenas termina el `mret`. Por eso salen `IRQ 3` y, justo después, `IRQ 4`, sin perder ninguna. El LED vuelve a subir al final de la IRQ 3 y baja con la IRQ 4; termina en 0 después de cuatro cambios.

![IRQ 3 en la simulación post-layout](img/post_layout_irq3.png)

![IRQ 4 en la simulación post-layout](img/post_layout_irq4.png)

Esta simulación comprueba el funcionamiento lógico del layout con un retardo fijo de 1 ns por celda; los retardos reales se revisan en el análisis de tiempos de LibreLane.

## 11. Limitaciones

- `sb` y `sh` no están soportados en la RAM (sección 2).
- El bus de la FPGA quedó a 30 kHz, así que cada instrucción tarda unos 2,3 ms y el saludo cerca de un segundo. La flash y la FM25V02 admiten un SCK mucho más alto; bajar `SPI_DIV` y `CS_WAIT` en `top_tang20k.v` acelera el procesador sin cambiar el RTL.
- En la captura de PulseView, 5 de las 2 142 lecturas de la flash devolvieron `FF FF FF FF` (MISO sin manejar), todas mientras el procesador estaba en el bucle; el programa siguió funcionando. No se identificó la causa; el montaje usa cables largos y una protoboard.
- El banco de registros sigue hecho con flip-flops; la V3 lo cambia por una memoria generada con OpenRAM.
