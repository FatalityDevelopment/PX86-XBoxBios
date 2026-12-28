/*******************************************************************************
 Kernel - small functions: network link, ports, debugger, tables that programs read
 ******************************************************************************/

processor x86

define Nic.Status           $fef00180       // of the serial bus to the network's line chip
define Nic.Control          $fef00190
define Nic.Data             $fef00194
define Phy.Write            $0400
define Phy.Busy             $8000


//==============================================================================
// Network: the chip that drives the line
//==============================================================================

PhyTransfer:                                // eax = register, with Phy.Write to write ecx. Gives its value, the carry flag if it does not answer. Changes ecx, edx
    mov edx, 1000

    PhyTransfer.free:
        test dword ptr [:Nic.Control], :Phy.Busy
        je :PhyTransfer.go

        dec edx
        jne :PhyTransfer.free

        mov dword ptr [:Nic.Control], :Phy.Busy

    PhyTransfer.go:
        mov dword ptr [:Nic.Status], $0f    // clears them
        mov [:Nic.Data], ecx
        or eax, $20                         // chip 1
        mov [:Nic.Control], eax
        mov edx, 1000

    PhyTransfer.wait:                       // it takes about 60 us
        test dword ptr [:Nic.Control], :Phy.Busy
        je :PhyTransfer.done

        push edx
        push 1
        call :KeStallExecutionProcessor
        pop edx
        dec edx
        jne :PhyTransfer.wait

        stc
        ret

    PhyTransfer.done:
        test dword ptr [:Nic.Status], 1
        mov dword ptr [:Nic.Status], $0f
        jne :PhyTransfer.failed

        movzx eax, word ptr [:Nic.Data]
        clc
        ret

    PhyTransfer.failed:
        stc
        ret


//------------------------------------------------------------------------------
PhyInitialize:                              // 1: from the start, address of settings or 0. Gives the status
    cmp dword ptr [esp+4], 0
    je :PhyInitialize.end

    mov eax, :Phy.Write
    mov ecx, $8000
    call :PhyTransfer
    jc :PhyInitialize.failed

    push ebx
    mov ebx, 500                            // it may take half a second

    PhyInitialize.wait:
        xor eax, eax
        xor ecx, ecx
        call :PhyTransfer
        jc :PhyInitialize.stopped
        test eax, $8000
        je :PhyInitialize.ready

        push 1000
        call :KeStallExecutionProcessor
        dec ebx
        jne :PhyInitialize.wait

    PhyInitialize.stopped:
        pop ebx

    PhyInitialize.failed:
        mov eax, $c0000001
        ret 8

    PhyInitialize.ready:
        pop ebx

    PhyInitialize.end:
        push 1
        call :PhyGetLinkState
        xor eax, eax
        ret 8


//------------------------------------------------------------------------------
// 1: there is a link, 2 with 100 or 4 with 10 megabits, 8 both ways at the same time or $10 not
//------------------------------------------------------------------------------
PhyGetLinkState:                            // 1: ask the chip, not what is known
    mov eax, [:PhyState]
    test eax, eax
    je :PhyGetLinkState.ask
    cmp dword ptr [esp+4], 0
    jne :PhyGetLinkState.ask

    ret 4

    PhyGetLinkState.ask:
        push ebx
        xor ebx, ebx
        mov eax, 1                          // the first answer tells of a link that was lost
        xor ecx, ecx
        call :PhyTransfer
        jc :PhyGetLinkState.end

        mov eax, 1
        call :PhyTransfer
        jc :PhyGetLinkState.end
        test eax, 4
        je :PhyGetLinkState.end

        mov eax, 4                          // what both sides can do
        call :PhyTransfer
        jc :PhyGetLinkState.end

        mov ebx, eax
        mov eax, 5
        call :PhyTransfer
        and eax, ebx
        mov ebx, $0b
        test eax, $0100
        jne :PhyGetLinkState.end

        mov ebx, $13
        test eax, $0080
        jne :PhyGetLinkState.end

        mov ebx, $0d
        test eax, $0040
        jne :PhyGetLinkState.end

        mov ebx, $15

    PhyGetLinkState.end:
        mov [:PhyState], ebx
        mov eax, ebx
        pop ebx
        ret 4


//==============================================================================
// Ports
//==============================================================================

READ_PORT_BUFFER_UCHAR:                     // Port, address, Count
    push edi
    mov edx, [esp+8]
    mov edi, [esp+12]
    mov ecx, [esp+16]
    rep insb
    pop edi
    ret 12

