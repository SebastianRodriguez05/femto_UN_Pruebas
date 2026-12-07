# V3 — Banco de registros en OpenRAM

La V3 parte de la [V2](../v2_spi_unico_irq/) (bus SPI único e interrupciones) y cambia una sola parte: el **banco de registros de 32 × 32 bits**. En la V1 y la V2 se hacía con 1 024 flip-flops y sus multiplexores de lectura. En la V3 pasa a una **SRAM generada con OpenRAM**, la macro `sky130_sram_32x32`, de un solo puerto de lectura/escritura. El objetivo es medir cuánto espacio ocupa el procesador con la macro.

**Resultado:** el procesador completo pasa de 87 040 µm² (V2) a **80 364 µm²** (36 535 µm² de celdas estándar + 43 829 µm² de la macro), un **7,7 % menos**. El funcionamiento no cambia: la simulación funcional, cocotb (2/2) y la post-síntesis dan la misma salida que la V2, con cada línea entre 18 y 93 µs más tarde por los dos ciclos extra de cada instrucción.

**Flujo de Tiny Tapeout:** la macro se genera con OpenRAM en el computador y la V3 pasa por todo el flujo de Tiny Tapeout (LibreLane) en 4×2 tiles: ruteo sin violaciones, LVS correcto, DRC sin errores fuera de la memoria y simulación post-layout con la misma salida. Después del layout ocupa **84 818 µm²**, un **20,6 % menos** que la V2 (106 774 µm²). Ver la [sección 9](#9-flujo-de-tiny-tapeout-y-simulación-post-layout).

## 1. Qué es OpenRAM y qué macro se usa

[OpenRAM](https://openram.org/) es un compilador de memorias de código abierto. A partir de una configuración (palabras, bits por palabra, puertos y tecnología), genera una SRAM completa para sky130: el layout (GDS), la vista para colocar y rutear (LEF), los tiempos (`.lib`) y un modelo Verilog para simular. La memoria resultante es una **macro**: un bloque ya dibujado que el flujo de síntesis no toca, solo lo conecta y lo coloca.

La macro de esta versión es la del trabajo de comparación de área del banco de registros:

| Característica | Valor |
|---|---|
| Nombre | `sky130_sram_32x32` |
| Palabras × bits | 32 × 33: 32 bits de dato + 1 columna de repuesto (`spare_wen0`), que no se usa |
| Puertos | 1 de lectura/escritura (1RW): `clk0`, `csb0`, `web0`, `spare_wen0`, `addr0[4:0]`, `din0[32:0]`, `dout0[32:0]` |
| Alimentación | `vccd1` y `vssd1` (solo con `USE_POWER_PINS`) |
| Tamaño (LEF) | 287,32 × 152,54 µm = 43 829 µm² |

**Cómo se usa el puerto.** `csb0` y `web0` son activas en bajo. Con `csb0 = 0` y `web0 = 1` se lee; con `csb0 = 0` y `web0 = 0` se escribe; con `csb0 = 1` la macro no hace nada. Las entradas se registran en el **flanco de subida** de `clk0`, la escritura o la lectura ocurre en el **flanco de bajada** y el dato leído queda en `dout0` para el **siguiente flanco de subida**. La lectura es síncrona: hay un ciclo entre pedir un registro y tenerlo.

## 2. Arquitectura

![Diagrama de bloques de femto_UN V3](img/diagrama_bloques_v3.png)

Todo lo externo al núcleo (bus SPI, UART, decodificador, multiplexor) es igual que en la V2. Dentro del núcleo, `regfile_openram.v` reemplaza al arreglo `registerFile`. Fuente editable: [`img/diagrama_bloques_v3.svg`](img/diagrama_bloques_v3.svg).

### 2.1 `regfile_openram.v`: la macro como banco de registros

El módulo traduce una interfaz sencilla (`en`, `we`, `addr`, `din`, `dout`) a las señales de la macro, y hace que `x0` se lea siempre como 0. La SRAM arranca con contenido indefinido y el núcleo nunca escribe `x0`, así que basta con recordar si la última lectura fue de la dirección 0.

```verilog
  // Señales de la macro (csb0 y web0 son activas en bajo)
  wire        rf_csb0  = ~en;      // 0 = macro seleccionada
  wire        rf_web0  = ~we;      // 0 = escribir, 1 = leer
  wire [4:0]  rf_addr0 = addr;
  wire [31:0] rf_din0  = din;
  wire [32:0] rf_dout0_w;          // 33 bits: dato + columna de repuesto

  sky130_sram_32x32 regfile_sram (
    .clk0       (clk),
    .csb0       (rf_csb0),
    .web0       (rf_web0),
    .spare_wen0 (1'b0),            // columna de repuesto sin usar
    .addr0      (rf_addr0),
    .din0       ({1'b0, rf_din0}),
    .dout0      (rf_dout0_w)
  );

  // x0: se recuerda si la última lectura fue de la dirección 0
  reg leyo_x0;
  always @(posedge clk)
    if (en & ~we) leyo_x0 <= (addr == 5'd0);

  assign dout = leyo_x0 ? 32'd0 : rf_dout0_w[31:0];
```

### 2.2 Cambios en el núcleo: leer rs1 y rs2 con un solo puerto

Con flip-flops, el núcleo leía rs1 y rs2 a la vez, en el mismo ciclo en que llegaba la instrucción:

```verilog
// V2 (flip-flops): dos lecturas combinacionales en el mismo ciclo
WAIT_INSTR: if (!mem_rbusy) begin
   rs1   <= registerFile[mem_rdata[19:15]];
   rs2   <= registerFile[mem_rdata[24:20]];
   instr <= mem_rdata[31:2];
   state <= EXECUTE;
end
```

La macro tiene un solo puerto y su lectura tarda un ciclo, así que se agregan dos estados (`READ_RS2` y `READ_DONE`) y la máquina pasa a una codificación one-hot de 6 bits:

```verilog
// V3 (OpenRAM): una lectura por ciclo
WAIT_INSTR: if (!mem_rbusy) begin
   instr <= mem_rdata[31:2];
   state <= READ_RS2;          // la SRAM ya está leyendo rs1
end
READ_RS2: begin
   rs1   <= rf_dout;
   state <= READ_DONE;         // la SRAM está leyendo rs2
end
READ_DONE: begin
   rs2   <= rf_dout;
   state <= EXECUTE;
end
```

En cada ciclo se elige qué hace la SRAM: leer rs1 cuando llega la instrucción, leer rs2 en `READ_RS2` o escribir rd cuando hay `writeBack` (en `EXECUTE` o `WAIT_ALU_OR_MEM`). Lecturas y escrituras están en estados distintos, así que nunca chocan:

```verilog
wire        rf_leer_rs1 = (state == WAIT_INSTR) & !mem_rbusy;
wire        rf_leer_rs2 = (state == READ_RS2);
wire        rf_escribir = writeBack & (rdId != 5'd0);
wire [4:0]  rf_addr = rf_escribir ? rdId :
                      rf_leer_rs1 ? mem_rdata[19:15] : instr[24:20];

regfile_openram banco (
   .clk (clk),
   .en  (rf_leer_rs1 | rf_leer_rs2 | rf_escribir),
   .we  (rf_escribir),
   .addr(rf_addr),
   .din (writeBackData),
   .dout(rf_dout)
);
```

| Estado | Qué hace la SRAM | Qué guarda el núcleo |
|---|---|---|
| `WAIT_INSTR` (llega la instrucción) | Lee rs1 (`mem_rdata[19:15]`) | `instr` |
| `READ_RS2` (nuevo) | Lee rs2 (`instr[24:20]`) | `rs1` ← `dout` |
| `READ_DONE` (nuevo) | — | `rs2` ← `dout` |
| `EXECUTE` / `WAIT_ALU_OR_MEM` | Escribe rd (`writeBackData`) | — |

**Costo:** 2 ciclos más por instrucción. Como cada instrucción ya tarda unos 270 ciclos por la lectura de la flash SPI, el procesador es menos de 1 % más lento. El saludo termina a los 7,870 ms (V2: 7,815 ms).

### 2.3 Simulación y síntesis de la macro

- **Simulación:** `rtl/sky130_sram_32x32.v` es un modelo con los mismos puertos y tiempos que el que genera OpenRAM. Registra las entradas en el flanco de subida, deja `dout0` en X 1 ns después (el dato anterior deja de valer), escribe o lee en el flanco de bajada y entrega el dato 3 ns después:

  ```verilog
  always @(posedge clk0) begin
    csb0_reg = csb0;  web0_reg = web0;  addr0_reg = addr0;  din0_reg = din0;
    #(T_HOLD) dout0 = 33'bx;
  end
  always @(negedge clk0) if (!csb0_reg && !web0_reg) mem[addr0_reg][31:0] = din0_reg[31:0];
  always @(negedge clk0) if (!csb0_reg &&  web0_reg) dout0 <= #(DELAY) mem[addr0_reg];
  ```

- **Síntesis:** Yosys no debe sintetizar la memoria; solo conectarla. `rtl/sky130_sram_32x32_bb.v` la declara como caja negra (`(* blackbox *)`) y `synth.ys` la lee con `-lib`. En la netlist queda una sola instancia de `sky130_sram_32x32`, y su área se suma aparte con `make area`.

  ```
  read_verilog ../rtl/regfile_openram.v
  read_verilog -lib ../rtl/sky130_sram_32x32_bb.v
  ```

## 3. Área

![Área: celdas estándar + macro OpenRAM](img/area_terminal.png)

| | V1 | V2 | V3 |
|---|---|---|---|
| Celdas estándar | 89 800 µm² | 87 040 µm² | 36 535 µm² |
| Macro OpenRAM | — | — | 43 829 µm² |
| **Total** | **89 800 µm²** | **87 040 µm²** | **80 364 µm²** |
| Frente a la V2 | | | −6 676 µm² (−7,7 %) |

- Quitar el banco de flip-flops elimina 50 505 µm² de celdas: los 1 024 flip-flops y los multiplexores que eligen rs1 y rs2 entre 32 registros.
- La macro agrega 43 829 µm², así que el ahorro neto es de 6 676 µm².
- La macro ocupa casi lo mismo que la lógica que reemplaza. Una SRAM de solo 32 palabras tiene mucha periferia para tan pocas celdas de memoria: decodificadores, amplificadores de lectura, control y el anillo de alimentación. Con memorias más grandes, la ventaja de OpenRAM crece.

Esta es el área de síntesis. Después del layout, la diferencia frente a la V2 crece a 20,6 % (84 818 µm² contra 106 774 µm²), porque en el layout el banco de flip-flops también necesitaba buffers de reloj y de hold ([sección 9.5](#95-resultados)).

## 4. Cambios respecto a la V2

| Archivo | Cambio |
|---|---|
| `rtl/regfile_openram.v` (nuevo) | Banco de registros sobre la macro (instancia `regfile_sram`), `x0` = 0 |
| `rtl/sky130_sram_32x32.v` (nuevo) | Modelo de simulación de la macro (puertos y tiempos de OpenRAM) |
| `rtl/sky130_sram_32x32_bb.v` (nuevo) | Caja negra de la macro para Yosys |
| `rtl/femtorv32_quark_un_irq.v` | Quita `registerFile`; instancia `regfile_openram`; estados `READ_RS2` y `READ_DONE` |
| `sim/Makefile` | Agrega la macro a la simulación; objetivo `make area` |
| `sim/tt_um_femto_v3.gtkw` | Grupo con los puertos de la SRAM, `rs1`, `rs2` y el estado; registros como palabras de la macro |
| `sintesis/synth.ys` | Lee la caja negra de la macro |
| `macros/`, `tinytapeout/`, `post_layout/` (nuevos) | Generación de la macro con OpenRAM, flujo de Tiny Tapeout y sus resultados (sección 9) |

## 5. Estructura y cómo correrla

```
v3_spi_unico_openram_irq/
├── rtl/        RTL de la V2 + regfile_openram.v, modelo y caja negra de la macro
├── firmware/   hello_irq.S y rvasm.py (los de la V2)
├── sim/        Testbench, modelos de flash y RAM, Makefile, vistas de GTKWave, cocotb
├── sintesis/   synth.ys, librería sky130_fd_sc_hd y synth_stat.txt
├── macros/     Configuración y script de OpenRAM, y la macro generada (GDS, LEF, .lib, .v)
├── tinytapeout/ Proyecto Tiny Tapeout de la V3, red de alimentación (pdn_cfg.tcl) y scripts del flujo
├── post_layout/ Netlist post-layout, resumen, métricas, render y mapa del layout
└── img/        Diagramas y capturas
```

```bash
cd v3_spi_unico_openram_irq/sim
export PATH=~/iverilog12/bin:$PATH
```

| Comando | Qué hace |
|---|---|
| `make sim` | Simulación funcional (saludo + 4 interrupciones) y vista de GTKWave |
| `make cocotb` | Las dos pruebas de cocotb de la V2 |
| `make synth` | Síntesis con Yosys y área total (celdas + macro) |
| `make area` | Solo el cálculo del área |
| `make post_sintesis` | Netlist + modelo de la macro, hasta el saludo (`GL_ARGS=` para correr también las IRQ) |
| `make post_layout` | Netlist de LibreLane + modelo de la macro, con los mismos `GL_ARGS` (antes: `cd ../tinytapeout && ./flujo_tt.sh todo`) |

## 6. Simulación funcional

![Salida de make sim en la terminal](img/sim_terminal.png)

| Línea | V2 | V3 |
|---|---|---|
| `femto_UN FPGA` | 2,515 ms | 2,533 ms |
| `Hello World` | 5,005 ms | 5,041 ms |
| `Esperando IRQ...` | 7,815 ms | 7,870 ms |
| `IRQ 1` … `IRQ 4` | 9,126 … 13,059 ms | 9,190 … 13,152 ms |

**Vista completa (0 a 14 ms).** Saludo, "Hello World" leído de la RAM, las cuatro IRQ y el LED, que cambia con cada una.

![Simulación completa](img/sim_completa.png)

**Arranque y saludo.** `mtvec` toma `0x80` al empezar y `uart_line` arma "femto_UN FPGA" letra por letra.

![Arranque](img/sim_arranque.png)

![Saludo](img/sim_saludo.png)

**El banco de registros en la SRAM.** En cada instrucción, `csb0` baja para dos lecturas seguidas con `web0 = 1` (rs1 y rs2) y, si la instrucción escribe un registro, para la escritura con `web0 = 0` (rd). `dout0` pasa a X después de cada flanco de subida, como en la macro real, y el núcleo toma el dato antes. Los registros del programa se ven como palabras de la macro: `mem[8]` = `s0` = `0x0040_0000`, `mem[9]` = `s1` = `0x0001_0000`, y `mem[10]` = `a0` recorre el texto del saludo (`0x108`, `0x109`…).

![Lecturas y escrituras en la SRAM durante el arranque](img/sim_sram.png)

![Lecturas y escrituras en la SRAM durante el saludo](img/sim_sram_saludo.png)

**Interrupciones.** Con el primer pulso, `mstatus` ya está en 1; `mcause` pasa a 1, `mepc` guarda `0x7C` y empieza a salir "IRQ". Con IRQ en 1 durante 300 µs hay una sola interrupción y el LED cambia.

![Primera interrupción](img/sim_irq.png)

![IRQ larga: una sola interrupción](img/sim_irq_largo.png)

En la SRAM, el contador de interrupciones (`mem[18]` = `s2`) pasa de 1 a 2 y el estado del LED (`mem[19]` = `s3`) de 0 a 4. La RAM SPI conserva `48 65 6C 6C` ("Hell").

![Registros s2 y s3 en la SRAM durante una interrupción](img/sim_sram_irq.png)

## 7. Pruebas con cocotb

Son las mismas dos pruebas de la V2, sin cambios.

![Proceso de las pruebas con cocotb](img/cocotb_v3.png)

| Prueba | Resultado |
|---|---|
| `saludo_flash_y_ram` | PASS (7,87 ms simulados) |
| `interrupciones` | PASS (13,46 ms simulados) |

![Resultado de cocotb](img/cocotb_resultado.png)

## 8. Simulación post-síntesis

En la netlist, la macro es una instancia de `sky130_sram_32x32` y en la simulación la representa el mismo modelo de la RTL. La salida es la misma: saludo, `IRQ 1` a `IRQ 4` y el LED.

![Ondas de la simulación post-síntesis](img/post_sintesis_ondas.png)

## 9. Flujo de Tiny Tapeout y simulación post-layout

La V3 pasa por el mismo flujo de Tiny Tapeout que la [V1](../v1_base/README.md#8-flujo-de-tiny-tapeout-y-simulación-post-layout) y la [V2](../v2_spi_unico_irq/README.md#10-flujo-de-tiny-tapeout-y-simulación-post-layout): pruebas del RTL, GDS con LibreLane (tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker, PDK sky130A), resúmenes, imagen del layout y pruebas sobre la netlist post-layout, todo en el computador local. La diferencia es la macro: hay que generarla con OpenRAM, colocarla en el bloque y conectarla a la red de alimentación de Tiny Tapeout.

### 9.1 Generar la macro con OpenRAM

La carpeta [`macros/`](macros/) tiene la configuración (`sky130_sram_32x32_cfg.py`: 32 palabras de 32 bits, un puerto, una columna de repuesto, anillo de alimentación, sin máscara de escritura) y el script que instala OpenRAM y genera la macro:

```bash
cd v3_spi_unico_openram_irq/macros
./generar_macro.sh instalar   # una sola vez: OpenRAM en ~/OpenRAM, Python 3.12 y su PDK (varios GB)
./generar_macro.sh generar    # deja aquí el .gds, .lef, .lib, .v, .sp y la hoja de datos .html
```

OpenRAM usa una versión propia del PDK (2022.07.29) en `~/OpenRAM/pdk`, separada de la de LibreLane. Se configura sin Nix (`use_nix = False`) y sin su propia verificación DRC/LVS (`check_lvsdrc = False`), que con el Netgen de Fedora no terminaba; la verificación física la hace LibreLane con el diseño completo. La macro sale de 287,32 × 152,54 µm, con el anillo de alimentación así (LEF):

| Red | met4 (columnas) | met3 (filas) |
|---|---|---|
| `vccd1` (anillo exterior) | x = 0–1,74 y 285,58–287,32 µm | y = 0–1,74 y 150,8–152,54 µm |
| `vssd1` (anillo interior) | x = 3,48–5,22 y 282,1–283,84 µm | y = 3,48–5,22 y 147,32–149,06 µm |

Los pines de señal son cuadrados de met4 en el borde de abajo (`din0`, `dout0`, `clk0`) y en el de arriba (`addr0`).

### 9.2 Cómo correrlo

```bash
cd v3_spi_unico_openram_irq/tinytapeout
./flujo_tt.sh instalar   # una sola vez
./flujo_tt.sh pdn        # prueba rápida: LibreLane solo hasta la red de alimentación
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Además de los pasos de la V1 y la V2, la V3 tiene:

| Paso | Qué hace |
|---|---|
| `pdn` | Síntesis, floorplan con la macro y red de alimentación (unos minutos); imprime las comprobaciones de `pdn_cfg.tcl` |
| `continuar <Paso>` | Sigue una corrida detenida desde ese paso de LibreLane (p. ej. `Magic.WriteLEF`) en la misma carpeta `runs/wokwi`, sin repetir síntesis, colocación ni ruteo |
| `terminar` | Después de `continuar`: escribe `pdk.json` y `commit_id.json`, y hace resúmenes, entrega, imagen, `gl_test` y `copiar` |

`copiar` deja en `post_layout/` la netlist, `resumen.md`, `metrics.csv`, `gds_render.png` y `mapa_memoria.svg`, y escribe las tablas de resultados en este README. Dos scripts más ayudan a revisar: `revisar_drc.py` separa los errores de Magic dentro y fuera de la macro, y `mapa_layout.py` dibuja el mapa del layout.

### 9.3 Problemas que aparecieron y cómo se resolvieron

**1. La macro sin alimentación (`PDN-0232`).** La red de alimentación por defecto de LibreLane conecta las macros entre met4 y met5, pero Tiny Tapeout no deja usar met5: su red son franjas verticales en met4 y rieles en met1. Con la red por defecto, la macro queda sin conexión ("does not contain any shapes or vias"). Con la misma idea del ejemplo oficial `tt06-dffram-example`, [`tinytapeout/pdn_cfg.tcl`](tinytapeout/pdn_cfg.tcl) arma una red propia:

- Las franjas met4 se alinean con las columnas del anillo: 1,6 µm de ancho + 1,88 µm de separación = 3,48 µm, la distancia entre la columna de `vccd1` y la de `vssd1`; el paso es de 285,58 µm, la distancia entre las dos columnas de `vccd1`. El desfase (11,12 µm) lo calcula el script con la posición real de la macro.
- pdngen corta las franjas encima de la macro; al terminar, el script dibuja en met4 los tramos que cruzan la macro sobre sus columnas, así VPWR queda unido a `vccd1` y VGND a `vssd1`.
- No se define una rejilla de macro, que es la que pedía met5.
- `PDN_MACRO_CONNECTIONS` conecta los pines `vccd1`/`vssd1` a VPWR/VGND en la netlist; por eso `regfile_openram.v` ya no conecta la alimentación de la macro.

**2. El ruteo no convergía.** Con la memoria arriba a la derecha (y = 62,56 µm), entre su borde superior y el del bloque quedaban 8 µm para los pines de dirección, sin ninguna fila de celdas por el margen de 10 µm de la macro. El ruteo detallado se quedó en unas 400 violaciones (cortos en met1 y met2) después de 50 iteraciones. Con la memoria centrada en vertical (y = 35,36 µm) quedan unos 35 µm arriba y 33 µm abajo, y el ruteo llegó a 0 violaciones.

**3. Avisos de capas de Magic.** Las celdas de bits de la SRAM de sky130 usan capas especiales de la fundición (33/43, 22/21, 92/44, 115/43…) que la tecnología de Magic no define. Magic las ignora y escribe "Error while reading cell", y LibreLane toma ese texto como error fatal (`Magic.WriteLEF` se detenía). Son marcas de fabricación, no conexiones, y la macro se copia sin cambios al GDS final (`gds readonly`); se desactiva esa búsqueda de texto con `MAGIC_CAPTURE_ERRORS: false`.

**4. DRC de Magic dentro de la memoria.** Sobre el GDS completo, Magic marca 667 512 errores, **todos dentro de la macro y 0 fuera** (`revisar_drc.py`). Son las reglas de interconexión local, contactos y difusión que las celdas de bits de la SRAM no cumplen con las reglas normales, porque se dibujan con reglas especiales de la fundición, y subceldas que se superponen a propósito. La lógica y el ruteo no tienen errores. Se dejan como aviso con `ERROR_ON_MAGIC_DRC: false`. (Revisar con la vista abstracta de la macro, `MAGIC_DRC_USE_GDS: false`, no sirve: también carga abstractas las celdas estándar y salen errores falsos de `nwell.4`).

**5. Cuatro superposiciones ilegales en la extracción.** Son los extremos del tramo de VGND sobre la macro, que cruza la franja del borde marcada como bloqueo de met4 en el LEF para llegar a la columna `vssd1`. Es un aviso de la vista abstracta: el LVS pasa y el DRC sobre el GDS no marca nada fuera de la macro. Se deja como aviso con `ERROR_ON_ILLEGAL_OVERLAPS: false`.

### 9.4 Layout

Render del GDS que genera Tiny Tapeout:

![Layout de femto_UN V3 (4×2 tiles)](post_layout/gds_render.png)

Mapa del layout (`tinytapeout/mapa_layout.py`, a partir del DEF final): cada punto es una celda de lógica y el rectángulo rayado es la memoria OpenRAM.

![Espacio que ocupa la memoria OpenRAM en el bloque](post_layout/mapa_memoria.svg)

La memoria ocupa el 28,4 % del bloque de 4×2 tiles. La lógica queda a su izquierda y en los canales de arriba y de abajo, donde están sus pines.

### 9.5 Resultados

<!-- inicio resultados_tt -->
| Resultado | V2 | V3 |
|---|---|---|
| Área del bloque (4×2 tiles) | 154 113 µm² | 154 113 µm² |
| Área de celdas | 106 774 µm² | 84 818 µm² |
|   de ellas, macros (OpenRAM) | 0 µm² | 43 828 µm² |
| Ocupación del bloque (celdas / bloque) | 69,3 % | 55,0 % |
| Utilización del núcleo (resumen de TT) | 60,8 % | 40,5 % |
| Celdas (sin relleno ni tap) | 9 933 | 4 335 |
| Flip-flops / latches | 1 537 / 0 | 516 / 0 |
| Cable ruteado | 406 mm | 177 mm |
| DRC ruteo / Magic | 0 / 0 | 0 / 667512 |
| LVS | 0 errores | 0 errores |
| Diodos de antena | 145 | 54 |
| Redes con aviso de antena | 30 (39 pines) | 11 (11 pines) |
| Violaciones de hold (todas las esquinas) | 0 | 0 |
| Reloj máximo en la peor esquina | ≈ 36,4 MHz | ≈ 36,4 MHz |

Tiempos con el reloj de 25 ns (40 MHz) que fija el flujo:

| Esquina | Setup (peor holgura) | Hold (peor holgura) | Violaciones de setup |
|---|---|---|---|
| tt, 25 °C, 1,80 V | +4,75 ns | +0,30 ns | 0 |
| ff, −40 °C, 1,95 V | +6,12 ns | +0,11 ns | 0 |
| ss, 100 °C, 1,60 V | −2,09 ns | +0,85 ns | 105 |
<!-- fin resultados_tt -->

- **Área después del layout:** la V3 ocupa 84 818 µm² (40 990 µm² de celdas estándar + 43 828 µm² de la macro), un 20,6 % menos que los 106 774 µm² de la V2. El ahorro es mayor que en la síntesis (7,7 %) porque con los 1 024 flip-flops y sus multiplexores también desaparecen los buffers que el layout les agregaba (árbol de reloj, tiempos de hold): las celdas bajan de 9 933 a 4 335 y el cable de 406 a 177 mm.
- **Los 667 512 errores de Magic** son los de la sección 9.3: todos dentro de la memoria, 0 en la lógica.
- **Antenas:** quedan 11 redes con aviso, menos que en la V2; en Tiny Tapeout son avisos. La macro no trae información de antena en sus pines (OpenRAM no la genera), así que esa revisión no cubre las entradas de la memoria.
- **Tiempos:** como en la V1 y la V2, solo hay violaciones de setup en la esquina lenta (ss, 100 °C) con el reloj de 40 MHz del flujo; el diseño cumple en todas las esquinas hasta unos 36 MHz, por encima de los 25 MHz de la simulación. No hay violaciones de hold. Quedan avisos de *max slew* y *max cap*, como en las versiones anteriores.

### 9.6 Simulación post-layout

```bash
cd v3_spi_unico_openram_irq/sim
make post_layout              # hasta el saludo
make post_layout GL_ARGS=     # saludo + cuatro interrupciones
```

Simula `post_layout/tt_um_femto.v`, la netlist final de LibreLane con pines de alimentación en cada celda (`-DUSE_POWER_PINS -DFUNCTIONAL -DUNIT_DELAY=#1`). La macro es una instancia de `sky130_sram_32x32` con `vccd1`/`vssd1` conectados a VPWR/VGND, y la simula el mismo modelo de la RTL. El testbench, los modelos de memoria y el programa son los de la simulación funcional.

![Simulación post-layout completa (0 a 14 ms)](img/post_layout_completa.png)

La salida es la misma que en la RTL: `femto_UN FPGA` hacia los 2,5 ms, "Hello World" escrito y leído de la RAM SPI hacia los 5 ms, "Esperando IRQ..." y las cuatro interrupciones entre unos 9,2 y 13,2 ms. `ram_cs_n` solo se activa durante el saludo (la frase en la RAM) y el LED cambia con cada interrupción; como en la V2, el primer `putc` de la siguiente rutina lo vuelve a 0, porque el LED es el bit 2 del registro de control de la UART. La prueba cocotb de Tiny Tapeout (`tinytapeout/test`, saludo, RAM y cuatro IRQ) pasa en el RTL y en la netlist post-layout.

Esta simulación comprueba el funcionamiento lógico del layout con un retardo fijo de 1 ns por celda; los retardos reales se revisan en el análisis de tiempos de LibreLane.

## 10. Limitaciones

- `rtl/sky130_sram_32x32.v` es un modelo escrito con los puertos y tiempos del que genera OpenRAM. El que entrega OpenRAM está en `macros/sky130_sram_32x32.v` y se puede usar en su lugar.
- El interior de la macro no tiene verificación propia: OpenRAM se corre sin su DRC/LVS, LibreLane la trata como caja negra en el LVS y Magic marca errores dentro de ella por las reglas especiales de la SRAM (sección 9.3). Su `.lib` usa el modelo analítico de tiempos de OpenRAM, no una caracterización con SPICE.
- La macro no trae información de antena en sus pines, así que esa revisión no cubre sus entradas.
- No hay prueba en FPGA: la macro es de sky130. En una FPGA, el banco se haría con su BRAM.
- Sigue la limitación de la V2: `sb` y `sh` no están soportados en la RAM SPI.
