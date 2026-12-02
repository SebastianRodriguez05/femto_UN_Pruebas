# =============================================================================
#  hello_irq.S - Programa de prueba de femto_UN V2 (simulación y FPGA)
#
#  1. Envía "femto_UN FPGA" por la UART (texto leído de la flash).
#  2. Escribe "Hello World " en la RAM con sw, lo lee con lbu y lo envía.
#  3. Habilita las interrupciones, envía "Esperando IRQ..." y queda en un bucle.
#  Con cada IRQ: suma 1 al contador (0 a 9), envía "IRQ n", cambia el LED y
#  vuelve con mret.
#
#  Mapa de memoria: 0x0000_0000 flash, 0x0001_0000 RAM, 0x0040_0000 UART
#  (+0x08 dato, +0x10 control/estado: bit 9 = TX ocupado, bit 3 = enviar,
#  bit 2 = LED).
#  Registros fijos: s0 = UART, s1 = RAM, s2 = contador de IRQ, s3 = LED.
# =============================================================================
.section .text
_start:
    nop                     # el núcleo no ejecuta la primera instrucción tras el reset
    li    s0, 0x00400000    # UART
    li    s1, 0x00010000    # RAM SPI
    li    s2, 0             # contador de IRQ
    li    s3, 0             # estado del LED
    la    t0, rutina_irq
    csrw  mtvec, t0         # dirección de la rutina de atención

    la    a0, txt_saludo    # 1. texto desde la flash
    call  puts

    li    t0, 0x6C6C6548    # 2. "Hell" (little-endian: 'H' en la dirección 0)
    sw    t0, 0(s1)
    li    t0, 0x6F57206F    #    "o Wo"
    sw    t0, 4(s1)
    li    t0, 0x20646C72    #    "rld "
    sw    t0, 8(s1)
    sw    zero, 12(s1)      #    fin de la cadena
    mv    a0, s1            #    texto desde la RAM
    call  puts

    la    a0, txt_espera    # 3. habilita las interrupciones
    call  puts
    li    t0, 8
    csrs  mstatus, t0       # MIE = 1
bucle:
    j     bucle

# ---------------------------------------------------------------------------
# Rutina de atención de la interrupción (mtvec). El programa principal está en
# el bucle y no usa t0-t2, a0 ni a1, así que no hace falta guardarlos.
# ---------------------------------------------------------------------------
rutina_irq:
    addi  s2, s2, 1         # contador de 0 a 9
    li    t0, 10
    bne   s2, t0, irq_texto
    li    s2, 0
irq_texto:
    la    a0, txt_irq       # "IRQ "
    call  puts
    addi  a1, s2, 48        # dígito: '0' + contador
    call  putc
    la    a0, txt_fin       # "\r\n"
    call  puts
    xori  s3, s3, 4         # cambia el LED (después del texto: putc usa el
    sw    s3, 16(s0)        # mismo registro de control)
    mret

# ---------------------------------------------------------------------------
# puts: envía la cadena terminada en 0 que empieza en a0 (flash o RAM).
# Usa t2 para guardar la dirección de retorno, porque llama a putc.
# ---------------------------------------------------------------------------
puts:
    mv    t2, ra
puts_sig:
    lbu   a1, 0(a0)
    beqz  a1, puts_fin
    call  putc
    addi  a0, a0, 1
    j     puts_sig
puts_fin:
    jr    t2

# putc: envía el byte de a1. Espera a que la UART esté libre y da un pulso en
# el bit de enviar.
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
