`default_nettype none
`timescale 1ns / 1ps

// Banco de pruebas de Tiny Tapeout para femto_UN V1.
// Igual a la plantilla de TT, más los modelos de la flash y de la RAM.
// Sirve para RTL (make) y para la netlist post-layout (make GATES=yes).
module tb ();

`ifdef GL_TEST
  // Post-layout: solo los pines del chip (el interior de las celdas pesa mucho)
  initial begin
    $dumpfile("tb.vcd");
    $dumpvars(1, tb);
  end
`else
  initial begin
    $dumpfile("tb.vcd");
    $dumpvars(0, tb);
  end
`endif

  reg  clk;
  reg  rst_n;
  reg  ena;
  wire [7:0] ui_in;
  reg  [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;
`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  wire miso_flash, miso_ram;
  reg  rxd;
  assign ui_in = {5'b0, rxd, miso_ram, miso_flash};

  tt_um_femto user_project (
`ifdef GL_TEST
      .VPWR(VPWR),
      .VGND(VGND),
`endif
      .ui_in  (ui_in),
      .uo_out (uo_out),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (ena),
      .clk    (clk),
      .rst_n  (rst_n)
  );

  // uo: 0 MOSI flash, 1 MOSI RAM, 2 CS flash, 3 CS RAM, 4 CLK RAM, 5 CLK flash, 7 TXD
  wire txd = uo_out[7];

  spiflash flash (.csb(uo_out[2]), .clk(uo_out[5]), .io0(uo_out[0]), .io1(miso_flash));
  FRAM_SPI ram   (.CSB(uo_out[3]), .SCK(uo_out[4]), .SI(uo_out[1]), .SO(miso_ram),
                  .WPB(1'b1), .VDD(1'b1));

endmodule
