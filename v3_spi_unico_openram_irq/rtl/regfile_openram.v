// Banco de registros de 32 x 32 bits sobre la macro OpenRAM sky130_sram_32x32.
// Un solo puerto: en cada ciclo se hace una lectura o una escritura.
//   - en = 1, we = 0: lee addr; el dato sale en dout en el ciclo siguiente.
//   - en = 1, we = 1: escribe din en addr.
// x0 se lee siempre como 0 (la memoria arranca en X y el núcleo nunca escribe x0).
module regfile_openram (
    input         clk,
    input         en,
    input         we,
    input  [4:0]  addr,
    input  [31:0] din,
    output [31:0] dout
);
`ifdef USE_POWER_PINS
  supply1 vccd1;                   // alimentación de la macro (1,8 V)
  supply0 vssd1;
`endif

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
endmodule
