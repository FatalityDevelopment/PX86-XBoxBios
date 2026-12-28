/*******************************************************************************
 Kernel - APCs: functions that run in a certain thread

 Those of the kernel mode run as soon as their thread does, those of the user
 mode when their thread waits and lets them.
 ******************************************************************************/

processor x86


//==============================================================================
// Making and queueing
//==============================================================================

KeInitializeApc:                            // Apc, Thread, KernelRoutine, RundownRoutine, NormalRoutine, Mode, Context
    mov ecx, [esp+4]
    mov dword ptr [ecx], $12
    mov eax, [esp+8]
    mov [ecx+:Apc.Thread], eax
    mov eax, [esp+12]
    mov [ecx+:Apc.KernelRoutine], eax
    mov eax, [esp+16]
    mov [ecx+:Apc.RundownRoutine], eax
    mov eax, [esp+20]
    mov [ecx+:Apc.NormalRoutine], eax
    mov dword ptr [ecx+:Apc.Context], 0
    test eax, eax
    je :KeInitializeApc.end                 // only the kernel routine: always kernel mode

    mov al, [esp+24]
    mov [ecx+:Apc.Mode], al
    mov eax, [esp+28]
    mov [ecx+:Apc.Context], eax

    KeInitializeApc.end:
        ret 28


//------------------------------------------------------------------------------
KeInsertQueueApc:                           // Apc, Argument1, Argument2, Increment. Gives 0 if it cannot be queued
    push ebx
    push esi
    push edi
    call :KeRaiseIrqlToDpcLevel
    mov edi, eax
    mov ebx, [esp+16]
    mov esi, [ebx+:Apc.Thread]
    xor eax, eax
    cmp byte ptr [esi+:Th.ApcQueueable], 0
    je :KeInsertQueueApc.end
    cmp byte ptr [ebx+:Apc.Inserted], 0
    jne :KeInsertQueueApc.end

    mov eax, [esp+20]
    mov [ebx+:Apc.Argument1], eax
    mov eax, [esp+24]
    mov [ebx+:Apc.Argument2], eax
    call :InsertApc
    mov eax, 1

    KeInsertQueueApc.end:
        push eax
        mov ecx, edi
        call :KfLowerIrql
        pop eax
        pop edi
        pop esi
        pop ebx
        ret 16


//------------------------------------------------------------------------------
InsertApc:                                  // ebx = APC, esi = its thread. Level 2
    mov byte ptr [ebx+:Apc.Inserted], 1
    lea edx, [ebx+:Apc.Entry]
    cmp byte ptr [ebx+:Apc.Mode], 0
    jne :InsertApc.user

    lea ecx, [esi+:Th.KernelApcs]
    cmp dword ptr [ebx+:Apc.NormalRoutine], 0
    jne :InsertApc.last

    call :InsertHead                        // special ones come before the others
    jmp :InsertApc.kernel

    InsertApc.last:
        call :InsertTail

    InsertApc.kernel:
        mov byte ptr [esi+:Th.KernelApcPending], 1
        cmp esi, [:Pcr.Thread]
        jne :InsertApc.waiting

        bts dword ptr [:K.Pending], 1
        ret

    InsertApc.waiting:                      // out of its wait, which begins again after it
        cmp byte ptr [esi+:Th.State], 5
        jne :InsertApc.end
        cmp byte ptr [esi+:Th.WaitIrql], 0
        jne :InsertApc.end
        cmp dword ptr [ebx+:Apc.NormalRoutine], 0
        je :InsertApc.wake
        cmp dword ptr [esi+:Th.ApcDisable], 0
        jne :InsertApc.end
        cmp byte ptr [esi+:Th.ApcInProgress], 0
        jne :InsertApc.end

    InsertApc.wake:
        mov ecx, esi
        mov edx, $100
        jmp :EndWait

    InsertApc.user:
        lea ecx, [esi+:Th.UserApcs]
        call :InsertTail
        cmp byte ptr [esi+:Th.State], 5
        jne :InsertApc.end
        cmp byte ptr [esi+:Th.WaitMode], 1
        jne :InsertApc.end
        cmp byte ptr [esi+:Th.Alertable], 0
        je :InsertApc.end

        mov byte ptr [esi+:Th.UserApcPending], 1
        mov ecx, esi
        mov edx, $c0
        jmp :EndWait

    InsertApc.end:
        ret


