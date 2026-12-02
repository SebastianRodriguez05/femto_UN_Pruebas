// Modelo de simulación de la macro OpenRAM sky130_sram_32x32 (1 puerto lectura/escritura).
// 32 palabras de 33 bits (32 de dato + 1 columna de repuesto). Mismos puertos y tiempos
// que el modelo que genera OpenRAM:
//   - en el flanco de subida de clk0 se registran csb0, web0, spare_wen0, addr0 y din0;
//   - 1 ns después dout0 pasa a X (el dato anterior deja de ser válido);
//   - en el flanco de bajada se escribe (csb0 = 0, web0 = 0) o se lee (csb0 = 0, web0 = 1);
//     el dato leído aparece DELAY ns después y se toma en el siguiente flanco de subida.
// Si se tiene el .v que genera OpenRAM, se puede usar en su lugar (VERBOSE = 0).
// Solo simulación: para la síntesis se usa sky130_sram_32x32_bb.v (caja negra).
`timescale 1ns/1ps
module sky130_sram_32x32 (
`ifdef USE_POWER_PINS
    inout vccd1,
    inout vssd1,
`endif
    input         clk0,
    input         csb0,        // chip select, activo en bajo
    input         web0,        // 0 = escribir, 1 = leer
    input         spare_wen0,  // escritura de la columna de repuesto (bit 32)
    input  [4:0]  addr0,
    input  [32:0] din0,
    output reg [32:0] dout0
);
  parameter DELAY  = 3;
  parameter T_HOLD = 1;

  reg        csb0_reg, web0_reg, spare_wen0_reg;
  reg [4:0]  addr0_reg;
  reg [32:0] din0_reg;
  reg [32:0] mem [0:31];

  always @(posedge clk0) begin
    csb0_reg       = csb0;
    web0_reg       = web0;
    spare_wen0_reg = spare_wen0;
    addr0_reg      = addr0;
    din0_reg       = din0;
    #(T_HOLD) dout0 = 33'bx;
  end

  always @(negedge clk0) begin : escritura
    if (!csb0_reg && !web0_reg) begin
      mem[addr0_reg][31:0] = din0_reg[31:0];
      if (spare_wen0_reg) mem[addr0_reg][32] = din0_reg[32];
    end
  end

  always @(negedge clk0) begin : lectura
    if (!csb0_reg && web0_reg)
      dout0 <= #(DELAY) mem[addr0_reg];
  end
endmodule
