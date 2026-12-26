/*******************************************************************************
 Kernel - interrupt levels (IRQL) and DPCs

 A level is a number in the processor block. An interrupt that comes while the
 level is not below its own turns its line off and leaves a bit in K.Pending;
 lowering the level runs what waits there.

 0 normal, 1 APCs, 2 DPCs and the choice of threads, 26 - n interrupt line n,
 28 the timer on line 0.
 ******************************************************************************/

processor x86


//==============================================================================
// Changing the level
//==============================================================================

KfRaiseIrql:                                // cl = new level. Gives the old one
    movzx eax, byte ptr [:Pcr.Irql]
    mov [:Pcr.Irql], cl
    ret


//------------------------------------------------------------------------------
KeRaiseIrqlToDpcLevel:
    movzx eax, byte ptr [:Pcr.Irql]
    mov byte ptr [:Pcr.Irql], 2
    ret


//------------------------------------------------------------------------------
KeRaiseIrqlToSynchLevel:
    movzx eax, byte ptr [:Pcr.Irql]
    mov byte ptr [:Pcr.Irql], 28
    ret


//------------------------------------------------------------------------------
KeGetCurrentIrql:
    movzx eax, byte ptr [:Pcr.Irql]
    ret


//------------------------------------------------------------------------------
// A thread that became ready left the bit of level 2, so this also switches
//------------------------------------------------------------------------------
KiUnlockDispatcherDatabase:
KfLowerIrql:                                // cl = new level
    mov [:Pcr.Irql], cl
    mov eax, [:K.Pending]
    shr eax, cl
    shr eax, 1
    jne :KfLowerIrql.pending

    ret

    KfLowerIrql.pending:
        pushfd
        cli
        call :RunPending
        popfd
        ret


//------------------------------------------------------------------------------
// Runs everything that waits for a level above the present one. Interrupts are off.
//------------------------------------------------------------------------------
RunPending:
    mov eax, [:K.Pending]
    bsr ecx, eax
    je :RunPending.end

    cmp cl, [:Pcr.Irql]
    jbe :RunPending.end

    btr dword ptr [:K.Pending], ecx
    movzx eax, byte ptr [:Pcr.Irql]
    push eax
    mov [:Pcr.Irql], cl
    cmp ecx, 2
    je :RunPending.dispatch
    ja :RunPending.line

    call :DeliverKernelApcs
    jmp :RunPending.next

    RunPending.dispatch:
        call :Dispatch
        jmp :RunPending.next

    RunPending.line:
        neg ecx
        add ecx, 26
        jns :RunPending.run

        xor ecx, ecx                        // level 28: line 0

    RunPending.run:                         // the line stays off until its device was served
        push ecx
        sti
        call :RunLine
        cli
        pop ecx
        call :EnableLine

    RunPending.next:
        cli
        pop eax
        mov [:Pcr.Irql], al
        jmp :RunPending

    RunPending.end:
        ret


//==============================================================================
// Interrupts that programs ask for
//==============================================================================

HalRequestSoftwareInterrupt:                // cl = level
    movzx ecx, cl
    bts dword ptr [:K.Pending], ecx
    mov cl, [:Pcr.Irql]
    jmp :KfLowerIrql


//------------------------------------------------------------------------------
HalClearSoftwareInterrupt:                  // cl = level
    movzx ecx, cl
    btr dword ptr [:K.Pending], ecx
    ret


//==============================================================================
// DPCs: functions that an interrupt leaves for level 2
//==============================================================================

KeInitializeDpc:                            // Dpc, Routine, Context
    mov eax, [esp+4]
    mov edx, [esp+8]
    mov ecx, [esp+12]
    mov dword ptr [eax], $13
    mov [eax+:Dpc.Routine], edx
    mov [eax+:Dpc.Context], ecx
    ret 12


//------------------------------------------------------------------------------
KeInsertQueueDpc:                           // Dpc, Argument1, Argument2
    pushfd
    cli
    mov ecx, [esp+8]
    xor eax, eax
    cmp byte ptr [ecx+:Dpc.Inserted], 0
    jne :KeInsertQueueDpc.end

    mov byte ptr [ecx+:Dpc.Inserted], 1
    mov eax, [esp+12]
    mov [ecx+:Dpc.Argument1], eax
    mov eax, [esp+16]
    mov [ecx+:Dpc.Argument2], eax
    lea edx, [ecx+:Dpc.Entry]
    mov ecx, :K.DpcList
    call :InsertTail
    popfd
    mov cl, 2
    call :HalRequestSoftwareInterrupt
    mov eax, 1
    ret 12

    KeInsertQueueDpc.end:
        popfd
        ret 12