//==============================================================================
// Running them
//==============================================================================

//------------------------------------------------------------------------------
// Those of the present thread, from RunPending at level 1
//------------------------------------------------------------------------------
DeliverKernelApcs:
    push ebx
    push esi
    mov esi, [:Pcr.Thread]
    sti

    DeliverKernelApcs.next:
        mov cl, 2
        mov [:Pcr.Irql], cl
        mov byte ptr [esi+:Th.KernelApcPending], 0
        mov ebx, [esi+:Th.KernelApcs]
        lea eax, [esi+:Th.KernelApcs]
        cmp ebx, eax
        je :DeliverKernelApcs.end

        sub ebx, :Apc.Entry
        cmp dword ptr [ebx+:Apc.NormalRoutine], 0
        je :DeliverKernelApcs.run
        cmp byte ptr [esi+:Th.ApcInProgress], 0
        jne :DeliverKernelApcs.end
        cmp dword ptr [esi+:Th.ApcDisable], 0
        jne :DeliverKernelApcs.end

    DeliverKernelApcs.run:
        call :TakeApc
        push dword ptr [ebx+:Apc.Argument2]
        push dword ptr [ebx+:Apc.Argument1]
        push dword ptr [ebx+:Apc.Context]
        push dword ptr [ebx+:Apc.NormalRoutine]
        mov cl, 1
        call :KfLowerIrql
        call :KernelRoutine
        cmp dword ptr [esp], 0
        je :DeliverKernelApcs.special

        mov byte ptr [esi+:Th.ApcInProgress], 1
        xor ecx, ecx
        call :KfLowerIrql
        pop eax
        call eax                            // its three arguments are next on the stack
        mov byte ptr [:Pcr.Irql], 1
        mov byte ptr [esi+:Th.ApcInProgress], 0
        jmp :DeliverKernelApcs.next

    DeliverKernelApcs.special:
        add esp, 16
        jmp :DeliverKernelApcs.next

    DeliverKernelApcs.end:
        mov cl, 1
        call :KfLowerIrql
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
// Those that the thread let in with its wait. Level 0
//------------------------------------------------------------------------------
DeliverUserApcs:
    push ebx
    push esi
    mov esi, [:Pcr.Thread]

    DeliverUserApcs.next:
        call :KeRaiseIrqlToDpcLevel
        mov byte ptr [esi+:Th.UserApcPending], 0
        mov ebx, [esi+:Th.UserApcs]
        lea eax, [esi+:Th.UserApcs]
        cmp ebx, eax
        je :DeliverUserApcs.end

        sub ebx, :Apc.Entry
        call :TakeApc
        push dword ptr [ebx+:Apc.Argument2]
        push dword ptr [ebx+:Apc.Argument1]
        push dword ptr [ebx+:Apc.Context]
        push dword ptr [ebx+:Apc.NormalRoutine]
        mov cl, 1
        call :KfLowerIrql
        call :KernelRoutine
        xor ecx, ecx
        call :KfLowerIrql
        pop eax
        test eax, eax
        je :DeliverUserApcs.skip

        call eax
        jmp :DeliverUserApcs.next

    DeliverUserApcs.skip:
        add esp, 12
        jmp :DeliverUserApcs.next

    DeliverUserApcs.end:
        xor ecx, ecx
        call :KfLowerIrql
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
TakeApc:                                    // ebx = APC, out of its list
    mov byte ptr [ebx+:Apc.Inserted], 0
    lea ecx, [ebx+:Apc.Entry]
    jmp :Unlink


//------------------------------------------------------------------------------
// Calls it with the addresses of the four values that are on the caller's stack
//------------------------------------------------------------------------------
KernelRoutine:                              // ebx = APC
    lea eax, [esp+4]
    lea ecx, [eax+12]
    push ecx
    lea ecx, [eax+8]
    push ecx
    lea ecx, [eax+4]
    push ecx
    push eax
    push ebx
    call dword ptr [ebx+:Apc.KernelRoutine]
    ret


