/*******************************************************************************
 Kernel - faults, interrupts and the timer

 Vectors $00 to $1f are the processor's faults, $30 to $3f the 16 interrupt lines.
 ******************************************************************************/

processor x86


//==============================================================================
// Setup
//==============================================================================

fnc SetupInterrupts(void) \eax,ecx,edx,esi,edi
{
    mov edi, :Kernel.Idt                    // vectors without a use of their own
    mov ecx, 256

    SetupInterrupts.all:
        mov eax, :Fault.unknown
        call SetGate(edi, eax)
        add edi, 8
        dec ecx
        jne :SetupInterrupts.all

    mov edi, :Kernel.Idt
    mov esi, :FaultTable
    mov ecx, 20

    SetupInterrupts.faults:
        lodsd
        call SetGate(edi, eax)
        add edi, 8
        dec ecx
        jne :SetupInterrupts.faults

    mov edi, :Kernel.Idt+$180               // $30
    mov esi, :IrqTable
    mov ecx, 16

    SetupInterrupts.lines:
        lodsd
        call SetGate(edi, eax)
        add edi, 8
        dec ecx
        jne :SetupInterrupts.lines

    mov word ptr [:K.TableLimit], $07ff
    mov dword ptr [:K.TableBase], :Kernel.Idt
    lidt [:K.TableLimit]

    mov al, $11                             // both interrupt controllers: four bytes of setup
    out $20, al
    out $a0, al
    mov al, $30                             // first vector
    out $21, al
    mov al, $38
    out $a1, al
    mov al, $04                             // the second one is on line 2
    out $21, al
    mov al, $02
    out $a1, al
    mov al, $01
    out $21, al
    out $a1, al
    mov al, $fb                             // all lines off, but the second controller's
    out $21, al
    mov al, $ff
    out $a1, al
    mov dx, $04d0                           // the lines of PCI devices stay on until they are served:
    mov al, $6a                             //   1, 3, 5, 6
    out dx, al
    mov dx, $04d1
    mov al, $1a                             //   9, 11, 12
    out dx, al
}


//------------------------------------------------------------------------------
fnc SetGate(x86 edi, x86 eax) \eax                     // entry of the table, code
{
    mov [edi], ax
    mov word ptr [edi+2], $08
    mov word ptr [edi+4], $8e00
    shr eax, 16
    mov [edi+6], ax
}


//------------------------------------------------------------------------------
fnc EnableIrq(x86 ecx) \eax,edx,ecx                    // line
{
    call :EnableLine
}


//------------------------------------------------------------------------------
EnableLine:                                 // ecx = line. Changes eax, edx
    mov dx, $21
    cmp ecx, 8
    jb :EnableLine.write

    mov dx, $a1
    sub ecx, 8

    EnableLine.write:
        in al, dx
        btr eax, ecx
        out dx, al
        ret


//------------------------------------------------------------------------------
DisableLine:                                // ecx = line. Changes eax, edx
    mov dx, $21
    cmp ecx, 8
    jb :DisableLine.write

    mov dx, $a1
    sub ecx, 8

    DisableLine.write:
        in al, dx
        bts eax, ecx
        out dx, al
        ret


//==============================================================================
// Timer: 1.125 MHz / 1125, so an interrupt every millisecond
//==============================================================================

fnc SetupTimer(void) \eax
{
    mov dword ptr [:K.Irq], :TimerTick
    mov al, $34
    out $43, al
    mov al, $65
    out $40, al
    mov al, $04
    out $40, al
    call EnableIrq(0)
}


//==============================================================================
// Interrupts
//==============================================================================

Irq0:
    push 0
    jmp :Irq

Irq1:
    push 1
    jmp :Irq

Irq2:
    push 2
    jmp :Irq

Irq3:
    push 3
    jmp :Irq

Irq4:
    push 4
    jmp :Irq

Irq5:
    push 5
    jmp :Irq

Irq6:
    push 6
    jmp :Irq

Irq7:
    push 7
    jmp :Irq

Irq8:
    push 8
    jmp :Irq

Irq9:
    push 9
    jmp :Irq

Irq10:
    push 10
    jmp :Irq

Irq11:
    push 11
    jmp :Irq