READ_PORT_BUFFER_USHORT:
    push edi
    mov edx, [esp+8]
    mov edi, [esp+12]
    mov ecx, [esp+16]
    rep insw
    pop edi
    ret 12

READ_PORT_BUFFER_ULONG:
    push edi
    mov edx, [esp+8]
    mov edi, [esp+12]
    mov ecx, [esp+16]
    rep insd
    pop edi
    ret 12

WRITE_PORT_BUFFER_UCHAR:
    push esi
    mov edx, [esp+8]
    mov esi, [esp+12]
    mov ecx, [esp+16]
    rep outsb
    pop esi
    ret 12

WRITE_PORT_BUFFER_USHORT:
    push esi
    mov edx, [esp+8]
    mov esi, [esp+12]
    mov ecx, [esp+16]
    rep outsw
    pop esi
    ret 12

WRITE_PORT_BUFFER_ULONG:
    push esi
    mov edx, [esp+8]
    mov esi, [esp+12]
    mov ecx, [esp+16]
    rep outsd
    pop esi
    ret 12


//------------------------------------------------------------------------------
HalReadWritePCISpace:                       // Bus, device and 32 times its function, Register, address, Size, 1: write
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov eax, [ebp+12]
    mov ecx, eax
    and eax, $1f
    shl eax, 11
    and ecx, $e0
    shl ecx, 3
    or eax, ecx
    mov ecx, [ebp+8]
    shl ecx, 16
    or eax, ecx
    or eax, $80000000
    mov ebx, eax
    add ebx, [ebp+16]                       // ebx = address
    mov esi, [ebp+20]
    mov edi, [ebp+24]                       // edi = bytes
    pushfd
    cli

    HalReadWritePCISpace.next:
        test edi, edi
        je :HalReadWritePCISpace.end

        mov eax, ebx
        and eax, $fffffffc
        mov dx, :Port.PciAddress
        out dx, eax
        mov edx, ebx
        and edx, 3
        jne :HalReadWritePCISpace.part
        cmp edi, 4
        jb :HalReadWritePCISpace.part

        mov dx, :Port.PciData
        cmp byte ptr [ebp+28], 0
        jne :HalReadWritePCISpace.write

        in eax, dx
        mov [esi], eax
        jmp :HalReadWritePCISpace.four

    HalReadWritePCISpace.write:
        mov eax, [esi]
        out dx, eax

    HalReadWritePCISpace.four:
        mov ecx, 4
        jmp :HalReadWritePCISpace.on

    HalReadWritePCISpace.part:
        add edx, :Port.PciData
        mov ecx, 1
        test edx, 1
        jne :HalReadWritePCISpace.byte
        cmp edi, 2
        jb :HalReadWritePCISpace.byte

        inc ecx
        cmp byte ptr [ebp+28], 0
        jne :HalReadWritePCISpace.writeTwo

        in ax, dx
        mov [esi], ax
        jmp :HalReadWritePCISpace.on

    HalReadWritePCISpace.writeTwo:
        mov ax, [esi]
        out dx, ax
        jmp :HalReadWritePCISpace.on

    HalReadWritePCISpace.byte:
        cmp byte ptr [ebp+28], 0
        jne :HalReadWritePCISpace.writeByte

        in al, dx
        mov [esi], al
        jmp :HalReadWritePCISpace.on

    HalReadWritePCISpace.writeByte:
        mov al, [esi]
        out dx, al

    HalReadWritePCISpace.on:
        add ebx, ecx
        add esi, ecx
        sub edi, ecx
        jmp :HalReadWritePCISpace.next

    HalReadWritePCISpace.end:
        popfd
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 24


//------------------------------------------------------------------------------
HalWriteSMCScratchRegister:                 // Number: the SMC keeps it over a restart. Gives the status
    push dword ptr [esp+4]
    push 0
    push $1b
    push $20
    call :HalWriteSMBusValue
    ret 4


//==============================================================================
// Processes, files
//==============================================================================

