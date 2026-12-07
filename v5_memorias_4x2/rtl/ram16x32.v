// Memoria de 16 palabras de 32 bits (64 bytes) en celdas estándar.
// Se usa para la pila y para la RAM de variables de femto_UN V5: en 4x2 tiles no
// caben macros OpenRAM para ellas (una macro de 16 palabras ocupa 41 640 um²).
//
// Cada palabra tiene su propio reloj (icg.v), que solo pulsa cuando se escribe en
// ella; así los flip-flops no necesitan un multiplexor para conservar su valor.
// Mismo comportamiento que las macros de OpenRAM, con señales activas en alto:
//   - en = 1, we = 1: escribe din en addr en el flanco de subida;
//   - en = 1, we = 0: lee addr; el dato queda en dout desde ese flanco
//     y el núcleo lo toma en el siguiente, igual que con la macro.
module ram16x32 (
    input             clk,
    input             en,
    input             we,
    input      [3:0]  addr,      // dirección de palabra
    input      [31:0] din,
    output reg [31:0] dout
);
  wire [32*16-1:0] todas;        // las 16 palabras, una tras otra

  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin : palabra
      wire       reloj;
      reg [31:0] q;
      icg puerta (.clk(clk), .en(en & we & (addr == i)), .gclk(reloj));
      always @(posedge reloj) q <= din;
      assign todas[32*i +: 32] = q;
    end
  endgenerate

  // Lectura: el registro de salida también tiene su reloj propio
  wire reloj_lectura;
  icg puerta_lectura (.clk(clk), .en(en & ~we), .gclk(reloj_lectura));
  always @(posedge reloj_lectura) dout <= todas[32*addr +: 32];
endmodule
