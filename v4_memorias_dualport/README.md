# V4 — Pila y RAM en OpenRAM, banco de registros de dos puertos

La V4 es la última versión. Parte de la [V3](../v3_spi_unico_openram_irq/) y lleva al chip las memorias de datos. Corresponde a las tareas 3 a 5 del proyecto:

| Tarea | Cómo se hace en la V4 |
|---|---|
| 3. Instanciar una memoria OpenRAM como **pila** | Macro `sky130_sram_32x32` (instancia `stack`) en `0x0001_0000`, seleccionada con `cs[6]` |
| 4. Instanciar una memoria RAM para **variables** | Macro `sky130_sram_32x32` (instancia `sram`) en `0x0041_0000`, seleccionada con `cs[4]` |
| 5. Banco de registros **dual-port** | Macro OpenRAM de dos puertos (`sky130_sram_32x32_1rw1r`): lee rs1 y rs2 en el mismo ciclo |

La RAM SPI externa (FM25V02) sale del mapa de memoria: el bus SPI queda solo para la flash del programa. La UART y las interrupciones son las de la V2.

**Resultado:** el programa `hello_v4.S` da la misma salida que en la V2 y la V3 (`femto_UN FPGA`, `Hello World`, `Esperando IRQ...` e `IRQ 1` a `IRQ 4`). La diferencia es que ahora guarda `ra` y los registros en la pila, y la frase, el contador de interrupciones y el LED en la RAM de variables, las dos en OpenRAM.

## 1. Arquitectura

![Diagrama de bloques de femto_UN V4](img/diagrama_bloques_v4.png)

Fuente editable: [`img/diagrama_bloques_v4.svg`](img/diagrama_bloques_v4.svg).

### 1.1 Mapa de memoria y decodificador

| Dirección | `cs` | Periférico | Tamaño |
|---|---|---|---|
| `0x0000_xxxx` | `cs[0]` | Flash SPI (programa y textos) | 4 KB en el modelo |
| `0x0001_xxxx` | `cs[6]` | **Pila**, OpenRAM | 128 B (32 palabras) |
| `0x0040_xxxx` | `cs[5]` | UART | — |
| `0x0041_xxxx` | `cs[4]` | **RAM de variables**, OpenRAM | 128 B (32 palabras) |

```verilog
  reg [6:0] cs;  // CHIP-SELECT
  always @*
  begin
      case (mem_address[31:16])           // direcciones - chip_select
        16'h0000: cs = 7'b0000001;        // SPI-FLASH
        16'h0040: cs = 7'b0100000;        // UART
        16'h0041: cs = 7'b0010000;        // RAM (OpenRAM)
        16'h0001: cs = 7'b1000000;        // pila (OpenRAM)
        default:  cs = 7'b0000001;
      endcase
  end
  // ============== MUX: lecturas del RV32 ==============
  always @*
  begin
      case (cs)
        7'b1000000: mem_rdata = stack_dout;
        7'b0100000: mem_rdata = uart_dout;
        7'b0010000: mem_rdata = ram_dout;
        7'b0000001: mem_rdata = flash_rdata;
        default:    mem_rdata = 32'h00000000;
      endcase
  end
```

### 1.2 Pila y RAM de variables: dos macros `sky130_sram_32x32`

Son la misma macro de la V3, de un puerto de lectura/escritura, de 32 × 33 bits. Cada una se conecta directamente al bus de datos del CPU:

```verilog
   sky130_sram_32x32 stack (
      .clk0       (clk),
      .csb0       (~(cs[6] & (rd | wr))),
      .web0       (~(cs[6] & wr)),
      .spare_wen0 (1'b0),
      .addr0      (mem_address[6:2]),
      .din0       ({1'b0, mem_wdata}),
      .dout0      (stack_dout_w)
   );

   sky130_sram_32x32 sram (
      .clk0       (clk),
      .csb0       (~(cs[4] & (rd | wr))),
      .web0       (~(cs[4] & wr)),
      .spare_wen0 (1'b0),
      .addr0      (mem_address[6:2]),
      .din0       ({1'b0, mem_wdata}),
      .dout0      (ram_dout_w)
   );
```

