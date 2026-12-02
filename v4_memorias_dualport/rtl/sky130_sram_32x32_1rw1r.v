// Modelo de simulación de una macro OpenRAM de dos puertos, sky130_sram_32x32_1rw1r:
// 32 palabras de 33 bits, puerto 0 de lectura/escritura y puerto 1 solo de lectura.
// Cada puerto tiene los mismos tiempos que sky130_sram_32x32: registra en el flanco de
// subida, lee o escribe en el de bajada y entrega el dato para el siguiente flanco de
// subida. Es la configuración de OpenRAM num_rw_ports = 1, num_r_ports = 1.
// Solo simulación: para la síntesis se usa sky130_sram_32x32_1rw1r_bb.v.
`timescale 1ns/1ps
module sky130_sram_32x32_1rw1r (
`ifdef USE_POWER_PINS
    inout vccd1,
    inout vssd1,
`endif
    // Puerto 0: lectura/escritura
    input         clk0,
    input         csb0,
    input         web0,
    input         spare_wen0,
    input  [4:0]  addr0,
    input  [32:0] din0,
    output reg [32:0] dout0,
    // Puerto 1: solo lectura
    input         clk1,
    input         csb1,
    input  [4:0]  addr1,
    output reg [32:0] dout1
);
  parameter DELAY  = 3;
  parameter T_HOLD = 1;

  reg        csb0_reg, web0_reg, spare_wen0_reg, csb1_reg;
  reg [4:0]  addr0_reg, addr1_reg;
  reg [32:0] din0_reg;
  reg [32:0] mem [0:31];

  always @(posedge clk0) begin
    csb0_reg = csb0;  web0_reg = web0;  spare_wen0_reg = spare_wen0;
    addr0_reg = addr0;  din0_reg = din0;
    #(T_HOLD) dout0 = 33'bx;
  end
  always @(posedge clk1) begin
    csb1_reg = csb1;  addr1_reg = addr1;
    #(T_HOLD) dout1 = 33'bx;
  end

  always @(negedge clk0) begin : escritura0
    if (!csb0_reg && !web0_reg) begin
      mem[addr0_reg][31:0] = din0_reg[31:0];
      if (spare_wen0_reg) mem[addr0_reg][32] = din0_reg[32];
    end
  end
  always @(negedge clk0) begin : lectura0
    if (!csb0_reg && web0_reg) dout0 <= #(DELAY) mem[addr0_reg];
  end
  always @(negedge clk1) begin : lectura1
    if (!csb1_reg) dout1 <= #(DELAY) mem[addr1_reg];
  end
endmodule
