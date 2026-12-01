# V1 — femto_UN fabricado, con los errores corregidos

La V1 es el procesador **femto_UN** que se envió a fabricar en el shuttle TTSKY25b de Tiny Tapeout (commit [`baab83f`](https://github.com/cicamargoba/femto_UN/commit/baab83f5b7fe16083744b88fc54fe699873517e1) de `cicamargoba/femto_UN`), con la misma arquitectura y los errores encontrados en las pruebas del chip ya corregidos. Se verifica en tres niveles: simulación funcional (Icarus Verilog), pruebas con cocotb y simulación post-síntesis con celdas sky130.

**Resultado:** el programa `hello_ram.S` escribe "Hello World" en la RAM SPI, lo lee byte por byte y lo envía por la UART. Sale correcto en la simulación funcional, en cocotb (2/2 pruebas) y en la netlist post-síntesis.

## 1. Arquitectura

```mermaid
flowchart LR
    CPU["<b>FemtoRV32 Quark</b><br/>RV32I<br/>femtorv32_quark.v"]
    DEC["Decodificador<br/>mem_address[31:16]"]
    MUX["Multiplexor<br/>mem_rdata"]
    FL["MappedSPIFlash<br/>0x0000_xxxx"]
    RAM["MappedSPIRAM<br/>0x0001_xxxx"]
    UART["perip_uart + uart<br/>0x0040_xxxx"]
    XF[("Flash SPI<br/>programa")]
    XR[("FM25V02<br/>F-RAM 32 KB")]
    PC(["Terminal<br/>TXD / RXD"])

    CPU -- "mem_address" --> DEC
    DEC -- "cs[0]" --> FL
    DEC -- "cs[6]" --> RAM
    DEC -- "cs[5]" --> UART
    CPU -- "mem_wdata, mem_wmask, rd, wr" --> RAM
    CPU -- "mem_wdata, wr" --> UART
    FL -- "rdata" --> MUX
    RAM -- "rdata" --> MUX
    UART -- "d_out" --> MUX
    MUX -- "mem_rdata" --> CPU
    FL <-- "SPI: uo0, uo2, uo5 / ui0" --> XF
    RAM <-- "SPI: uo1, uo3, uo4 / ui1" --> XR
    UART <-- "uo7 / ui2" --> PC

    linkStyle 0,1,2,3 stroke:#8B0000,stroke-width:2px
    linkStyle 4,5 stroke:#2E7D32,stroke-width:2px
    linkStyle 6,7,8,9 stroke:#1565C0,stroke-width:2px
    linkStyle 10,11,12 stroke:#E65100,stroke-width:2px
```

Colores de las conexiones: rojo, dirección y selección; verde, datos hacia los periféricos; azul, datos hacia el CPU; naranja, pines del chip.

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

`sim/tb_cocotb.v` conecta el chip con los modelos de la flash y la RAM; `sim/test_femto.py` tiene dos pruebas:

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

La netlist post-síntesis solo tiene celdas de lógica. Las celdas de relleno, desacople, árbol de reloj y los diodos de antena (`ANTENNA_n`) se agregan después, al colocar y rutear (post-layout).

## 8. Limitaciones

- Verificado en simulación; falta probarlo en hardware (FPGA o un nuevo chip).
- No se generó la netlist post-layout de la V1 (requiere correr el flujo completo de Tiny Tapeout).
- El núcleo no tiene interrupciones; se agregan en la V2.