Irq12:
    push 12
    jmp :Irq

Irq13:
    push 13
    jmp :Irq

Irq14:
    push 14
    jmp :Irq

Irq15:
    push 15
    jmp :Irq


//------------------------------------------------------------------------------
// The line's number is on the stack. Its level decides if it is served now.
//------------------------------------------------------------------------------
Irq:
    push eax
    push ecx
    push edx
    cld
    mov ecx, [esp+12]
    call :LineLevel
    movzx edx, byte ptr [:Pcr.Irql]
    cmp eax, edx
    jbe :Irq.later

    push edx
    mov [:Pcr.Irql], al
    sti
    call :RunLine
    cli
    mov ecx, [esp+16]
    call :EndOfInterrupt
    pop edx
    mov [:Pcr.Irql], dl
    call :RunPending                        // what the handler left, and maybe another thread
    jmp :Irq.end

    Irq.later:                              // the line is off until then
        bts dword ptr [:K.Pending], eax
        call :DisableLine
        mov ecx, [esp+12]
        call :EndOfInterrupt

    Irq.end:
        pop edx
        pop ecx
        pop eax
        add esp, 4
        iretd


//------------------------------------------------------------------------------
LineLevel:                                  // ecx = line. Gives eax
    mov eax, 28                             // timer
    test ecx, ecx
    je :LineLevel.end

    mov eax, 26
    sub eax, ecx

    LineLevel.end:
        ret


//------------------------------------------------------------------------------
EndOfInterrupt:                             // ecx = line. Changes eax
    mov al, $20
    cmp ecx, 8
    jb :EndOfInterrupt.first

    out $a0, al

    EndOfInterrupt.first:
        out $20, al
        ret


//------------------------------------------------------------------------------
RunLine:                                    // ecx = line, at its level
    mov eax, [ecx*4+:K.Irq]
    test eax, eax
    jne :RunLine.own

    mov eax, [ecx*4+:K.Interrupts]
    test eax, eax
    je :RunLine.end

    push dword ptr [eax+:Int.Context]
    push eax
    call dword ptr [eax+:Int.Routine]

    RunLine.end:
        ret

    RunLine.own:
        jmp eax


memalign quad

IrqTable:
    .word :Irq0
    .word :Irq1
    .word :Irq2
    .word :Irq3
    .word :Irq4
    .word :Irq5
    .word :Irq6
    .word :Irq7
    .word :Irq8
    .word :Irq9
    .word :Irq10
    .word :Irq11
    .word :Irq12
    .word :Irq13
    .word :Irq14
    .word :Irq15


//==============================================================================
// Handlers of programs
//==============================================================================

HalGetInterruptVector:                      // Line, address for the level. Gives the vector
    push ebx
    mov ecx, [esp+8]
    mov ebx, [esp+12]
    xor eax, eax
    cmp ecx, 15
    ja :HalGetInterruptVector.end

    call :LineLevel
    mov [ebx], al
    lea eax, [ecx+$30]

    HalGetInterruptVector.end:
        pop ebx
        ret 8


//------------------------------------------------------------------------------
HalEnableSystemInterrupt:                   // cl = line, edx = mode: 0 level, 1 edge
    movzx ecx, cl
    pushfd
    cli
    push ecx
    push ebx
    mov ebx, edx
    mov edx, ecx                            // two bytes, a bit for each line that has a level
    shr edx, 3
    add edx, $04d0
    and ecx, 7
    in al, dx
    bts eax, ecx
    test ebx, ebx
    je :HalEnableSystemInterrupt.mode

    btr eax, ecx

    HalEnableSystemInterrupt.mode:
        out dx, al
        pop ebx
        pop ecx
        call :EnableLine
        popfd
        ret


//------------------------------------------------------------------------------
HalDisableSystemInterrupt:                  // cl = line
    movzx ecx, cl
    pushfd
    cli
    call :DisableLine
    popfd
    ret