Hay cuatro detalles que difieren de una conexión directa como `.csb0(cs[6])`:

- **`csb0` y `web0` son activas en bajo.** `cs[6]` vale 1 cuando se elige la pila, así que va negado. La macro se activa solo cuando el CPU realmente lee o escribe (`rd | wr`), y escribe cuando además hay `wr`.
- **La dirección es de palabra.** La macro tiene 32 palabras (`addr0[4:0]`), así que recibe `mem_address[6:2]`. Los bits `[1:0]` eligen el byte dentro de la palabra, y eso lo hace el núcleo al leer (`lb`, `lbu`, `lh`).
- **El bus de datos es de 33 bits** por la columna de repuesto: `din0 = {1'b0, mem_wdata}` y se usan los bits `[31:0]` de `dout0`.
- **Tiempo de lectura.** El núcleo pide el dato en `EXECUTE` (`mem_rstrb`) y lo toma al final de `WAIT_ALU_OR_MEM`, un ciclo después: justo lo que tarda la macro. Por eso no hace falta una señal de ocupado para estas memorias. Las escrituras (`sw`) duran un ciclo, igual que el pulso `wr`.

### 1.3 Banco de registros de dos puertos

En la V3, con un solo puerto, rs1 y rs2 se leían en dos ciclos seguidos. En la V4 la macro tiene dos puertos, la configuración `num_rw_ports = 1, num_r_ports = 1` de OpenRAM: el puerto 0 escribe rd o lee rs2, y el puerto 1 lee rs1. Las dos lecturas ocurren en el mismo ciclo.

```verilog
  sky130_sram_32x32_1rw1r regfile_sram (
    // Puerto 0: escribe rd o lee rs2
    .clk0       (clk),
    .csb0       (~(leer | escribir)),
    .web0       (~escribir),
    .spare_wen0 (1'b0),
    .addr0      (escribir ? rd_id : rs2_id),
    .din0       ({1'b0, din}),
    .dout0      (rf_dout0_w),
    // Puerto 1: lee rs1
    .clk1       (clk),
    .csb1       (~leer),
    .addr1      (rs1_id),
    .dout1      (rf_dout1_w)
  );
```

En el núcleo queda un solo estado extra (`READ_DONE`), en lugar de los dos de la V3:

```verilog
WAIT_INSTR: if (!mem_rbusy) begin
   instr <= mem_rdata[31:2];
   state <= READ_DONE;         // la SRAM ya está leyendo rs1 y rs2
end
READ_DONE: begin
   rs1   <= rf_rs1;
   rs2   <= rf_rs2;
   state <= EXECUTE;
end
```

| Versión | Banco de registros | Ciclos extra por instrucción |
|---|---|---|
| V2 | 1 024 flip-flops | 0 |
| V3 | OpenRAM, 1 puerto | 2 (rs1 y luego rs2) |
| V4 | OpenRAM, 2 puertos | 1 (rs1 y rs2 juntos) |

## 2. Programa `hello_v4.S`

Da la misma salida que `hello_irq.S`, pero usa las dos memorias nuevas:

| Memoria | Qué guarda |
|---|---|
| Pila (`sp` = `0x0001_0080`, crece hacia abajo) | `puts` guarda `ra` (porque llama a `putc`) y la rutina de interrupción guarda `ra`, `t0`, `a0` y `a1` |
| RAM de variables (`0x0041_0000`) | `contador_irq` (`+0x00`), `led` (`+0x04`) y la frase "Hello World " (`+0x10`) |