//------------------------------------------------------------------------------
// The present thread ends: its APCs get their rundown routine
//------------------------------------------------------------------------------
RundownApcs:
    push ebx
    push esi
    push edi
    mov esi, [:Pcr.Thread]

    RundownApcs.next:
        call :KeRaiseIrqlToDpcLevel
        mov edi, eax
        mov byte ptr [esi+:Th.ApcQueueable], 0
        lea eax, [esi+:Th.UserApcs]
        mov ebx, [eax]
        cmp ebx, eax
        je :RundownApcs.end

        sub ebx, :Apc.Entry
        call :TakeApc
        mov ecx, edi
        call :KfLowerIrql
        mov eax, [ebx+:Apc.RundownRoutine]
        test eax, eax
        je :RundownApcs.free

        push ebx
        call eax
        jmp :RundownApcs.next

    RundownApcs.free:
        push ebx
        call :ExFreePool
        jmp :RundownApcs.next

    RundownApcs.end:
        mov ecx, edi
        call :KfLowerIrql
        pop edi
        pop esi
        pop ebx
        ret


//==============================================================================
// Regions that kernel APCs stay out of
//==============================================================================

KeEnterCriticalRegion:                      // changes only eax
    mov eax, [:Pcr.Thread]
    dec dword ptr [eax+:Th.ApcDisable]
    ret


//------------------------------------------------------------------------------
KeLeaveCriticalRegion:
    mov edx, [:Pcr.Thread]
    add dword ptr [edx+:Th.ApcDisable], 1
    jne :KeLeaveCriticalRegion.end

    mov eax, [edx+:Th.KernelApcs]           // the first one, or the list itself
    sub eax, edx
    cmp eax, :Th.KernelApcs
    je :KeLeaveCriticalRegion.end

    mov ecx, 1
    mov [edx+:Th.KernelApcPending], cl
    call :HalRequestSoftwareInterrupt

    KeLeaveCriticalRegion.end:
        ret


//==============================================================================
// APCs of programs
//==============================================================================

NtQueueApcThread:                           // Handle, Routine, Context, Argument1, Argument2
    push ebx
    push esi
    mov ecx, [esp+12]
    mov edx, :PsThreadObjectType
    call :Reference
    test eax, eax
    js :NtQueueApcThread.end

    mov esi, ecx
    push $28
    call :ExAllocatePool
    mov ebx, eax
    mov eax, $c0000017
    test ebx, ebx
    je :NtQueueApcThread.done

    push dword ptr [esp+20]                 // context
    push 1
    push dword ptr [esp+24]                 // routine
    push 0
    push :FreeApc
    push esi
    push ebx
    call :KeInitializeApc
    mov ecx, [esp+24]
    mov edx, [esp+28]
    push 0
    push edx
    push ecx
    push ebx
    call :KeInsertQueueApc
    test eax, eax
    mov eax, 0
    jne :NtQueueApcThread.done

    push ebx
    call :ExFreePool
    mov eax, $c0000001

    NtQueueApcThread.done:
        push eax
        mov ecx, esi
        call :ObfDereferenceObject
        pop eax

    NtQueueApcThread.end:
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
FreeApc:                                    // Apc, addresses of routine, context and arguments
    push dword ptr [esp+4]
    call :ExFreePool
    ret 20


//------------------------------------------------------------------------------
// For APCs of files: context is the program's function
//------------------------------------------------------------------------------
NtUserIoApcDispatcher:                      // Context, IoStatus, Reserved
    mov ecx, [esp+8]
    mov eax, [ecx]
    xor edx, edx
    test eax, eax
    js :NtUserIoApcDispatcher.failed

    mov edx, [ecx+4]                        // bytes
    xor eax, eax
    jmp :NtUserIoApcDispatcher.call

    NtUserIoApcDispatcher.failed:
        push eax
        call :RtlNtStatusToDosError
        xor edx, edx
        mov ecx, [esp+8]

    NtUserIoApcDispatcher.call:
        push ecx
        push edx
        push eax
        call dword ptr [esp+16]
        ret 12
