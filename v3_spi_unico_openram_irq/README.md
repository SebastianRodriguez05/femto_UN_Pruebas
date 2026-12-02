# V3 — Banco de registros en OpenRAM

La V3 parte de la [V2](../v2_spi_unico_irq/) (bus SPI único e interrupciones) y cambia una sola parte: el **banco de registros de 32 × 32 bits**. En la V1 y la V2 se hacía con 1 024 flip-flops y sus multiplexores de lectura. En la V3 pasa a una **SRAM generada con OpenRAM**, la macro `sky130_sram_32x32`, de un solo puerto de lectura/escritura. El objetivo es medir cuánto espacio ocupa el procesador con la macro.

**Resultado:** el procesador completo pasa de 87 040 µm² (V2) a **80 364 µm²** (36 535 µm² de celdas estándar + 43 829 µm² de la macro), un **7,7 % menos**. El funcionamiento no cambia: la simulación funcional, cocotb (2/2) y la post-síntesis dan la misma salida que la V2, con cada línea entre 18 y 93 µs más tarde por los dos ciclos extra de cada instrucción.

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
`ifdef USE_POWER_PINS
    .vccd1      (vccd1),
    .vssd1      (vssd1),
`endif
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

## 5. Estructura y cómo correrla

```
v3_spi_unico_openram_irq/
├── rtl/        RTL de la V2 + regfile_openram.v, modelo y caja negra de la macro
├── firmware/   hello_irq.S y rvasm.py (los de la V2)
├── sim/        Testbench, modelos de flash y RAM, Makefile, vistas de GTKWave, cocotb
├── sintesis/   synth.ys, librería sky130_fd_sc_hd y synth_stat.txt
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

## 9. Limitaciones

- `rtl/sky130_sram_32x32.v` es un modelo escrito con los puertos y tiempos del que genera OpenRAM. Con el `.v` que entrega OpenRAM para esta macro, se reemplaza directamente.
- El área es de síntesis, sin colocar ni rutear. No se corrió el flujo de Tiny Tapeout con la macro: en el trabajo de área del banco de registros, ese flujo falló al armar la red de alimentación (`PDN-0232`: el anillo de la macro no coincide con las franjas met4 de Tiny Tapeout).
- No hay prueba en FPGA: la macro es de sky130. En una FPGA, el banco se haría con su BRAM.
- Sigue la limitación de la V2: `sb` y `sh` no están soportados en la RAM SPI.
