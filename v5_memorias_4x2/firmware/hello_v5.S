# =============================================================================
#  hello_v5.S - Programa de prueba de femto_UN V5
#
#  El mismo programa de la V4 (hello_v4.S), con las memorias de 16 palabras:
#    - pila (0x0001_0000, 64 bytes): puts y la rutina de interrupción guardan
#      ra y los registros que usan con sw y los recuperan con lw;
#    - RAM de variables (0x0041_0000, 64 bytes): contador de IRQ, estado del LED
#      y la frase "Hello World ".
#
#  Mapa de memoria: 0x0000_0000 flash SPI, 0x0001_0000 pila, 0x0040_0000 UART,
#  0x0041_0000 RAM de variables.
#  Variables:  0x0041_0000 contador_irq   0x0041_0004 led   0x0041_0010 frase
# =============================================================================
.section .text
_start:
    nop                     # el núcleo no ejecuta la primera instrucción tras el reset
    li    sp, 0x00010040    # tope de la pila de 64 bytes (crece hacia abajo)
    li    s0, 0x00400000    # UART
    li    s1, 0x00410000    # RAM de variables
    sw    zero, 0(s1)       # contador_irq = 0
    sw    zero, 4(s1)       # led = 0
    la    t0, rutina_irq
    csrw  mtvec, t0

    la    a0, txt_saludo    # 1. texto desde la flash
    call  puts

    li    t0, 0x6C6C6548    # 2. "Hell" en la RAM de variables
    sw    t0, 16(s1)
    li    t0, 0x6F57206F    #    "o Wo"
    sw    t0, 20(s1)
    li    t0, 0x20646C72    #    "rld "
    sw    t0, 24(s1)
    sw    zero, 28(s1)      #    fin de la cadena
    addi  a0, s1, 16        #    texto desde la RAM de variables
    call  puts

    la    a0, txt_espera    # 3. habilita las interrupciones
    call  puts
    li    t0, 8
    csrs  mstatus, t0       # MIE = 1
bucle:
    j     bucle

# ---------------------------------------------------------------------------
# Rutina de atención: guarda en la pila los registros que usa.
# ---------------------------------------------------------------------------
rutina_irq:
    addi  sp, sp, -16
    sw    ra, 0(sp)
    sw    t0, 4(sp)
    sw    a0, 8(sp)
    sw    a1, 12(sp)

    lw    t0, 0(s1)         # contador_irq = (contador_irq + 1) mod 10
    addi  t0, t0, 1
    li    a1, 10
    bne   t0, a1, irq_guardar
    li    t0, 0
irq_guardar:
    sw    t0, 0(s1)

    la    a0, txt_irq       # "IRQ n"
    call  puts
    lw    a1, 0(s1)
    addi  a1, a1, 48
    call  putc
    la    a0, txt_fin
    call  puts

    lw    t0, 4(s1)         # led ^= 1 (bit 2 del control de la UART)
    xori  t0, t0, 4
    sw    t0, 4(s1)
    sw    t0, 16(s0)

    lw    a1, 12(sp)        # recupera los registros
    lw    a0, 8(sp)
    lw    t0, 4(sp)
    lw    ra, 0(sp)
    addi  sp, sp, 16
    mret

# ---------------------------------------------------------------------------
# puts: envía la cadena terminada en 0 que empieza en a0. Guarda ra en la pila.
# ---------------------------------------------------------------------------
puts:
    addi  sp, sp, -4
    sw    ra, 0(sp)
puts_sig:
    lbu   a1, 0(a0)
    beqz  a1, puts_fin
    call  putc
    addi  a0, a0, 1
    j     puts_sig
puts_fin:
    lw    ra, 0(sp)
    addi  sp, sp, 4
    ret

# putc: envía el byte de a1 (usa t0)
putc:
    lw    t0, 16(s0)
    andi  t0, t0, 0x200
    bnez  t0, putc
    sw    a1, 8(s0)
    li    t0, 8
    sw    t0, 16(s0)
    sw    zero, 16(s0)
    ret

.section .rodata
txt_saludo: .asciz "femto_UN FPGA\r\n"
txt_espera: .asciz "\r\nEsperando IRQ...\r\n"
txt_irq:    .asciz "IRQ "
txt_fin:    .asciz "\r\n"
