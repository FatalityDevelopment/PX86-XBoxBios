/*******************************************************************************
 PX86 Xbox BIOS - boot ROM, 512 bytes at $fffffe00

 The processor starts at $fffffff0 in 16 bit mode. This code switches to 32 bit
 mode and jumps to the flash ROM through the address at $fffffdfc.
 The flash ROM ends with a copy of it, so nothing changes under the processor
 when the boot ROM is turned off.
 ******************************************************************************/

processor x86


//==============================================================================
// 32 bit code
//==============================================================================

address $fffffe00

Start32:
    mov eax, $10                            // data: 4 GB from address 0
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, $00090000
    xor eax, eax
    mov fs, ax
    mov gs, ax
    jmp dword ptr [$fffffdfc]               // FlashEntry in Flash.cds


//==============================================================================
// 16 bit code
//==============================================================================

address $ffffff80

Start16:
    .processor x86-16
    {
        cli
        cld
        lgdt cs:[$ffc0], GdtPointer
        mov eax, cr0
        or eax, 1
        mov cr0, eax
        jmp far $0008:Start32
    }


//==============================================================================
// Segments
//==============================================================================

address $ffffffc0

GdtPointer:
    .half $0017
    .word :Gdt


address $ffffffc8

Gdt:
    .word 0, 0
    .word $0000ffff, $00cf9b00              // $08: code
    .word $0000ffff, $00cf9300              // $10: data


//==============================================================================
// Reset vector
//==============================================================================

address $fffffff0

.processor x86-16
{
    jmp :Start16
}