//------------------------------------------------------------------------------
KeRemoveQueueDpc:                           // Dpc
    pushfd
    cli
    mov ecx, [esp+8]
    movzx eax, byte ptr [ecx+:Dpc.Inserted]
    test eax, eax
    je :KeRemoveQueueDpc.end

    mov byte ptr [ecx+:Dpc.Inserted], 0
    add ecx, :Dpc.Entry
    call :Unlink
    mov eax, 1

    KeRemoveQueueDpc.end:
        popfd
        ret 4


//------------------------------------------------------------------------------
KeIsExecutingDpc:
    mov eax, [:K.DpcActive]
    ret


//------------------------------------------------------------------------------
// Level 2: timers that are due, DPCs, the end of a thread's turn, and then the
// switch to another thread if there is a better one. DPCs have their own stack.
//------------------------------------------------------------------------------
Dispatch:
    push ebx
    mov ebx, esp
    mov esp, :Kernel.DpcStackEnd
    mov dword ptr [:K.DpcActive], 1

    Dispatch.next:
        sti
        cmp dword ptr [:K.TimerDue], 0
        je :Dispatch.dpc

        call :ExpireTimers

    Dispatch.dpc:
        cli
        mov ecx, [:K.DpcList]
        cmp ecx, :K.DpcList
        je :Dispatch.done

        call :Unlink
        sub ecx, :Dpc.Entry
        mov byte ptr [ecx+:Dpc.Inserted], 0
        push dword ptr [ecx+:Dpc.Argument2]
        push dword ptr [ecx+:Dpc.Argument1]
        push dword ptr [ecx+:Dpc.Context]
        push ecx
        sti
        call dword ptr [ecx+:Dpc.Routine]
        jmp :Dispatch.next

    Dispatch.done:
        mov dword ptr [:K.DpcActive], 0
        mov esp, ebx
        sti

    cmp dword ptr [:K.QuantumEnd], 0
    je :Dispatch.switch

    mov dword ptr [:K.QuantumEnd], 0
    mov ebx, [:Pcr.Thread]
    mov dword ptr [ebx+:Th.Quantum], 60
    cmp dword ptr [:Pcr.Next], 0            // its turn is over also when a better thread runs first
    jne :Dispatch.turn

    movsx ecx, byte ptr [ebx+:Th.Priority]  // the turn goes to threads of the same priority
    call :TakeReady
    test eax, eax
    je :Dispatch.end

    mov [:Pcr.Next], eax

    Dispatch.turn:
        mov ecx, ebx
        xor edx, edx                        // to the end of the line
        jmp :Dispatch.queue

    Dispatch.switch:
        cmp dword ptr [:Pcr.Next], 0
        je :Dispatch.end

        mov ecx, [:Pcr.Thread]
        mov edx, 1                          // its turn was not over: to the front

    Dispatch.queue:
        call :QueueReady
        mov ecx, [:Pcr.Next]
        call :SwitchTo

    Dispatch.end:
        pop ebx
        ret


//==============================================================================
// Lists: two pointers, to the next and the previous entry
//==============================================================================

InsertTail:                                 // ecx = list, edx = entry. Changes eax
    mov eax, [ecx+4]
    mov [edx], ecx
    mov [edx+4], eax
    mov [eax], edx
    mov [ecx+4], edx
    ret


//------------------------------------------------------------------------------
InsertHead:                                 // ecx = list, edx = entry. Changes eax
    mov eax, [ecx]
    mov [edx], eax
    mov [edx+4], ecx
    mov [eax+4], edx
    mov [ecx], edx
    ret


//------------------------------------------------------------------------------
Unlink:                                     // ecx = entry. Changes eax, edx
    mov eax, [ecx]
    mov edx, [ecx+4]
    mov [edx], eax
    mov [eax+4], edx
    ret


//------------------------------------------------------------------------------
InitList:                                   // ecx = list
    mov [ecx], ecx
    mov [ecx+4], ecx
    ret
