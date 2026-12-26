/*******************************************************************************
 Kernel - exceptions: errors that a program can handle itself

 Each thread has a list of handlers, whose first one is at fs:0: next one or -1, function. A
 handler gets the record of the error, its place in the list and the registers. It gives 0 to
 go on where the error was, or 1 if it is not for it; or it does not come back.
 ******************************************************************************/

processor x86

define Rec.Code             $00             // record, $50 bytes
define Rec.Flags            $04             // 1: cannot go on, 2: handlers go, 4: all of them
define Rec.Address          $0c
define Rec.Count            $10             // of the values that follow
define Rec.Values           $14
define Rec.Size             $50

define Ctx.Flags            $000            // registers, $238 bytes
define Ctx.Float            $004            // as fxsave has them, cr0 behind it
define Ctx.Edi              $208
define Ctx.Esi              $20c
define Ctx.Ebx              $210
define Ctx.Edx              $214
define Ctx.Ecx              $218
define Ctx.Eax              $21c
define Ctx.Ebp              $220
define Ctx.Eip              $224
define Ctx.Cs               $228
define Ctx.Eflags           $22c
define Ctx.Esp              $230
define Ctx.Ss               $234


//==============================================================================
// Registers
//==============================================================================

//------------------------------------------------------------------------------
// ebp is at the caller's ebp, below it its flags and what pushad leaves. Instruction and
// stack pointer are left to the caller.
//------------------------------------------------------------------------------
FillContext:                                // ebx = context, whose Ctx.Float is at a multiple of 16. Changes eax
    mov dword ptr [ebx], $0001003f
    fxsave [ebx+4]
    mov eax, [ebp]
    mov [ebx+:Ctx.Ebp], eax
    mov eax, [ebp-4]
    mov [ebx+:Ctx.Eflags], eax
    mov eax, [ebp-8]
    mov [ebx+:Ctx.Eax], eax
    mov eax, [ebp-12]
    mov [ebx+:Ctx.Ecx], eax
    mov eax, [ebp-16]
    mov [ebx+:Ctx.Edx], eax
    mov eax, [ebp-20]
    mov [ebx+:Ctx.Ebx], eax
    mov eax, [ebp-32]
    mov [ebx+:Ctx.Esi], eax
    mov eax, [ebp-36]
    mov [ebx+:Ctx.Edi], eax
    mov dword ptr [ebx+:Ctx.Cs], $08
    mov dword ptr [ebx+:Ctx.Ss], $10
    ret


//------------------------------------------------------------------------------
RestoreContext:                             // ebx = context, below its stack pointer. Goes on with it
    cli
    fxrstor [ebx+4]
    mov edx, [ebx+:Ctx.Esp]
    mov eax, [ebx+:Ctx.Eflags]
    mov [edx-4], eax
    mov eax, [ebx+:Ctx.Cs]
    mov [edx-8], eax
    mov eax, [ebx+:Ctx.Eip]
    mov [edx-12], eax
    mov eax, [ebx+:Ctx.Eax]
    mov [edx-16], eax
    mov eax, [ebx+:Ctx.Ecx]
    mov [edx-20], eax
    mov eax, [ebx+:Ctx.Edx]
    mov [edx-24], eax
    mov eax, [ebx+:Ctx.Ebx]
    mov [edx-28], eax
    mov eax, [ebx+:Ctx.Ebp]
    mov [edx-36], eax
    mov eax, [ebx+:Ctx.Esi]
    mov [edx-40], eax
    mov eax, [ebx+:Ctx.Edi]
    mov [edx-44], eax
    lea esp, [edx-44]
    popad
    iretd


//==============================================================================
// Handlers
//==============================================================================

GoodHandler:                                // esi = place in the list. The zero flag is set at the end of the list or if it is damaged
    cmp esi, [:Pcr.StackLimit]
    jb :GoodHandler.no
    cmp esi, [:Pcr.StackBase]
    jae :GoodHandler.no

    test esi, esi
    ret

    GoodHandler.no:
        cmp eax, eax
        ret