KeSetPriorityProcess:                       // Process, Priority. Gives the old one
    push ebx
    push esi
    push edi
    push ebp
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ebx, [esp+24]
    mov edi, [esp+28]
    mov ebp, [ebx+:Process.Priority]
    mov [ebx+:Process.Priority], edi
    sub edi, ebp                            // edi = difference
    lea esi, [ebx+:Process.Threads]

    KeSetPriorityProcess.next:              // its threads keep their distance
        mov esi, [esi]
        lea eax, [ebx+:Process.Threads]
        cmp esi, eax
        je :KeSetPriorityProcess.end

        mov ecx, esi
        sub ecx, :Th.ListEntry
        movsx edx, byte ptr [ecx+:Th.BasePriority]
        add edx, edi
        cmp byte ptr [ecx+:Th.Saturation], 0
        je :KeSetPriorityProcess.limit

        sub edx, edi

    KeSetPriorityProcess.limit:
        cmp edx, 1
        jge :KeSetPriorityProcess.most

        mov edx, 1

    KeSetPriorityProcess.most:
        cmp edx, 31
        jle :KeSetPriorityProcess.set

        mov edx, 31

    KeSetPriorityProcess.set:
        mov [ecx+:Th.BasePriority], dl
        call :SetPriority
        jmp :KeSetPriorityProcess.next

    KeSetPriorityProcess.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebp
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
FscInvalidateIdleBlocks:                    // Files are read from the disk again
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    xor ecx, ecx
    mov edx, $ffffffff
    call :DropBlocks
    push :K.DriveLock
    call :RtlLeaveCriticalSectionAndRegion
    ret


//==============================================================================
// Debugger: there is none
//==============================================================================

DbgPrompt:                                  // Text, address for the answer, Size. Gives its length
    xor eax, eax
    ret 12


//------------------------------------------------------------------------------
DbgLoadImageSymbols:                        // Name, address, Process
DbgUnLoadImageSymbols:
    xor eax, eax
    ret 12


//------------------------------------------------------------------------------
RtlAssert:                                  // Condition, File, Line, Text: the program goes on
    ret 16


//------------------------------------------------------------------------------
RtlRip:                                     // Function, Condition, Text: the program goes on
    ret 12


//------------------------------------------------------------------------------
MmDbgQueryAvailablePages:
    mov eax, [:K.FreePages]
    ret


//------------------------------------------------------------------------------
MmDbgWriteCheck:                            // address, address for what MmDbgReleaseAddress needs. Gives the address if it can be written now, or 0
    mov ecx, [esp+4]
    call :GetPte
    test eax, eax
    je :MmDbgWriteCheck.none
    test byte ptr [eax], 1
    je :MmDbgWriteCheck.none

    mov ecx, [eax]
    mov edx, [esp+8]
    mov [edx], ecx
    or dword ptr [eax], 2
    mov eax, [esp+4]
    invlpg [eax]
    ret 8

    MmDbgWriteCheck.none:
        xor eax, eax
        ret 8


//------------------------------------------------------------------------------
MmDbgReleaseAddress:                        // address, address of what MmDbgWriteCheck left
    mov ecx, [esp+4]
    call :GetPte
    test eax, eax
    je :MmDbgReleaseAddress.end

    mov edx, [esp+8]
    mov edx, [edx]
    mov [eax], edx
    mov eax, [esp+4]
    invlpg [eax]

    MmDbgReleaseAddress.end:
        ret 8


//==============================================================================
// The stack
//==============================================================================

RtlGetCallersAddress:                       // addresses for who called the function that asks, and who called that one
    mov edx, [ebp+4]                        // ebp is that function's
    mov ecx, [esp+4]
    mov [ecx], edx
    mov edx, [ebp]
    xor eax, eax
    cmp edx, ebp
    jbe :RtlGetCallersAddress.end
    cmp edx, [:Pcr.StackBase]
    jae :RtlGetCallersAddress.end

    mov eax, [edx+4]

    RtlGetCallersAddress.end:
        mov ecx, [esp+8]
        mov [ecx], eax
        ret 8


//------------------------------------------------------------------------------
RtlWalkFrameChain:                          // address for the callers, Count, Flags. Gives how many there are
    push esi
    xor eax, eax
    mov ecx, [esp+8]
    mov edx, ebp
    mov esi, esp                            // esi = the frame must be above it

    RtlWalkFrameChain.next:
        cmp eax, [esp+12]
        jae :RtlWalkFrameChain.end
        cmp edx, esi
        jbe :RtlWalkFrameChain.end
        test dl, 3
        jne :RtlWalkFrameChain.end

        lea esi, [edx+8]
        cmp esi, [:Pcr.StackBase]
        ja :RtlWalkFrameChain.end

        mov esi, [edx+4]
        test esi, esi
        je :RtlWalkFrameChain.end

        mov [ecx+eax*4], esi
        inc eax
        mov esi, edx
        mov edx, [edx]
        jmp :RtlWalkFrameChain.next

    RtlWalkFrameChain.end:
        pop esi
        ret 12


