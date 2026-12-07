`default_nettype none
`timescale 1ns / 1ps

// Banco de pruebas de Tiny Tapeout para femto_UN V4 (flash SPI, memorias OpenRAM + IRQ).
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
  wire miso_flash;
  // En la V4 el bus SPI solo tiene la flash (las memorias de datos están dentro)
  wire miso = !uo_out[2] ? miso_flash : 1'b1;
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

  // uo: 0 MOSI, 2 CS flash, 5 SCK, 6 LED, 7 TXD
  wire txd = uo_out[7];
  wire led = uo_out[6];

  spiflash flash (.csb(uo_out[2]), .clk(uo_out[5]), .io0(uo_out[0]), .io1(miso_flash));

  // Palabras de la RAM de variables (macro femto0.sram) que revisa test.py:
  // 0 = contador de IRQ, 1 = LED, 4 a 6 = frase "Hello World ".
  // En la netlist post-layout la instancia queda aplanada con el nombre
  // extendido de Verilog \femto0.sram (termina en el espacio).
`ifdef GL_TEST
  wire [31:0] ram_0 = user_project.\femto0.sram .mem[0][31:0];
  wire [31:0] ram_1 = user_project.\femto0.sram .mem[1][31:0];
  wire [31:0] ram_4 = user_project.\femto0.sram .mem[4][31:0];
  wire [31:0] ram_5 = user_project.\femto0.sram .mem[5][31:0];
  wire [31:0] ram_6 = user_project.\femto0.sram .mem[6][31:0];
`else
  wire [31:0] ram_0 = user_project.femto0.sram.mem[0][31:0];
  wire [31:0] ram_1 = user_project.femto0.sram.mem[1][31:0];
  wire [31:0] ram_4 = user_project.femto0.sram.mem[4][31:0];
  wire [31:0] ram_5 = user_project.femto0.sram.mem[5][31:0];
  wire [31:0] ram_6 = user_project.femto0.sram.mem[6][31:0];
`endif

endmodule
