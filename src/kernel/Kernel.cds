/*******************************************************************************
 Kernel - start and main loop
 ******************************************************************************/

processor x86


//==============================================================================
// Start, from the loader in the flash ROM
//==============================================================================

Start:
    mov esp, :Kernel.IdleStackEnd
    lgdt [:GdtPointer]
    push $08
    push :Start.segments
    retf

    Start.segments:
        mov ecx, $20
        mov fs, cx
        mov ecx, $10
        mov ss, cx
        mov es, cx
        mov ds, cx

    mov edi, :Kernel.Variables              // to the end of the image, with the stacks
    xor eax, eax
    mov ecx, $6000
    rep stosd

    mov [$8000f000], eax                    // the loader's mapping of address 0 goes
    mov eax, cr3
    mov cr3, eax

    call SetupInterrupts()
    call :SetupMemory
    call :SetupThreads
    call :SetupClock
    call SetupPci()
    call AnswerSmc()                        // it turns the console off unless this comes within 250 ms
    call SmcRead($1b)                       // what it was told before a restart
    test eax, eax
    js :Start.video

    mov [:K.Scratch], eax

    Start.video:
    call SetupVideo()
    call SetupTimer()
    call :SetupDrive
    call :SetupNames

    push 0
    push 0
    push :K.ShowEnd
    call :KeInitializeEvent
    mov eax, :InitShow                      // the start animation and the launcher have threads
    mov ecx, :RunShow                       // of their own
    mov edx, :K.ShowThread
    call :StartThread
    test eax, eax
    jns :Start.launcher

    push 0                                  // without the animation the program starts at once
    push 0
    push :K.ShowEnd
    call :KeSetEvent

    Start.launcher:
        xor eax, eax
        mov ecx, :RunLauncher
        mov edx, :K.LaunchThread
        call :StartThread
    sti


//==============================================================================
// Main loop, the idle thread: runs when no other one does
//==============================================================================

Main:
    hlt
    jmp :Main


//------------------------------------------------------------------------------
StartThread:                                // eax = system routine or 0, ecx = routine, edx = address for the handle. Gives the status
    push eax
    xor eax, eax
    push eax
    push eax
    push eax
    push ecx
    push eax
    push eax
    push eax
    push eax
    push edx
    call :PsCreateSystemThreadEx
    ret


//==============================================================================
// Segments
//==============================================================================

memalign quad

Gdt:
    .word 0, 0
    .word $0000ffff, $00cf9b00              // $08: code
    .word $0000ffff, $00cf9300              // $10: data
    .word 0, 0
    .word $0100ffff, $80cf9304              // $20: data from Pcr on, for fs

GdtPointer:
    .half $0027
    .word :Gdt