```asm
rutina_irq:
    addi  sp, sp, -16       # guarda en la pila lo que usa
    sw    ra, 0(sp)
    sw    t0, 4(sp)
    sw    a0, 8(sp)
    sw    a1, 12(sp)
    lw    t0, 0(s1)         # contador_irq = (contador_irq + 1) mod 10
    ...
    lw    a1, 12(sp)        # recupera los registros
    lw    a0, 8(sp)
    lw    t0, 4(sp)
    lw    ra, 0(sp)
    addi  sp, sp, 16
    mret
```

| Dirección | Qué hay |
|---|---|
| `0x00`–`0x80` | Inicio: `sp`, `mtvec` = `0x88`, saludo, frase en la RAM de variables, `MIE` = 1 |
| `0x84` | `bucle: j bucle` |
| `0x88` | Rutina de atención (usa la pila) |
| `0x10C`, `0x138` | `puts` (usa la pila) y `putc` |
| `0x158` | Textos |

En el peor caso (una IRQ mientras la rutina llama a `puts`), la pila baja hasta `0x0001_006C`: 20 de los 128 bytes.

## 3. Cambios respecto a la V3

| Archivo | Cambio |
|---|---|
| `rtl/femto.v` | Decodificador y multiplexor nuevos; instancias `stack` y `sram`; el bus SPI queda solo para la flash |
| `rtl/regfile_dualport.v` (nuevo, reemplaza a `regfile_openram.v`) | Banco sobre la macro de dos puertos, `x0` = 0 |
| `rtl/sky130_sram_32x32_1rw1r.v` y `_bb.v` (nuevos) | Modelo de simulación y caja negra de la macro de dos puertos |
| `rtl/femtorv32_quark_un_irq.v` | Lee rs1 y rs2 en el mismo ciclo: queda un solo estado extra (`READ_DONE`) |
| `firmware/hello_v4.S` (nuevo) | Usa la pila y la RAM de variables |
| `sim/` | Sin el modelo de la RAM SPI; vista `tt_um_femto_v4.gtkw` con la pila, las variables y el banco; cocotb revisa las variables en OpenRAM |
| `sintesis/synth.ys` | Lee las dos cajas negras |
| `macros/` (nuevo) | Configuración de OpenRAM de las dos macros y script que las genera |
| `tinytapeout/` (nuevo) | Flujo de Tiny Tapeout con las tres macros (sección 8) |

## 4. Cómo correrla

```bash
cd v4_memorias_dualport/sim
export PATH=~/iverilog12/bin:$PATH
```

| Comando | Qué hace |
|---|---|
| `make sim` | Simulación funcional (saludo + 4 interrupciones) y vista de GTKWave |
| `make cocotb` | Saludo y frase en la RAM de variables; interrupciones, contador = 4 y LED = 0 |
| `make synth` | Síntesis con Yosys y área (celdas + macros) |
| `make area` | Área de celdas + las tres macros (tamaños de los LEF de OpenRAM) |
| `make post_sintesis` | Netlist + modelos de las macros, hasta el saludo (`GL_ARGS=` para correr también las IRQ) |
| `make post_layout` | Netlist de LibreLane (`post_layout/tt_um_femto.v`) + modelos de las macros (sección 8.6) |
| `make firmware` | Ensambla `firmware/hello_v4.S` |

## 5. Simulación funcional

![Salida de make sim en la terminal](img/sim_terminal.png)

| Línea | V2 | V4 |
|---|---|---|
| `femto_UN FPGA` | 2,515 ms | 2,555 ms |
| `Hello World` | 5,005 ms | 4,959 ms |
| `Esperando IRQ...` | 7,815 ms | 7,778 ms |

"Hello World" sale antes que en la V2 aunque cada instrucción tiene un ciclo extra: escribir y leer la frase en la RAM OpenRAM toma un ciclo, y en la RAM SPI tomaba cientos.

