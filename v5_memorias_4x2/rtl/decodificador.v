// Decodificador de direcciones de femto_UN V5: un chip select por periférico,
// según los 16 bits altos de la dirección.
//   0x0000_xxxx  cs[0]  flash SPI (programa y textos)
//   0x0001_xxxx  cs[6]  pila (16 palabras)
//   0x0040_xxxx  cs[5]  UART
//   0x0041_xxxx  cs[4]  RAM de variables (16 palabras)
//   otra         cs[0]  flash
module decodificador (
    input      [15:0] addr_alta,   // mem_address[31:16]
    output reg [6:0]  cs
);
  always @*
    case (addr_alta)
      16'h0000: cs = 7'b0000001;   // flash
      16'h0001: cs = 7'b1000000;   // pila
      16'h0040: cs = 7'b0100000;   // UART
      16'h0041: cs = 7'b0010000;   // RAM de variables
      default:  cs = 7'b0000001;
    endcase
endmodule
