# V2 — Bus SPI único e interrupciones

La V2 parte de la [V1](../v1_base/) y cambia dos cosas de la arquitectura:

- **Un solo bus SPI** para la flash y la RAM. SCK, MOSI y MISO son compartidos y cada memoria tiene su propio chip select. Un controlador (`MappedSPIBus.v`) reemplaza a `MappedSPIFlash.v` y `MappedSPIRAM.v`, y quedan libres tres pines del chip.
- **Interrupciones.** El núcleo `femtorv32_quark_un_irq.v` agrega una entrada de IRQ, los CSR `mstatus`, `mtvec`, `mepc` y `mcause`, y la instrucción `mret`.

Se verifica en simulación funcional (Icarus Verilog), pruebas con cocotb (2/2) y simulación post-síntesis con celdas sky130, que dan la misma salida; además se probó en FPGA (Tang Primer 20K, con un ESP32-C6 que emula la flash y una FM25V02 como RAM).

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

El dato viaja en *little-endian*. Estados: `IDLE` (0), `WREN` (1), `GAP` (2, CS en alto entre WREN y WRITE), `XFER` (3, comando + dirección + dato) y `DONE` (4, CS en alto antes de aceptar otro pedido). Parámetros: `SPI_DIV` (SCK = clk / (2·`SPI_DIV`)) y `SPI_CS_WAIT` (espera antes del primer flanco de SCK y después de cada trama, para memorias lentas como el ESP32).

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
│   └── hex/    hello_irq.hex (simulación) y hello_irq.bin (ESP32)
├── sintesis/   synth.ys, librería sky130_fd_sc_hd y synth_stat.txt
├── fpga/       Top para la Tang Primer 20K, pines, scripts de Gowin y emulador de flash del ESP32-C6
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

| Elemento | Función |
|---|---|
| Tang Primer 20K Dock (GW2A-LV18PG256C8/I7) | femto_UN V2; PLL de 27 a 24 MHz |
| ESP32-C6 | Emula la flash con `hello_irq.bin` (`fpga/esp32_flash_emu/`) |
| FM25V02 | RAM SPI (32 KB, dirección de 2 bytes) |
| FTDI FT232R | UART a 115 200 baud |

Todo el bus va en el PMOD0 del Dock:

| Señal | Pin FPGA | ESP32-C6 | FM25V02 |
|---|---|---|---|
| SCK | T7 | GPIO6 | pin 6 |
| MOSI | T8 | GPIO5 | pin 5 |
| MISO | P9 | GPIO4 | pin 2 |
| CS flash | P8 | GPIO7 | — |
| CS RAM | T6 | — | pin 1 |
| UART TX / RX | P6 / R8 (FTDI) | | |

- **Botones:** S0 = reset (sin rebotes), S1 = IRQ (con antirrebote).
- **LEDs:** L14 = LED del femto, L16 = latido, N14 = acceso a la RAM, N16 = acceso a la flash.
- **Bus:** 30 kHz (`SPI_DIV = 400`) con `SPI_CS_WAIT = 6`, para que el ESP32 alcance a responder. Cada instrucción tarda unos 2 ms.

```bash
cd v2_spi_unico_irq/sim && make firmware          # hex/hello_irq.bin
cd ../fpga
make esp-firmware && make esp-upload              # emulador de flash en el ESP32-C6
make bitstream && make prog                       # Gowin + openFPGALoader
sudo minicom -b 115200 -D /dev/ttyUSB0            # luego S0 (reset) y S1 (IRQ)
```

![Salida en minicom con interrupciones](img/fpga_minicom.webp)

La captura corresponde a la prueba en hardware de este diseño (bus único e interrupciones), con el programa de prueba original, que da la misma salida que `hello_irq.S`. Cada pulsación de S1 imprime una sola línea `IRQ n`. En la captura el saludo reaparece después de varias interrupciones sin presionar S0; en simulación no ocurre, así que la causa probable está en el montaje o en el emulador de flash (el comando `p` del ESP32 muestra las transacciones con error).

Recursos de Gowin para este diseño: 2 627 LUT + ALU (13 %), 1 613 registros (10 %, 0 latches), 1 rPLL; Fmax de 33,1 MHz con el reloj de 24 MHz. La mayor parte de los registros es el banco de 32 × 32 bits, hecho con flip-flops.

## 10. Limitaciones

- `sb` y `sh` no están soportados en la RAM (sección 2).
- Falta repetir la prueba en FPGA con el bitstream de esta carpeta (que agrega los resets de `uart.v` y `MappedSPIBus.v`) y con `hello_irq.bin`, y tomar la foto del montaje.
- Con el bus a 30 kHz el procesador es lento en la FPGA (el saludo tarda cerca de un segundo); lo limita el ESP32, que emula la flash por software.
- No se generó la netlist post-layout.
- El banco de registros sigue hecho con flip-flops; la V3 lo cambia por una memoria generada con OpenRAM.
