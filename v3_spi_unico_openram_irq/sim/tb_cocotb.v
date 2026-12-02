// Banco de pruebas para cocotb: femto_UN V3 con el bus SPI único.
// cocotb maneja clk, rst_n e irq, y lee txd y led (ver test_femto.py).
`timescale 1ns/1ps
module tb_cocotb (input clk, input rst_n, input irq, output txd, output led);

  wire [7:0] uo;                     // salidas del chip
  wire miso_flash, miso_ram;
  // MISO compartido: la RAM solo maneja la línea con su CS en bajo
  wire miso = !uo[2] ? miso_flash : !uo[3] ? miso_ram : 1'b1;

  tt_um_femto uut (
    .clk(clk), .rst_n(rst_n), .ena(1'b1),
    .ui_in({4'b0, irq, 1'b1, 1'b0, miso}),        // RXD en reposo (1)
    .uo_out(uo), .uio_in(8'h00), .uio_out(), .uio_oe()
  );

  // uo: 0 MOSI, 2 CS flash, 3 CS RAM, 5 SCK, 6 LED, 7 TXD
  spiflash flash (.csb(uo[2]), .clk(uo[5]), .io0(uo[0]), .io1(miso_flash));
  FRAM_SPI ram   (.CSB(uo[3]), .SCK(uo[5]), .SI(uo[0]), .SO(miso_ram),
                  .WPB(1'b1), .VDD(1'b1));

  assign txd = uo[7];
  assign led = uo[6];

  initial begin
    $dumpfile("tb_cocotb.vcd");
    $dumpvars(1, tb_cocotb);           // pines del chip
    $dumpvars(1, uut.femto0);          // señales del SoC (sin el interior del CPU)
  end

endmodule