//------------------------------------------------------------------------------
KeInitializeInterrupt:                      // Interrupt, Routine, Context, Vector, Level, Mode, Shared
    mov ecx, [esp+4]
    mov eax, [esp+8]
    mov [ecx+:Int.Routine], eax
    mov eax, [esp+12]
    mov [ecx+:Int.Context], eax
    mov eax, [esp+16]
    sub eax, $30
    mov [ecx+:Int.Line], eax
    movzx eax, byte ptr [esp+20]
    mov [ecx+:Int.Irql], eax
    mov eax, [esp+24]
    mov [ecx+:Int.Mode], eax
    mov dword ptr [ecx+:Int.Connected], 0
    ret 28


//------------------------------------------------------------------------------
KeConnectInterrupt:                         // Interrupt. Gives 0 if the line has a handler
    push ebx
    pushfd
    cli
    mov ebx, [esp+12]
    xor eax, eax
    mov ecx, [ebx+:Int.Line]
    cmp ecx, 15
    ja :KeConnectInterrupt.end
    cmp [ebx+:Int.Connected], eax
    jne :KeConnectInterrupt.end
    cmp [ecx*4+:K.Irq], eax
    jne :KeConnectInterrupt.end
    cmp [ecx*4+:K.Interrupts], eax
    jne :KeConnectInterrupt.end

    mov [ecx*4+:K.Interrupts], ebx
    mov dword ptr [ebx+:Int.Connected], 1
    mov edx, [ebx+:Int.Mode]
    call :HalEnableSystemInterrupt
    mov eax, 1

    KeConnectInterrupt.end:
        popfd
        pop ebx
        ret 4


//------------------------------------------------------------------------------
KeDisconnectInterrupt:                      // Interrupt. Gives 0 if it was not connected
    push ebx
    pushfd
    cli
    mov ebx, [esp+12]
    mov eax, [ebx+:Int.Connected]
    test eax, eax
    je :KeDisconnectInterrupt.end

    mov dword ptr [ebx+:Int.Connected], 0
    mov ecx, [ebx+:Int.Line]
    mov dword ptr [ecx*4+:K.Interrupts], 0
    call :DisableLine
    mov eax, 1

    KeDisconnectInterrupt.end:
        popfd
        pop ebx
        ret 4


//------------------------------------------------------------------------------
// Runs a function that the interrupt cannot come into
//------------------------------------------------------------------------------
KeSynchronizeExecution:                     // Interrupt, Routine, Context
    mov eax, [esp+4]
    mov cl, [eax+:Int.Irql]
    call :KfRaiseIrql
    push eax
    push dword ptr [esp+16]
    call dword ptr [esp+16]
    pop ecx
    push eax
    call :KfLowerIrql
    pop eax
    ret 12


//==============================================================================
// Faults
//==============================================================================

Fault0:
    push 0
    push 0
    jmp :Fault

Fault1:
    push 0
    push 1
    jmp :Fault

Fault2:
    push 0
    push 2
    jmp :Fault

Fault3:
    push 0
    push 3
    jmp :Fault

Fault4:
    push 0
    push 4
    jmp :Fault

Fault5:
    push 0
    push 5
    jmp :Fault

Fault6:
    push 0
    push 6
    jmp :Fault

Fault7:
    push 0
    push 7
    jmp :Fault

Fault8:
    push 8
    jmp :Fault

Fault9:
    push 0
    push 9
    jmp :Fault

Fault10:
    push 10
    jmp :Fault

Fault11:
    push 11
    jmp :Fault

Fault12:
    push 12
    jmp :Fault

Fault13:
    push 13
    jmp :Fault

Fault14:
    push 14
    jmp :Fault

Fault15:
    push 0
    push 15
    jmp :Fault

Fault16:
    push 0
    push 16
    jmp :Fault

Fault17:
    push 17
    jmp :Fault

Fault18:
    push 0
    push 18
    jmp :Fault

Fault19:
    push 0
    push 19
    jmp :Fault

Fault.unknown:
    push 0
    push $ff
    jmp :Fault


memalign quad

FaultTable:
    .word :Fault0
    .word :Fault1
    .word :Fault2
    .word :Fault3
    .word :Fault4
    .word :Fault5
    .word :Fault6
    .word :Fault7
    .word :Fault8
    .word :Fault9
    .word :Fault10
    .word :Fault11
    .word :Fault12
    .word :Fault13
    .word :Fault14
    .word :Fault15
    .word :Fault16
    .word :Fault17
    .word :Fault18
    .word :Fault19
