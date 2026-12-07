// Testbench de femto_UN V4: flash SPI, pila y RAM de variables en OpenRAM, banco de
// registros de dos puertos e interrupciones.
//
// Programa: hex/hello_v4.hex (firmware/hello_v4.S), cargado en el modelo de la flash.
// Secuencia:
//   1. reset y espera las tres líneas del saludo
//      ("femto_UN FPGA", "Hello World ", "Esperando IRQ...");
//   2. pulso corto en IRQ                 -> "IRQ 1"
//   3. IRQ en 1 durante 300 µs            -> una sola "IRQ 2" (se atiende el flanco)
//   4. dos pulsos separados 2000 ciclos  -> "IRQ 3" e "IRQ 4" (el segundo llega durante la rutina)
// Sirve para la simulación RTL (make sim), la post-síntesis (make post_sintesis)
// y la post-layout (make post_layout).
// Con +solo_saludo termina después del paso 1; con +max_us=N, a los N µs.
`timescale 1ns / 1ps
module tt_um_femto_TB();

  parameter tck = 40;                 // reloj de 25 MHz

  reg  CLK = 0;
  reg  RESET = 0;
  reg  RXD = 1;                       // UART en reposo
  reg  IRQ = 0;
  wire [7:0] uo;

  // Pines del chip (ver rtl/femto.v)
  wire spi_mosi   = uo[0];
  wire flash_cs_n = uo[2];
  wire ram_cs_n   = uo[3];
  wire spi_sck    = uo[5];
  wire LED        = uo[6];
  wire TXD        = uo[7];
  wire miso_flash;

  // En la V4 el bus SPI solo tiene la flash (la RAM está dentro, en OpenRAM)
  wire spi_miso = !flash_cs_n ? miso_flash : 1'b1;

  // Netlist post-layout (-DUSE_POWER_PINS): cada celda necesita VPWR/VGND
`ifdef USE_POWER_PINS
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  tt_um_femto uut (
`ifdef USE_POWER_PINS
    .VPWR(VPWR), .VGND(VGND),
`endif
    .clk(CLK), .rst_n(RESET), .ena(1'b1),
    .ui_in({4'b0000, IRQ, RXD, 1'b0, spi_miso}),
    .uo_out(uo), .uio_in(8'h00), .uio_out(), .uio_oe()
  );

  spiflash flash0 (.csb(flash_cs_n), .clk(spi_sck), .io0(spi_mosi), .io1(miso_flash));


  always #(tck/2) CLK = ~CLK;

  // Decodificador del pin TXD. En GTKWave, con formato ASCII: uart_line crece letra a
  // letra y uart_texto guarda la última línea completa. uart_lineas cuenta las líneas.
  // Bit de la UART: 208 ciclos de reloj (divisor de uart.v).
  localparam UART_BIT = 208 * tck;
  integer ub;
  reg [7:0]      uart_char;
  reg [8*80-1:0] uart_line = 0;
  reg [8*80-1:0] uart_texto = 0;
  integer        uart_n = 0;
  integer        uart_lineas = 0;
  initial forever begin
    @(negedge TXD);                         // bit de inicio
    #(UART_BIT + UART_BIT/2);               // mitad del primer bit de datos
    for (ub = 0; ub < 8; ub = ub + 1) begin
      uart_char[ub] = TXD;
      #(UART_BIT);
    end
    if (uart_char == 8'h0A) begin           // fin de línea
      $display("[%7.3f ms] UART: %0s", $realtime/1e6, uart_line);
      uart_texto = uart_line;
      uart_line = 0; uart_n = 0;
      uart_lineas = uart_lineas + 1;
    end else if (uart_char >= 8'h20 && uart_char < 8'h7F && uart_n < 80) begin
      uart_line = {uart_line[8*79-1:0], uart_char};
      uart_n = uart_n + 1;
    end
  end

  // Espera hasta que se complete la línea número n (con límite de 20 ms)
  task esperar_linea(input integer n);
    fork : espera
      wait (uart_lineas >= n) disable espera;
      begin #(20_000_000); $display("[TB] no llegó la línea %0d", n); $finish; end
    join
  endtask

  // +max_us=N termina la simulación a los N µs (útil en post-síntesis, que es lenta)
  integer max_us = 0;
  initial if ($value$plusargs("max_us=%d", max_us) && max_us > 0) begin
    #(max_us * 1000.0);
    $display("[TB] fin por tiempo: %0d us, %0d líneas", max_us, uart_lineas);
    $finish;
  end

  integer idx;
  initial begin
    $dumpfile("tt_um_femto_TB.vcd");
`ifdef SIM
    $dumpvars(0, uut);                                  // RTL: todo el diseño
    for (idx = 0; idx < 32; idx = idx + 1) begin
      $dumpvars(0, uut.femto0.CPU.banco.regfile_sram.mem[idx]);   // registros
      $dumpvars(0, uut.femto0.stack.mem[idx]);                   // pila
      $dumpvars(0, uut.femto0.sram.mem[idx]);                    // variables
    end
`else
    $dumpvars(1, uut);                                  // netlist: pines y cables
`endif
    $dumpvars(1, tt_um_femto_TB);

    #(tck*10) RESET = 1;

    esperar_linea(3);                                   // saludo completo
    if ($test$plusargs("solo_saludo")) begin            // post-síntesis corta
      #(tck*20000); $display("[TB] fin después del saludo"); $finish;
    end
    #(tck*10000);                                      // la rutina termina (pila)
    IRQ = 1; #(tck*4); IRQ = 0;                         // pulso corto
    esperar_linea(4);
    #(tck*10000);                                      // la rutina termina (pila)
    IRQ = 1; #(300_000); IRQ = 0;                       // 300 µs en 1
    esperar_linea(5);
    #(tck*10000);                                      // la rutina termina (pila)
    IRQ = 1; #(tck*4); IRQ = 0;                         // dos pulsos seguidos
    #(tck*2000);
    IRQ = 1; #(tck*4); IRQ = 0;
    esperar_linea(7);
    #(tck*20000);
    $display("[TB] fin: %0d líneas, LED = %b", uart_lineas, LED);
    $finish;
  end

endmodule