//------------------------------------------------------------------------------
CallHandler:                                // esi = place in the list, edi = record, ebx = context. Gives its answer, ecx = place that it names
    push 0
    mov eax, esp
    push eax
    push ebx
    push esi
    push edi
    call dword ptr [esi+4]
    add esp, 16
    pop ecx
    cld
    ret


//------------------------------------------------------------------------------
RunHandlers:                                   // edi = record, ebx = context. Gives 1 to go on, 0 if nobody took it
    push esi
    mov esi, [:Pcr]

    RunHandlers.next:
        call :GoodHandler
        je :RunHandlers.none

        call :CallHandler
        test eax, eax
        je :RunHandlers.go

        mov esi, [esi]
        jmp :RunHandlers.next

    RunHandlers.go:
        test dword ptr [edi+:Rec.Flags], 1
        jne :RunHandlers.none

        inc eax
        pop esi
        ret

    RunHandlers.none:
        xor eax, eax
        pop esi
        ret


//==============================================================================
// What programs call
//==============================================================================

RtlRaiseException:                          // Record
ExRaiseException:
    push ebp
    mov ebp, esp
    pushfd
    pushad
    cld
    sub esp, $250
    and esp, $fffffff0
    lea ebx, [esp+12]
    call :FillContext
    mov eax, [ebp+4]
    mov [ebx+:Ctx.Eip], eax
    lea ecx, [ebp+12]
    mov [ebx+:Ctx.Esp], ecx
    mov edi, [ebp+8]
    mov [edi+:Rec.Address], eax
    call :RunHandlers
    test eax, eax
    jne :RestoreContext

    push 0
    push dword ptr [edi+:Rec.Values]
    push dword ptr [edi+:Rec.Address]
    push dword ptr [edi+:Rec.Code]
    push $1e
    call :KeBugCheckEx


//------------------------------------------------------------------------------
RtlRaiseStatus:                             // Status
ExRaiseStatus:
    push ebp
    mov ebp, esp
    sub esp, :Rec.Size
    mov eax, [ebp+8]
    mov [ebp-:Rec.Size], eax
    mov dword ptr [ebp-:Rec.Size+:Rec.Flags], 1
    mov dword ptr [ebp-:Rec.Size+8], 0
    mov dword ptr [ebp-:Rec.Size+:Rec.Count], 0
    mov dword ptr [ebp-:Rec.Size+:Rec.Values], 0
    mov eax, esp
    push eax
    call :RtlRaiseException


//------------------------------------------------------------------------------
// Tells all handlers in front of one that they go, and takes them off the list
//------------------------------------------------------------------------------
RtlUnwind:                                  // place in the list or 0 for all, address, Record or 0, Value. Gives that
    push ebp
    mov ebp, esp
    pushfd
    pushad
    cld
    sub esp, $2a0                           // context, and a record behind it
    and esp, $fffffff0
    lea ebx, [esp+12]
    call :FillContext
    mov eax, [ebp+4]
    mov [ebx+:Ctx.Eip], eax
    lea ecx, [ebp+24]
    mov [ebx+:Ctx.Esp], ecx
    mov ecx, [ebp+20]
    mov [ebx+:Ctx.Eax], ecx
    mov edi, [ebp+16]
    test edi, edi
    jne :RtlUnwind.flags

    lea edi, [ebx+$240]
    mov dword ptr [edi], $c0000027
    mov dword ptr [edi+:Rec.Flags], 0
    mov dword ptr [edi+8], 0
    mov [edi+:Rec.Address], eax
    mov dword ptr [edi+:Rec.Count], 0

    RtlUnwind.flags:
        or dword ptr [edi+:Rec.Flags], 2
        cmp dword ptr [ebp+8], 0
        jne :RtlUnwind.start

        or dword ptr [edi+:Rec.Flags], 4

    RtlUnwind.start:
        mov esi, [:Pcr]

    RtlUnwind.next:
        cmp esi, [ebp+8]
        je :RtlUnwind.end

        call :GoodHandler
        je :RtlUnwind.end

        call :CallHandler
        cmp eax, 3                          // it was going already, up to there
        jne :RtlUnwind.off

        mov esi, ecx

    RtlUnwind.off:
        mov esi, [esi]
        mov [:Pcr], esi
        jmp :RtlUnwind.next

    RtlUnwind.end:
        lea esp, [ebp-36]
        popad
        popfd
        mov eax, [ebp+20]
        pop ebp
        ret 16


