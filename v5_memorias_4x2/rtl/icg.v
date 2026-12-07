// Puerta de reloj (clock gating): gclk copia los pulsos de clk solo cuando en = 1.
// en se guarda en un latch mientras clk está en 0, así un cambio de en mientras
// clk está en 1 no corta ni recorta el pulso. Es la misma estructura de la celda
// sky130_fd_sc_hd__dlclkp; aquí se escribe con un latch y una AND para que la
// síntesis la arme con celdas comunes.
module icg (
    input  clk,
    input  en,
    output gclk
);
  reg en_bajo;

  // El latch es intencional: Verilator (linter de LibreLane) lo marca como error
  // si no se le avisa. always_latch haría lo mismo, pero es SystemVerilog.
  /* verilator lint_off LATCH */
  always @*
    if (!clk) en_bajo = en;      // latch transparente con clk en 0
  /* verilator lint_on LATCH */

  assign gclk = clk & en_bajo;
endmodule
