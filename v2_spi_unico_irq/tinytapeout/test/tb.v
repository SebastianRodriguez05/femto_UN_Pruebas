`default_nettype none
`timescale 1ns / 1ps

// Banco de pruebas de Tiny Tapeout para femto_UN V2 (bus SPI único + IRQ).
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

  reg  rxd;
  reg  irq;
  wire miso_flash, miso_ram;
  // MISO compartido: cada memoria solo maneja la línea con su CS en bajo
  wire miso = !uo_out[2] ? miso_flash : !uo_out[3] ? miso_ram : 1'b1;
  assign ui_in = {4'b0, irq, rxd, 1'b0, miso};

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

  // uo: 0 MOSI, 2 CS flash, 3 CS RAM, 5 SCK, 6 LED, 7 TXD
  wire txd = uo_out[7];
  wire led = uo_out[6];

  spiflash flash (.csb(uo_out[2]), .clk(uo_out[5]), .io0(uo_out[0]), .io1(miso_flash));
  FRAM_SPI ram   (.CSB(uo_out[3]), .SCK(uo_out[5]), .SI(uo_out[0]), .SO(miso_ram),
                  .WPB(1'b1), .VDD(1'b1));

endmodule