**Rutina de interrupción más larga.** La rutina ahora guarda cuatro registros en la pila al entrar y los recupera al salir, unas 12 instrucciones más (≈ 3 200 ciclos). Una IRQ que llega mientras tanto queda pendiente, y solo cabe una pendiente: si llegan dos pulsos durante ese final, se atienden como una sola interrupción. Por eso el testbench espera 400 µs después de cada línea antes del siguiente pulso; con 40 µs, como en la V2, el par de pulsos final caía dentro de la rutina anterior y solo salía `IRQ 3`.

La vista `sim/tt_um_femto_v4.gtkw` tiene un grupo para cada memoria nueva:
- **RAM de variables:** `csb0`, `web0`, `addr0` y las palabras `contador_irq`, `led` y la frase.
- **Pila:** `csb0`, `web0`, `addr0`, `sp` y las palabras de `0x7C` a `0x6C`.
- **Banco de dos puertos:** `csb0`, `web0`, `csb1`, las dos direcciones, las dos salidas, `rs1`, `rs2` y el estado del núcleo.

![Simulación completa](img/sim_completa.png)

**Saludo y frase en la RAM de variables.** `mtvec` vale `0x88`. La frase queda en las palabras 4 a 6 de la RAM (`6C6C6548`, `6F57206F`, `20646C72`) y se lee de ahí con `lbu`: la RAM de variables solo se activa (`csb0` = 0) en esas escrituras y lecturas.

![Saludo](img/sim_saludo.png)

![Frase en la RAM de variables](img/sim_variables.png)

**Pila.** Cuando el programa llama a `puts`, `sp` baja a `0x0001_007C` y la palabra `0x7C` de la pila guarda `ra` (`0x6C` en la primera llamada, `0x7C` en la segunda); al volver, `sp` regresa a `0x0001_0080`. La pila solo se activa en esos `sw` y `lw`.

![Pila y RAM de variables](img/sim_memorias.png)

**Banco de dos puertos.** En cada instrucción, `csb0` y `csb1` bajan juntos (rs2 por el puerto 0 y rs1 por el puerto 1), y `csb0` vuelve a bajar con `web0` = 0 para escribir rd. `x1` (`ra`), `x8` (`s0` = `0x0040_0000`) y `x9` (`s1` = `0x0041_0000`) se ven como palabras de la macro.

![Banco de registros de dos puertos](img/sim_banco.png)

**Interrupciones.** Con el primer pulso, `mepc` guarda `0x84` (el bucle) y el PC salta a `0x88`. Con IRQ en 1 durante 300 µs hay una sola interrupción y el LED cambia.

![Primera interrupción](img/sim_irq.png)

![IRQ larga](img/sim_irq_largo.png)

## 6. Pruebas con cocotb

![Proceso de las pruebas con cocotb](img/cocotb_v4.png)

| Prueba | Qué verifica | Resultado |
|---|---|---|
| `saludo_flash_y_ram` | Las tres líneas del saludo y la frase en `sram.mem[4..6]` (`6C6C6548`, `6F57206F`, `20646C72`) | PASS (7,78 ms simulados) |
| `interrupciones` | `IRQ 1` a `IRQ 4` con el LED como en la V2; al final, `contador_irq` = 4 y `led` = 0 en la RAM de variables | PASS (14,16 ms simulados) |

Las dos pruebas tardan unos 38 s en total. Las palabras de las macros tienen 33 bits y el bit 32 (columna de repuesto) nunca se escribe, así que la prueba compara solo los 32 bits bajos.

![Resultado de cocotb](img/cocotb_resultado.png)

## 7. Síntesis, área y post-síntesis

`make synth` sintetiza las celdas estándar y `make area` suma las macros:

| | V2 | V3 | V4 |
|---|---|---|---|
| Celdas estándar | 87 040 µm² | 36 535 µm² | 34 664 µm² |
| Macros OpenRAM | — | 43 829 µm² (banco) | 87 658 µm² (pila y RAM) + 75 190 µm² (banco de 2 puertos) |
| **Total** | **87 040 µm²** | **80 364 µm²** | **197 512 µm²** |
| Memoria de datos | RAM SPI externa | RAM SPI externa | 256 B dentro del chip |

