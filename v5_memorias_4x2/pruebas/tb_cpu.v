// Banco de pruebas para test_cpu.py y test_calculadora.py: el chip completo con el
// modelo de la flash. cocotb maneja clk, rst_n, irq y rxd, lee txd y lee las
// memorias por jerarquía (uut.femto0...).
`timescale 1ns/1ps
module tb_cpu (input clk, input rst_n, input irq, input rxd, output txd);

  wire [7:0] uo;                     // 0 MOSI, 2 CS flash, 5 SCK, 6 LED, 7 TXD
  wire miso_flash;
  wire miso = !uo[2] ? miso_flash : 1'b1;

  tt_um_femto uut (
    .clk(clk), .rst_n(rst_n), .ena(1'b1),
    .ui_in({4'b0, irq, rxd, 1'b0, miso}),
    .uo_out(uo), .uio_in(8'h00), .uio_out(), .uio_oe()
  );

  spiflash flash (.csb(uo[2]), .clk(uo[5]), .io0(uo[0]), .io1(miso_flash));

  assign txd = uo[7];

  initial begin
    $dumpfile("tb_cpu.vcd");
    $dumpvars(0, tb_cpu);
  end
endmodule