//==============================================================================
// Faults of the processor
//==============================================================================

//------------------------------------------------------------------------------
// On the stack: number, error code, address, segment, flags. If nobody takes the fault, all
// is as before.
//------------------------------------------------------------------------------
HandleFault:
    cmp byte ptr [:Pcr.Irql], 2
    jae :Fault.show
    cmp dword ptr [:K.Stopped], 0
    jne :Fault.show
    cmp dword ptr [esp], 19
    ja :Fault.show

    push ebp
    mov ebp, esp
    pushfd
    pushad
    mov ecx, [ebp+4]
    mov eax, [ecx*4+:FaultCodes]
    test eax, eax
    je :HandleFault.none

    sub esp, $2a0
    and esp, $fffffff0
    lea ebx, [esp+12]
    lea edi, [ebx+$240]
    mov [edi], eax
    call :FillContext
    xor eax, eax
    mov [edi+:Rec.Flags], eax
    mov [edi+8], eax
    mov [edi+:Rec.Count], eax
    mov eax, [ebp+20]
    mov [ebx+:Ctx.Eflags], eax
    lea eax, [ebp+24]
    mov [ebx+:Ctx.Esp], eax
    mov eax, [ebp+12]
    cmp ecx, 3
    jne :HandleFault.address

    dec eax                                 // at the breakpoint, not behind it

    HandleFault.address:
        mov [ebx+:Ctx.Eip], eax
        mov [edi+:Rec.Address], eax
        cmp dword ptr [edi], $c0000005
        jne :HandleFault.dispatch

    mov dword ptr [edi+:Rec.Count], 2       // 1: it was going to write, address
    mov eax, 0
    or edx, $ffffffff
    cmp ecx, 14
    jne :HandleFault.values

    mov eax, [ebp+8]
    shr eax, 1
    and eax, 1
    mov edx, cr2

    HandleFault.values:
        mov [edi+:Rec.Values], eax
        mov [edi+:Rec.Values+4], edx

    HandleFault.dispatch:
        test dword ptr [ebx+:Ctx.Eflags], $0200
        je :HandleFault.off

        sti

    HandleFault.off:
        call :RunHandlers
        cli
        test eax, eax
        jne :RestoreContext

    HandleFault.none:
        lea esp, [ebp-36]
        popad
        popfd
        pop ebp
        jmp :Fault.show


//==============================================================================
// Floating point registers, for code that interrupts other code
//==============================================================================

KeSaveFloatingPointState:                   // address for 32 bytes. Gives the status
    push 528
    call :ExAllocatePool
    test eax, eax
    je :KeSaveFloatingPointState.failed

    mov ecx, [esp+4]
    mov [ecx], eax
    add eax, 15
    and eax, $fffffff0
    fxsave [eax]
    fninit
    xor eax, eax
    ret 4

    KeSaveFloatingPointState.failed:
        mov eax, $c0000017
        ret 4


//------------------------------------------------------------------------------
KeRestoreFloatingPointState:                // address of the 32 bytes. Gives the status
    mov ecx, [esp+4]
    mov eax, [ecx]
    push eax
    add eax, 15
    and eax, $fffffff0
    fxrstor [eax]
    call :ExFreePool
    xor eax, eax
    ret 4


memalign quad

FaultCodes:                                 // for the processor's 20 faults; 0: nobody can handle it
    .word $c0000094, $80000004, 0, $80000003, $c0000095, $c000008c, $c000001d, 0, 0, 0
    .word 0, 0, 0, $c0000005, $c0000005, 0, $c0000090, $80000002, 0, $c00002b4
