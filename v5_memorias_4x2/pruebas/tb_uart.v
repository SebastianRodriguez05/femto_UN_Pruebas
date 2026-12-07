// Banco de pruebas para test_uart.py: la UART con los mismos parámetros que en el
// chip (femto.v): clk_freq = 27 MHz y 115200 baudios, 208 ciclos de reloj por bit.
`timescale 1ns/1ps
module tb_uart (
    input         clk,
    input         rst,
    input         cs,
    input         wr,
    input  [4:0]  addr,
    input  [7:0]  d_in,
    output [31:0] d_out,
    output        uart_tx,
    input         uart_rx,
    output        ledout
);
  peripheral_uart #(.clk_freq(27000000), .baud(115200)) uart (
    .clk(clk), .rst(rst), .d_in(d_in), .cs(cs), .addr(addr), .wr(wr),
    .d_out(d_out), .uart_tx(uart_tx), .uart_rx(uart_rx), .ledout(ledout)
  );
endmodule
