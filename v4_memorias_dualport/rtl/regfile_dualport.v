// Banco de registros de 32 x 32 bits sobre la macro OpenRAM de dos puertos
// sky130_sram_32x32_1rw1r. Lee rs1 (puerto 1) y rs2 (puerto 0) en el mismo ciclo;
// el puerto 0 también escribe rd. Los datos salen en el ciclo siguiente.
// x0 se lee siempre como 0.
module regfile_dualport (
    input         clk,
    input         leer,         // lee rs1 y rs2
    input         escribir,     // escribe din en rd
    input  [4:0]  rs1_id,
    input  [4:0]  rs2_id,
    input  [4:0]  rd_id,
    input  [31:0] din,
    output [31:0] rs1,
    output [31:0] rs2
);
  // La alimentación de la macro (vccd1/vssd1) no se conecta aquí: en el flujo de
  // Tiny Tapeout la conecta LibreLane a VPWR/VGND (PDN_MACRO_CONNECTIONS).

  wire [32:0] rf_dout0_w, rf_dout1_w;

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

  // x0: se recuerda si se leyó la dirección 0 en cada puerto
  reg rs1_es_x0, rs2_es_x0;
  always @(posedge clk)
    if (leer) begin
      rs1_es_x0 <= (rs1_id == 5'd0);
      rs2_es_x0 <= (rs2_id == 5'd0);
    end

  assign rs1 = rs1_es_x0 ? 32'd0 : rf_dout1_w[31:0];
  assign rs2 = rs2_es_x0 ? 32'd0 : rf_dout0_w[31:0];
endmodule
