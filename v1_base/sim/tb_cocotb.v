// Banco de pruebas para cocotb: femto_UN V1 con los modelos de la flash y la RAM.
// cocotb maneja clk y rst_n y lee txd (ver test_femto.py).
`timescale 1ns/1ps
module tb_cocotb (input clk, input rst_n, output txd);

  wire [7:0] uo;          // salidas del chip
  wire miso_flash, miso_ram;

  tt_um_femto uut (
    .clk(clk), .rst_n(rst_n), .ena(1'b1),
    .ui_in({5'b0, 1'b1, miso_ram, miso_flash}),   // RXD en reposo (1)
    .uo_out(uo), .uio_in(8'h00), .uio_out(), .uio_oe()
  );

  // uo: 0 MOSI flash, 1 MOSI RAM, 2 CS flash, 3 CS RAM, 4 CLK RAM, 5 CLK flash, 7 TXD
  spiflash flash (.csb(uo[2]), .clk(uo[5]), .io0(uo[0]), .io1(miso_flash));
  FRAM_SPI ram   (.CSB(uo[3]), .SCK(uo[4]), .SI(uo[1]), .SO(miso_ram),
                  .WPB(1'b1), .VDD(1'b1));

  assign txd = uo[7];

  initial begin
    $dumpfile("tb_cocotb.vcd");
    $dumpvars(0, tb_cocotb);
  end

endmodule
