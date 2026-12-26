/*******************************************************************************
 PX86 Xbox BIOS - flash ROM, 1 MB at $fff00000

 Copies the kernel to memory at $80010000, turns on paging and starts it.

 Physical memory at that point:
 $0000f000  page directory
 $00010000  kernel
 $00090000  stack of the boot ROM and this loader, downwards
 ******************************************************************************/

processor x86


//==============================================================================
// Loader
//==============================================================================

address $fff00000

Load:
    mov dx, $0cf8                           // the boot ROM goes, the flash ROM below it shows
    mov eax, $80000880
    out dx, eax
    mov dx, $0cfc
    mov al, $02
    out dx, al

    mov esi, :Kernel
    mov edi, $00010000
    mov ecx, :Kernel.size
    add ecx, 3
    shr ecx, 2
    rep movsd


//------------------------------------------------------------------------------
// Page directory, all in 4 MB pages
//------------------------------------------------------------------------------
Load.paging:
    mov edi, $0000f000
    xor eax, eax
    mov ecx, 1024
    rep stosd

    mov dword ptr [$0000f000], $000000e3    // $00000000: this code's stack, until the kernel runs
    mov dword ptr [$0000fc00], $0000f063    // $c0000000: the page tables themselves

    mov edi, $0000f800                      // $80000000: 64 MB of memory
    mov eax, $000000e3
    mov ecx, 16

    Load.memory:
        mov [edi], eax
        add edi, 4
        add eax, $00400000
        dec ecx
        jne :Load.memory

    mov edi, $0000ff00                      // $f0000000: the same memory as the GPU sees it, uncached
    mov eax, $f00000fb
    mov ecx, 16

    Load.aperture:
        mov [edi], eax
        add edi, 4
        add eax, $00400000
        dec ecx
        jne :Load.aperture

    mov edi, $0000ffd0                      // $fd000000 to the end: devices and flash ROM
    mov eax, $fd0000fb
    mov ecx, 12

    Load.devices:
        mov [edi], eax
        add edi, 4
        add eax, $00400000
        dec ecx
        jne :Load.devices

    mov eax, cr4
    or eax, $10                             // 4 MB pages
    mov cr4, eax
    mov eax, $0000f000
    mov cr3, eax
    mov eax, cr0
    or eax, $80010000                       // paging, and read only pages count in the kernel too
    mov cr0, eax
    mov eax, [$8001003c]                    // the kernel's header has the address of its start
    mov eax, [eax+$80010028]
    add eax, $80010000
    jmp eax


//==============================================================================
// Contents
//==============================================================================

address $fff01000

resource %next Kernel "kernel/Kernel.bin"

address $fff80000

resource %next Failure "assets/failure.bin"

address $fff90000

resource %next Boot "assets/boot.bin"

address $fffa0000

resource %next Zap "assets/zap.bin"

address $fffa3000

resource %next Vacuum "assets/vacuum.bin"

address $fffb0000                           // from here on as Files.cds has them

resource %next Halo "assets/halo.bin"

address $fffb3000

resource %next Logo "assets/logo.bin"

address $fffd2000

resource %next Light "assets/light.bin"

address $fffd3000

resource %next Message "assets/message.bin"

address $fffdf000

resource %next Ignite "assets/ignite.bin"


//==============================================================================
// End of the ROM: where the boot ROM jumps to, and its copy
//==============================================================================

address $fffffdfc

FlashEntry:
    .word :Load


address $fffffe00

resource %next BootRom "mcpx/Mcpx.bin"