- Las celdas estándar bajan 1 871 µm² frente a la V3: sale la lógica de escritura de la RAM SPI (WREN, GAP y el registro del dato), y el núcleo tiene un estado menos.
- Las dos macros de datos suman 87 658 µm²: llevar la memoria de datos dentro del chip cuesta más que todo el procesador de la V2. A cambio, ya no hace falta la FM25V02 externa, los accesos a datos toman un ciclo y no cientos, y se liberan los pines de su bus.
- El banco de dos puertos, generado con OpenRAM (sección 8.1), mide 373,15 × 201,5 µm = 75 190 µm² (ya lo suma `make area`): un 72 % más que la macro de un puerto de la V3 (43 829 µm²), por el segundo juego de decodificador, amplificadores de lectura y líneas de bit.

![Área](img/area_terminal.png)

![Simulación post-síntesis](img/post_sintesis_ondas.png)

## 8. Flujo de Tiny Tapeout y simulación post-layout

La V4 pasa por el mismo flujo de Tiny Tapeout que la [V3](../v3_spi_unico_openram_irq/README.md#9-flujo-de-tiny-tapeout-y-simulación-post-layout): pruebas del RTL, GDS con LibreLane (tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker, PDK sky130A), resúmenes, imagen del layout y pruebas sobre la netlist post-layout, todo en el computador local. La diferencia es que ahora hay tres macros OpenRAM en el bloque: la pila, la RAM de variables y el banco de registros de dos puertos.

### 8.1 Generar las macros con OpenRAM

La carpeta [`macros/`](macros/) tiene la configuración de las dos macros y el script que las genera:

| Macro | Configuración | Uso | Tamaño (LEF) |
|---|---|---|---|
| `sky130_sram_32x32` | `sky130_sram_32x32_cfg.py`: 32 × 32 bits, un puerto (1RW) | Pila y RAM de variables (dos instancias) | 287,32 × 152,54 µm |
| `sky130_sram_32x32_1rw1r` | `sky130_sram_32x32_1rw1r_cfg.py`: 32 × 32 bits, un puerto de lectura y escritura y uno de solo lectura (`num_r_ports = 1`) | Banco de registros | 373,15 × 201,5 µm |

```bash
cd v4_memorias_dualport/macros
./generar_macro.sh instalar   # una sola vez (si ya se hizo para la V3, no repite nada)
./generar_macro.sh generar    # deja aquí el .gds, .lef, .lib, .v, .sp y .html de las dos macros
```

Las dos usan la misma configuración que la V3 (sin Nix, sin el DRC/LVS propio de OpenRAM, una columna de repuesto y anillo de alimentación). Los anillos tienen la misma forma: columna met4 de `vccd1` en x = 0–1,74 µm y de `vssd1` en x = 3,48–5,22 µm desde la esquina izquierda. En la macro de dos puertos, las direcciones del puerto 0 entran por la izquierda y las del puerto 1 por la derecha (met3); `clk1` y `dout1` están arriba, y `din0`, `dout0` y `clk0` abajo.

### 8.2 Cómo correrlo

```bash
cd v4_memorias_dualport/tinytapeout
./flujo_tt.sh instalar   # una sola vez
./flujo_tt.sh pdn        # prueba rápida: LibreLane solo hasta la red de alimentación
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Los pasos son los de la V3 (`pdn`, `continuar <Paso>`, `terminar`), descritos en [`tinytapeout/README.md`](tinytapeout/README.md). `copiar` deja en `post_layout/` la netlist, `resumen.md`, `metrics.csv`, `gds_render.png` y `mapa_memoria.svg`, y escribe las tablas de resultados en este README.

### 8.3 Problemas que aparecieron y cómo se resolvieron

**1. Las tres macros no caben en 4×2 tiles.** Las tres suman 162 845 µm², más que el bloque de 4×2 tiles (154 113 µm²). El proyecto usa **4×4 tiles** (682,64 × 511,36 µm = 349 075 µm²).

**2. Red de alimentación para varias macros.** Es la de la V3 ([sección 9.3](../v3_spi_unico_openram_irq/README.md#93-problemas-que-aparecieron-y-cómo-se-resolvieron)) generalizada a tres macros en [`tinytapeout/pdn_cfg.tcl`](tinytapeout/pdn_cfg.tcl):

- Las franjas met4 siguen siendo de 1,6 µm con 1,88 µm de separación (3,48 µm entre `vccd1` y `vssd1`). El paso baja a 40,94 µm (89 sitios de 0,46 µm) y las esquinas izquierdas de las tres macros se colocan sobre esa rejilla (x = 40,02, 244,72 y 367,54 µm, separadas por múltiplos de 40,94 µm). El desfase se calcula con la macro de más a la izquierda, y el script imprime para cada macro si sus columnas quedan alineadas.
- Sobre cada macro se dibujan los tramos met4 de VPWR y VGND encima de sus columnas izquierdas (y de la derecha de `vccd1` cuando cae en la rejilla). Con eso basta: el anillo de OpenRAM reparte la alimentación por toda la macro.
- `PDN_MACRO_CONNECTIONS` conecta las tres instancias; los nombres llevan los puntos escapados (`femto0\.stack`), porque la netlist aplanada conserva la jerarquía en el nombre.

**3. Cortos en el ruteo junto a las macros.** El ruteo detallado no bajaba de varias decenas de violaciones (cortos y separación en met4), y el LVS daba cientos de errores. La causa: los extremos de las franjas de alimentación y los pines VPWR/VGND del bloque terminaban justo en los bordes de las macros, donde están sus pines de señal en met4. Se resolvió con dos cambios:

- `pdn_cfg.tcl` recorta 5 µm los extremos de las franjas que llegan a un borde de macro y rehace los pines VPWR/VGND recortados; al final comprueba que ninguna forma de alimentación toque los bordes (`OK: ninguna franja ni pin VPWR/VGND toca los bordes de las macros`).
- Las macros se reorganizaron para que todos sus pines de señal den a una franja central de lógica: la pila y la RAM de variables abajo, volteadas (`FS`), con los pines de datos hacia arriba, y el banco arriba (`N`), con sus pines de datos hacia abajo. La lógica queda en la franja de unos 95 µm entre ellas y en los canales alrededor.

Con eso el ruteo llegó a 0 violaciones y el LVS a 0 errores.

**4. Avisos de Magic, como en la V3.** Siguen los tres ajustes de la V3 (`MAGIC_CAPTURE_ERRORS`, `ERROR_ON_MAGIC_DRC` y `ERROR_ON_ILLEGAL_OVERLAPS` en `false`):

- El DRC de Magic marca 1 714 957 errores, **todos dentro de las macros y 0 fuera** (`revisar_drc.py`), y ninguno de met4: son las reglas especiales de las celdas de bits de la SRAM (li, licon, difusión y subceldas superpuestas).
- Las 11 superposiciones ilegales de la extracción están en los extremos de los tramos de VGND, entre 0,62 y 2,88 µm del borde inferior o superior de cada macro, sobre la columna `vssd1`. El LEF de OpenRAM marca toda esa franja como bloqueo de met4, pero en el GDS real de las dos macros no hay met4 en esa zona: la columna `vssd1` empieza en y = 3,48 µm. El tramo pasa por espacio vacío y no hay corto, lo que coincide con el LVS en 0. No se pueden evitar: el tramo tiene que cruzar esa franja para llegar a la columna, met5 no está permitido y met3 lo ocupan las filas del anillo.

**5. La prueba post-layout no veía la RAM de variables.** En la netlist aplanada, la instancia queda con el nombre extendido de Verilog `\femto0.sram ` (con barra invertida y un espacio al final), y cocotb no lo resuelve. El testbench de Tiny Tapeout (`tinytapeout/test/tb.v`) saca las palabras 0, 1 y 4 a 6 de la macro a las señales `ram_0` … `ram_6`, con el nombre extendido en la netlist y la ruta normal en el RTL, y `test.py` las revisa igual en los dos casos.

### 8.4 Layout

Render del GDS que genera Tiny Tapeout:

![Layout de femto_UN V4 (4×4 tiles)](post_layout/gds_render.png)

Mapa del layout (`tinytapeout/mapa_layout.py`, a partir del DEF final): cada punto es una celda de lógica y los rectángulos rayados son las tres memorias.

![Espacio que ocupan las memorias OpenRAM en el bloque](post_layout/mapa_memoria.svg)

Las tres memorias ocupan el 46,6 % del bloque de 4×4 tiles: la pila y la RAM de variables abajo, el banco de registros arriba, y las 4 145 celdas de lógica en la franja central y en los canales donde están los pines.

### 8.5 Resultados

<!-- inicio resultados_tt -->
| Resultado | V3 | V4 |
|---|---|---|
| Área del bloque | 154 113 µm² | 349 075 µm² |
| Área de celdas | 84 818 µm² | 204 110 µm² |
|   de ellas, macros (OpenRAM) | 43 828 µm² | 162 845 µm² |
| Ocupación del bloque (celdas / bloque) | 55,0 % | 58,5 % |
| Utilización del núcleo (resumen de TT) | 40,5 % | 24,8 % |
| Celdas (sin relleno ni tap) | 4 335 | 4 436 |
| Flip-flops / latches | 516 / 0 | 478 / 0 |
| Cable ruteado | 177 mm | 289 mm |
| DRC ruteo / Magic | 0 / 667512 | 0 / 1714957 |
| LVS | 0 errores | 0 errores |
| Diodos de antena | 54 | 291 |
| Redes con aviso de antena | 11 (11 pines) | 38 (43 pines) |
| Violaciones de hold (todas las esquinas) | 0 | 0 |
| Reloj máximo en la peor esquina | ≈ 36,4 MHz | ≈ 36,8 MHz |

Tiempos con el reloj de 25 ns (40 MHz) que fija el flujo:

| Esquina | Setup (peor holgura) | Hold (peor holgura) | Violaciones de setup |
|---|---|---|---|
| tt, 25 °C, 1,80 V | +4,92 ns | +0,27 ns | 0 |
| ff, −40 °C, 1,95 V | +6,13 ns | +0,09 ns | 0 |
| ss, 100 °C, 1,60 V | −1,84 ns | +0,80 ns | 80 |
<!-- fin resultados_tt -->

- **Área:** las celdas ocupan 204 110 µm², de los cuales 162 845 µm² son las tres macros (80 %) y 41 265 µm² las celdas estándar, casi lo mismo que en la V3 (40 990 µm²). Las celdas estándar no crecen porque la lógica que sale (escritura de la RAM SPI, un estado del núcleo) compensa los decodificadores de las memorias nuevas.
- **Utilización:** baja a 24,8 % porque el bloque de 4×4 tiles es más del doble que el de 4×2 y la lógica casi no cambia; el espacio libre es el que dejan los canales alrededor de las macros.
- **Cable y antenas:** el cable sube de 177 a 289 mm y los diodos de antena de 54 a 291, por las conexiones largas entre el núcleo y las tres memorias. Quedan 38 redes con aviso de antena, que en Tiny Tapeout son avisos; las macros no traen información de antena en sus pines, así que esa revisión no cubre sus entradas.
- **Errores de Magic:** son los de la sección 8.3, todos dentro de las memorias.
- **Tiempos:** como en las versiones anteriores, solo hay violaciones de setup en la esquina lenta (ss, 100 °C) con el reloj de 40 MHz del flujo; el diseño cumple en todas las esquinas hasta unos 36,8 MHz, por encima de los 25 MHz de la simulación. No hay violaciones de hold.

### 8.6 Simulación post-layout

```bash
cd v4_memorias_dualport/sim
make post_layout              # hasta el saludo
make post_layout GL_ARGS=     # saludo + cuatro interrupciones
```

Simula `post_layout/tt_um_femto.v`, la netlist final de LibreLane con pines de alimentación en cada celda (`-DUSE_POWER_PINS -DFUNCTIONAL -DUNIT_DELAY=#1`). Las tres macros son instancias de `sky130_sram_32x32` y `sky130_sram_32x32_1rw1r` con `vccd1`/`vssd1` conectados a VPWR/VGND, y las simulan los mismos modelos de la RTL.

![Simulación post-layout completa (0 a 14 ms)](img/post_layout_completa.png)

La salida es la misma que en la RTL: `femto_UN FPGA` hacia los 2,55 ms, "Hello World" hacia los 4,96 ms, "Esperando IRQ..." hacia los 7,78 ms y las cuatro interrupciones entre unos 9,2 y 14 ms. `ram_cs_n` queda en 1 toda la simulación, porque la V4 ya no tiene RAM SPI: la frase, el contador y el LED se guardan en la RAM de variables dentro del chip. El LED cambia con cada interrupción y vuelve a 0 con el primer `putc` de la siguiente, como en la V2.

![Inicio de la simulación post-layout: lectura de la flash](img/post_layout_inicio.png)

Al soltar el reset, el núcleo lee el programa de la flash por el bus SPI (`flash_cs_n` baja en cada lectura) y la RAM SPI nunca se selecciona.

La prueba cocotb de Tiny Tapeout (`tinytapeout/test`) pasa en el RTL y en la netlist post-layout: revisa las líneas de la UART, la frase en las palabras 4 a 6 de la RAM de variables y, al final, `contador_irq` = 4 y `led` = 0 (salida de `gl_test`: `femto_UN FPGA` a 2,55 ms, `Hello World` a 4,96 ms, `IRQ 4` a 13,96 ms; PASS).

Esta simulación comprueba el funcionamiento lógico del layout con un retardo fijo de 1 ns por celda; los retardos reales se revisan en el análisis de tiempos de LibreLane.

## 9. Limitaciones

- **Modelos de las macros:** `rtl/sky130_sram_32x32.v` y `rtl/sky130_sram_32x32_1rw1r.v` son modelos escritos con los puertos y tiempos de OpenRAM. Los que entrega OpenRAM están en `macros/` y se pueden usar en su lugar.
- **Interior de las macros sin verificación propia:** OpenRAM se corre sin su DRC/LVS, LibreLane trata las macros como cajas negras en el LVS y Magic marca errores dentro de ellas por las reglas especiales de la SRAM (sección 8.3). Sus `.lib` usan el modelo analítico de tiempos de OpenRAM y no traen información de antena.
- **Solo palabras completas en la pila y la RAM:** las macros no tienen máscara de escritura, así que `sb` y `sh` sobrescriben la palabra entera. Las lecturas de byte (`lbu`) sí funcionan. Para escribir bytes, la macro se generaría con `write_size = 8`.
- **Memorias pequeñas:** 128 B de pila y 128 B de variables alcanzan para este programa; un programa más grande necesita macros más grandes.
- **Tiempos:** con el reloj de 40 MHz del flujo hay violaciones de setup en la esquina lenta (ss, 100 °C); el diseño cumple hasta unos 36,8 MHz.
- No hay prueba en FPGA: las macros son de sky130. En una FPGA, las memorias se harían con BRAM.
