// Caja negra de la macro OpenRAM sky130_sram_32x32 para la síntesis con Yosys.
// La macro ya viene hecha (GDS/LEF); Yosys solo conecta sus puertos.
(* blackbox *)
module sky130_sram_32x32 (
    input         clk0,
    input         csb0,
    input         web0,
    input         spare_wen0,
    input  [4:0]  addr0,
    input  [32:0] din0,
    output [32:0] dout0
);
endmodule
