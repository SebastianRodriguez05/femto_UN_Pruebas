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
`ifdef USE_POWER_PINS
      .vccd1      (vccd1),
      .vssd1      (vssd1),
`endif
      .clk0       (clk),
      .csb0       (~(cs[6] & (rd | wr))),
      .web0       (~(cs[6] & wr)),
      .spare_wen0 (1'b0),
      .addr0      (mem_address[6:2]),
      .din0       ({1'b0, mem_wdata}),
      .dout0      (stack_dout_w)
   );

   sky130_sram_32x32 sram (
`ifdef USE_POWER_PINS
      .vccd1      (vccd1),
      .vssd1      (vssd1),
`endif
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
`ifdef USE_POWER_PINS
    .vccd1      (vccd1),
    .vssd1      (vssd1),
`endif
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
| `make area DP_AREA=n` | Área con el tamaño de la macro de dos puertos, cuando se genere con OpenRAM |
| `make post_sintesis` | Netlist + modelos de las macros, hasta el saludo (`GL_ARGS=` para correr también las IRQ) |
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
| Macros OpenRAM | — | 43 829 µm² (banco) | 87 658 µm² (pila y RAM) + banco de 2 puertos |
| **Total** | **87 040 µm²** | **80 364 µm²** | **122 322 µm² + banco de 2 puertos** |
| Memoria de datos | RAM SPI externa | RAM SPI externa | 256 B dentro del chip |

- Las celdas estándar bajan 1 871 µm² frente a la V3: sale la lógica de escritura de la RAM SPI (WREN, GAP y el registro del dato), y el núcleo tiene un estado menos.
- Las dos macros de datos suman 87 658 µm²: llevar la memoria de datos dentro del chip cuesta más que todo el procesador de la V2. A cambio, ya no hace falta la FM25V02 externa, los accesos a datos toman un ciclo y no cientos, y se liberan los pines de su bus.
- Falta el área del banco de dos puertos, que se suma con `make area DP_AREA=…` cuando se genere con OpenRAM. Una macro 1RW + 1R ocupa más que la de un puerto, por el segundo juego de decodificador y amplificadores de lectura.

![Área](img/area_terminal.png)

![Simulación post-síntesis](img/post_sintesis_ondas.png)

## 8. Limitaciones

- **Macro de dos puertos:** `sky130_sram_32x32_1rw1r.v` es un modelo con los puertos y tiempos de una SRAM 1RW + 1R de OpenRAM. Para tener su área hay que generarla con OpenRAM (`num_rw_ports = 1`, `num_r_ports = 1`, 32 × 32) y pasar el tamaño de su LEF con `make area DP_AREA=…`.
- **Solo palabras completas en la pila y la RAM:** las macros no tienen máscara de escritura, así que `sb` y `sh` sobrescriben la palabra entera. Las lecturas de byte (`lbu`) sí funcionan. Para escribir bytes, la macro se generaría con `write_size = 8`.
- **Memorias pequeñas:** 128 B de pila y 128 B de variables alcanzan para este programa; un programa más grande necesita macros más grandes.
- No se corrió el flujo de Tiny Tapeout con las macros (en la V3 el PDN de la macro falló), ni hay prueba en FPGA.
