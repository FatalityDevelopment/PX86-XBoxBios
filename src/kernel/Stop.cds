/*******************************************************************************
 Kernel - the end: errors that nothing can go on from
 ******************************************************************************/

processor x86


//==============================================================================
// Errors of programs and the kernel
//==============================================================================

KeBugCheck:                                 // Code
    push 0
    push 0
    push 0
    push 0
    push dword ptr [esp+20]
    call :KeBugCheckEx


//------------------------------------------------------------------------------
KeBugCheckEx:                               // Code and 4 values
    cli
    mov ecx, 4

    KeBugCheckEx.keep:
        mov eax, [esp+ecx*4+4]
        mov [ecx*4+:K.BugCheck], eax
        dec ecx
        jns :KeBugCheckEx.keep

    call StopScreen(:Text.Stop)
    mov eax, [:K.BugCheck]
    call PrintNumber(eax, 16, 8)
    mov dword ptr [:K.Left], 40
    call PrintChar($0a)
    mov ebx, 1

    KeBugCheckEx.value:
        mov eax, [ebx*4+:K.BugCheck]
        call PrintNumberKeep(eax)
        call PrintChar($20)
        inc ebx
        cmp ebx, 5
        jne :KeBugCheckEx.value

    jmp :Halt


//------------------------------------------------------------------------------
fnc PrintNumberKeep(x86 eax) \ebx,ecx,edx               // 8 digits
{
    call PrintNumber(eax, 16, 8)
}


//------------------------------------------------------------------------------
fnc StopScreen(x86 esi) \eax,edx                        // text for the lines at the bottom
{
    cmp dword ptr [:K.Stopped], 0           // an error in here?
    jne :StopScreen.text

    mov dword ptr [:K.Stopped], 1
    mov dword ptr [$fd003200], 0            // no more commands for the GPU
    mov dword ptr [$fd600800], :Kernel.Screen-$80000000
    push esi
    call FillRectangle(0, 0, 640, 480, :Color.Back)
    pop esi
    call ShowSystem()

    StopScreen.text:
        mov dword ptr [:K.Scale], 2
        mov dword ptr [:K.Color], :Color.Fault
        call MoveTo(40, 420)
        call Print(esi)
}


//------------------------------------------------------------------------------
Halt:
    cli
    hlt
    jmp :Halt


//==============================================================================
// Faults of the processor. On the stack: number, error code, address, segment,
// flags.
//==============================================================================

Fault:
    cld
    cmp dword ptr [esp], 3                  // a function that the kernel does not have?
    jne :HandleFault

    push eax
    mov eax, [esp+12]
    sub eax, :Missing+1
    cmp eax, :MissingCount
    jb :Fault.missing

    pop eax
    jmp :HandleFault

    Fault.missing:
        mov [esp], eax
        call StopScreen(:Text.Missing)
        pop eax
        call PrintNumber(eax, 10, 3)
        call Print(:Text.FaultFrom)
        mov eax, [esp+20]
        call PrintNumber(eax, 16, 8)
        jmp :Halt

    Fault.show:
        call StopScreen(:Text.Fault)
        mov eax, [esp]
        call PrintNumber(eax, 16, 2)
        call Print(:Text.FaultAt)
        mov eax, [esp+8]
        call PrintNumber(eax, 16, 8)
        call Print(:Text.FaultCode)
        mov eax, [esp+4]
        call PrintNumber(eax, 16, 8)
        call Print(:Text.FaultAddress)
        mov eax, cr2
        call PrintNumber(eax, 16, 8)
        jmp :Halt


string Text.Stop "STOP "
string Text.Missing "KERNEL FUNCTION "
string Text.FaultFrom " IS MISSING\nCALLED FROM "
string Text.Fault "FAULT "
string Text.FaultAt " AT "
string Text.FaultCode "\nCODE "
string Text.FaultAddress "  ADDRESS "
