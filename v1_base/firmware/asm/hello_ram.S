# =============================================================================
#  hello_ram.S - Hello World desde la RAM SPI (femto_UN V1)
#
#  Escribe "Hello World\n" en la FM25V02 con sw y lo envía por la UART
#  leyéndolo byte por byte con lbu. Si se ve el texto, funcionan la escritura
#  (WREN + WRITE), la lectura y el orden de los bytes de la RAM.
# =============================================================================
.section .text
.global _start
_start:
    lui   t0, 0x10          # t0 = 0x00010000: base de la RAM SPI
    lui   t1, 0x400
    addi  t1, t1, 8         # t1 = 0x00400008: dato de la UART
    lui   t2, 0x400
    addi  t2, t2, 16        # t2 = 0x00400010: control y estado de la UART

    li    t3, 0x6C6C6548    # "Hell" (little-endian: 'H' en la dirección 0)
    sw    t3, 0(t0)
    li    t3, 0x6F57206F    # "o Wo"
    sw    t3, 4(t0)
    li    t3, 0x0A646C72    # "rld\n"
    sw    t3, 8(t0)
    sw    zero, 12(t0)      # fin de la cadena

repetir:
    mv    t4, t0            # puntero al texto en la RAM
siguiente:
    lbu   a0, 0(t4)         # lee un byte de la RAM
    beqz  a0, repetir       # fin de la cadena: empieza otra vez
espera:
    lw    t5, 0(t2)         # espera a que la UART esté libre (bit 9)
    andi  t5, t5, 0x200
    bnez  t5, espera
    sw    a0, 0(t1)         # envía el byte
    li    t6, 0x08
    sw    t6, 0(t2)
    sw    zero, 0(t2)
    addi  t4, t4, 1
    j     siguiente