//------------------------------------------------------------------------------
RtlCaptureStackBackTrace:                   // how many to leave out, Count, address for the callers, address for their sum or 0. Gives how many
    push ebx
    push esi
    push edi
    sub esp, 128                            // 32 callers
    mov eax, esp
    mov ebx, [esp+144]
    mov ecx, ebx
    add ecx, [esp+148]
    cmp ecx, 32
    jbe :RtlCaptureStackBackTrace.walk

    mov ecx, 32

    RtlCaptureStackBackTrace.walk:
        push 0
        push ecx
        push eax
        call :RtlWalkFrameChain
        xor edx, edx                        // edx = sum
        sub eax, ebx
        ja :RtlCaptureStackBackTrace.copy

        xor eax, eax

    RtlCaptureStackBackTrace.copy:
        lea esi, [esp+ebx*4]
        mov edi, [esp+152]
        mov ecx, eax

    RtlCaptureStackBackTrace.next:
        dec ecx
        js :RtlCaptureStackBackTrace.end

        mov ebx, [esi]
        mov [edi], ebx
        add edx, ebx
        add esi, 4
        add edi, 4
        jmp :RtlCaptureStackBackTrace.next

    RtlCaptureStackBackTrace.end:
        mov ecx, [esp+156]
        test ecx, ecx
        je :RtlCaptureStackBackTrace.done

        mov [ecx], edx

    RtlCaptureStackBackTrace.done:
        add esp, 128
        pop edi
        pop esi
        pop ebx
        ret 16


//------------------------------------------------------------------------------
RtlCaptureContext:                          // address for the registers of the function that asks, as its caller sees them
    push eax
    pushfd
    mov eax, [esp+12]
    pop dword ptr [eax+:Ctx.Eflags]
    pop dword ptr [eax+:Ctx.Eax]
    mov dword ptr [eax+:Ctx.Ss], $10
    mov [eax+:Ctx.Ecx], ecx
    mov [eax+:Ctx.Edi], edi
    mov ecx, [ebp]
    mov [eax+:Ctx.Ebx], ebx
    mov [eax+:Ctx.Ebp], ecx
    mov [eax+:Ctx.Esi], esi
    lea ecx, [ebp+8]
    mov [eax+:Ctx.Edx], edx
    mov [eax+:Ctx.Esp], ecx
    mov dword ptr [eax+:Ctx.Cs], $08
    mov ecx, [ebp+4]
    mov dword ptr [eax], $00010007
    mov [eax+:Ctx.Eip], ecx
    mov ecx, [eax+:Ctx.Ecx]
    ret 4


//==============================================================================
// Tables
//==============================================================================

memalign quad

PhyState:
    .word 0

ObpObjectHandleTable:                       // handles, first free one, next that needs memory, table of tables of 64
    .word 0, 0, $1004, :HandleTables

HandleTables:                               // handle 0 is none, so all are one word lower
    .word :Kernel.Handles-4, :Kernel.Handles+$0fc, :Kernel.Handles+$1fc, :Kernel.Handles+$2fc
    .word :Kernel.Handles+$3fc, :Kernel.Handles+$4fc, :Kernel.Handles+$5fc, :Kernel.Handles+$6fc
    .word :Kernel.Handles+$7fc, :Kernel.Handles+$8fc, :Kernel.Handles+$9fc, :Kernel.Handles+$afc
    .word :Kernel.Handles+$bfc, :Kernel.Handles+$cfc, :Kernel.Handles+$dfc, :Kernel.Handles+$efc

MmGlobalData:                               // for a debugger: only the number of free pages is as it expects
    .word :NoData, :NoData, :K.FreePages, :NoData, :NoData, :NoData, :NoData, :NoData

NoData:
IdexChannelObject:                          // programs may look, but the kernel does not use it
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

XboxEEPROMKey:                              // no key: it is not public
    .word 0, 0, 0, 0

XboxLANKey:                                 // filled in by MakeTitleKeys, for each program
    .word 0, 0, 0, 0

XboxSignatureKey:
    .word 0, 0, 0, 0

XboxAlternateSignatureKeys:
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
