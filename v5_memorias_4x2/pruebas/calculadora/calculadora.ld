/* Programa en la flash SPI (0x0000_0000; el modelo spiflash.v tiene 4 KB).
   Los textos (.data) quedan también en la flash: el programa solo los lee. */
MEMORY
{
   FLASH (RX) : ORIGIN = 0x0000, LENGTH = 0x1000
}

SECTIONS
{
    todo :
    {
        *(.text)
        *(.rodata)
        *(.rodata.*)
        *(.data)
    } >FLASH

    /DISCARD/ :
    {
        *(.riscv.attributes)
        *(.comment)
        *(.eh_frame)
    }
}
