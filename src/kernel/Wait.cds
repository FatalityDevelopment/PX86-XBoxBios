/*******************************************************************************
 Kernel - waiting for objects
 ******************************************************************************/

processor x86


//==============================================================================
// Objects
//==============================================================================

IsSignaled:                                 // ecx = object, edx = thread that asks
    xor eax, eax
    cmp dword ptr [ecx+:Obj.Signal], 0
    jg :IsSignaled.yes

    cmp byte ptr [ecx], 2                   // a mutant is free for its owner
    jne :IsSignaled.end
    cmp [ecx+:Mutant.Owner], edx
    jne :IsSignaled.end

    IsSignaled.yes:
        inc eax

    IsSignaled.end:
        ret


//------------------------------------------------------------------------------
// The wait of a thread is over because of this object: takes from it what the
// thread gets. The result is $80 for a mutant whose owner ended without a release.
//------------------------------------------------------------------------------
Satisfy:                                    // ecx = object, edx = thread
    mov al, [ecx]
    and al, 7                               // 9, a timer for one thread, is like 1, an event for one
    cmp al, 1
    je :Satisfy.event
    cmp al, 5
    je :Satisfy.semaphore
    cmp al, 4                               // a queue: the thread gets one of its entries
    je :Satisfy.semaphore
    cmp al, 2
    je :Satisfy.mutant

    Satisfy.end:
        xor eax, eax
        ret

    Satisfy.event:
        mov dword ptr [ecx+:Obj.Signal], 0
        jmp :Satisfy.end

    Satisfy.semaphore:
        dec dword ptr [ecx+:Obj.Signal]
        jmp :Satisfy.end

    Satisfy.mutant:
        dec dword ptr [ecx+:Obj.Signal]
        jne :Satisfy.end

        mov [ecx+:Mutant.Owner], edx
        push ecx
        lea eax, [edx+:Th.Mutants]
        lea edx, [ecx+:Mutant.Entry]
        mov ecx, eax
        call :InsertTail
        pop ecx
        xor eax, eax
        cmp byte ptr [ecx+:Mutant.Abandoned], 0
        je :Satisfy.end

        mov byte ptr [ecx+:Mutant.Abandoned], 0
        mov eax, $80
        ret


//------------------------------------------------------------------------------
// An object was signaled: ends the waits that can end now. Level 2.
//------------------------------------------------------------------------------
WaitTest:                                   // ecx = object
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx

    WaitTest.again:
        mov esi, [ebx+:Obj.Waiting]

    WaitTest.next:
        lea eax, [ebx+:Obj.Waiting]
        cmp esi, eax
        je :WaitTest.end
        cmp dword ptr [ebx+:Obj.Signal], 0
        jle :WaitTest.end

        cmp word ptr [esi+:Block.Type], 0
        je :WaitTest.all

        mov ecx, ebx
        mov edx, [esi+:Block.Thread]
        call :Satisfy
        movzx edx, word ptr [esi+:Block.Key]
        add edx, eax
        mov ecx, [esi+:Block.Thread]
        call :EndWait
        jmp :WaitTest.again

    WaitTest.all:                           // are the thread's other objects signaled too?
        mov edi, esi

    WaitTest.check:
        cmp word ptr [edi+:Block.Key], $102
        je :WaitTest.checked

        mov ecx, [edi+:Block.Object]
        mov edx, [edi+:Block.Thread]
        call :IsSignaled
        test eax, eax
        je :WaitTest.skip

    WaitTest.checked:
        mov edi, [edi+:Block.Next]
        cmp edi, esi
        jne :WaitTest.check

        xor ebp, ebp

    WaitTest.take:
        cmp word ptr [edi+:Block.Key], $102
        je :WaitTest.taken

        mov ecx, [edi+:Block.Object]
        mov edx, [edi+:Block.Thread]
        call :Satisfy
        or ebp, eax

    WaitTest.taken:
        mov edi, [edi+:Block.Next]
        cmp edi, esi
        jne :WaitTest.take

        mov ecx, [esi+:Block.Thread]
        mov edx, ebp
        call :EndWait
        jmp :WaitTest.again

    WaitTest.skip:
        mov esi, [esi]
        jmp :WaitTest.next

    WaitTest.end:
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
EndWait:                                    // ecx = waiting thread, edx = result
    push ebx
    push esi
    mov ebx, ecx
    mov [ebx+:Th.WaitStatus], edx
    mov esi, [ebx+:Th.WaitBlocks]

    EndWait.next:
        mov ecx, esi
        call :Unlink
        mov esi, [esi+:Block.Next]
        cmp esi, [ebx+:Th.WaitBlocks]
        jne :EndWait.next

    lea ecx, [ebx+:Th.Timer]
    cmp byte ptr [ecx+:Obj.Inserted], 0
    je :EndWait.ready

    call :RemoveTimer

    EndWait.ready:
        mov ecx, ebx
        call :ReadyThread
        pop esi
        pop ebx
        ret


//==============================================================================
// Waiting
//==============================================================================

KeWaitForSingleObject:                      // Object, Reason, Mode, Alertable, Timeout
    push ebp
    mov ebp, esp
    lea edx, [ebp+8]                        // the object, and what comes behind it
    xor eax, eax
    push eax
    push dword ptr [edx+16]
    push dword ptr [edx+12]
    push dword ptr [edx+8]
    push dword ptr [edx+4]
    push 1
    push edx
    push 1
    call :KeWaitForMultipleObjects
    pop ebp
    ret 20


//------------------------------------------------------------------------------
KeDelayExecutionThread:                     // Mode, Alertable, Interval
    push ebp
    mov ebp, esp
    mov eax, [ebp+16]
    mov ecx, [eax]
    or ecx, [eax+4]
    or cl, [ebp+12]                         // a wait that APCs may end is more than a turn given away
    test ecx, ecx
    je :KeDelayExecutionThread.yield

    push 0
    push eax
    push dword ptr [ebp+12]
    push dword ptr [ebp+8]
    push 4
    push 1
    push 0
    push 0
    call :KeWaitForMultipleObjects
    cmp eax, $102                           // that the time is over is no error here
    jne :KeDelayExecutionThread.end

    xor eax, eax

    KeDelayExecutionThread.end:
        pop ebp
        ret 12

    KeDelayExecutionThread.yield:
        call :NtYieldExecution
        pop ebp
        ret 12


//------------------------------------------------------------------------------
// The wait blocks are on the stack, so the caller's are not needed.
//------------------------------------------------------------------------------
KeWaitForMultipleObjects:                   // Count, Objects, Type, Reason, Mode, Alertable, Timeout, Blocks
    push ebp
    mov ebp, esp
    sub esp, 12                             // time it is due (8), wait blocks
    push ebx
    push esi
    push edi
    mov eax, [ebp+8]
    imul eax, eax, $18
    sub esp, eax
    mov [ebp-12], esp

    mov ebx, [:Pcr.Thread]
    cmp byte ptr [ebx+:Th.WaitNext], 0      // left at level 2 by KeSetEvent and others?
    mov byte ptr [ebx+:Th.WaitNext], 0
    jne :Wait.raised

    call :KeRaiseIrqlToDpcLevel
    mov [ebx+:Th.WaitIrql], al

    Wait.raised:
        mov ecx, [ebp+32]
        test ecx, ecx
        je :Wait.again

        call :DueTime
        mov [ebp-8], eax
        mov [ebp-4], edx

    Wait.again:
        cmp byte ptr [ebx+:Th.KernelApcPending], 0
        je :Wait.test
        cmp byte ptr [ebx+:Th.WaitIrql], 0
        jne :Wait.test
        cmp dword ptr [ebx+:Th.ApcDisable], 0
        jne :Wait.test
        cmp byte ptr [ebx+:Th.ApcInProgress], 0
        jne :Wait.test

        bts dword ptr [:K.Pending], 1       // APCs first
        xor ecx, ecx
        call :KfLowerIrql
        call :KeRaiseIrqlToDpcLevel
        mov [ebx+:Th.WaitIrql], al
        jmp :Wait.again

    Wait.test:
        xor esi, esi
        mov edi, [ebp+12]
        cmp dword ptr [ebp+16], 0
        je :Wait.all

    Wait.any:
        cmp esi, [ebp+8]
        je :Wait.wait

        mov ecx, [edi+esi*4]
        mov edx, ebx
        call :IsSignaled
        test eax, eax
        jne :Wait.one

        inc esi
        jmp :Wait.any

    Wait.one:
        mov ecx, [edi+esi*4]
        mov edx, ebx
        call :Satisfy
        add eax, esi
        jmp :Wait.done

    Wait.all:
        mov ecx, [edi+esi*4]
        mov edx, ebx
        call :IsSignaled
        test eax, eax
        je :Wait.wait

        inc esi
        cmp esi, [ebp+8]
        jne :Wait.all

        push 0

    Wait.take:
        dec esi
        mov ecx, [edi+esi*4]
        mov edx, ebx
        call :Satisfy
        or [esp], eax
        test esi, esi
        jne :Wait.take

        pop eax
        jmp :Wait.done

    Wait.wait:
        cmp byte ptr [ebp+28], 0
        je :Wait.timeout

        movzx ecx, byte ptr [ebp+24]
        mov eax, $101                       // alerted
        cmp byte ptr [ebx+ecx+:Th.Alerted], 0
        mov byte ptr [ebx+ecx+:Th.Alerted], 0
        jne :Wait.done
        test ecx, ecx
        je :Wait.timeout

        lea ecx, [ebx+:Th.UserApcs]
        cmp [ecx], ecx
        je :Wait.timeout

        mov byte ptr [ebx+:Th.UserApcPending], 1
        mov eax, $c0                        // an APC came
        jmp :Wait.done

    Wait.timeout:
        mov ecx, [ebp+32]
        test ecx, ecx
        je :Wait.blocks

        mov eax, [ecx]
        or eax, [ecx+4]
        mov eax, $102
        je :Wait.done


    //--------------------------------------------------------------------------
    // Not yet: a wait block for each object, in a ring, and one for the timer
    //--------------------------------------------------------------------------
    Wait.blocks:
        mov edi, [ebp-12]
        xor esi, esi

    Wait.block:
        cmp esi, [ebp+8]
        je :Wait.linked

        mov eax, [ebp+12]
        mov ecx, [eax+esi*4]
        mov [edi+:Block.Thread], ebx
        mov [edi+:Block.Object], ecx
        lea eax, [edi+$18]
        mov [edi+:Block.Next], eax
        mov [edi+:Block.Key], si
        mov eax, [ebp+16]
        mov [edi+:Block.Type], ax
        add ecx, :Obj.Waiting
        mov edx, edi
        call :InsertTail
        add edi, $18
        inc esi
        jmp :Wait.block

    Wait.linked:
        mov eax, [ebp-12]                   // first block
        cmp dword ptr [ebp+32], 0
        je :Wait.close

        lea ecx, [ebx+:Th.TimerBlock]
        mov dword ptr [ecx+:Block.Key], $00010102
        mov [ecx+:Block.Thread], ebx
        test esi, esi
        jne :Wait.ring

        mov eax, ecx                        // no objects: the timer's is the only block
        mov [ebx+:Th.WaitBlocks], eax
        mov [ecx+:Block.Next], eax
        jmp :Wait.timer

    Wait.ring:
        mov [ecx+:Block.Next], eax
        mov [edi-$18+:Block.Next], ecx
        mov [ebx+:Th.WaitBlocks], eax

    Wait.timer:
        lea edx, [ebx+:Th.Timer]
        mov [ecx+:Block.Object], edx
        mov dword ptr [edx], $000a0008
        mov dword ptr [edx+:Obj.Signal], 0
        mov dword ptr [edx+:Timer.Dpc], 0
        mov dword ptr [edx+:Timer.Period], 0
        lea eax, [edx+:Obj.Waiting]
        mov [eax], ecx
        mov [eax+4], ecx
        mov [ecx], eax
        mov [ecx+4], eax
        mov ecx, edx
        mov eax, [ebp-8]
        mov edx, [ebp-4]
        call :InsertTimer
        jmp :Wait.sleep

    Wait.close:
        mov [edi-$18+:Block.Next], eax
        mov [ebx+:Th.WaitBlocks], eax

    Wait.sleep:
        mov al, [ebp+28]
        mov [ebx+:Th.Alertable], al
        mov al, [ebp+24]
        mov [ebx+:Th.WaitMode], al
        mov al, [ebp+20]
        mov [ebx+:Th.WaitReason], al
        mov eax, [:K.Ticks]
        mov [ebx+:Th.WaitTime], eax
        mov byte ptr [ebx+:Th.State], 5
        call :SwapThread
        cmp eax, $100                       // a kernel APC ran in between: wait again
        jne :Wait.ended

        call :KeRaiseIrqlToDpcLevel
        mov [ebx+:Th.WaitIrql], al
        jmp :Wait.again

    Wait.done:
        mov esi, eax
        mov cl, [ebx+:Th.WaitIrql]
        call :KfLowerIrql
        mov eax, esi

    Wait.ended:
        cmp eax, $c0
        jne :Wait.end

        call :DeliverUserApcs
        mov eax, $c0

    Wait.end:
        lea esp, [ebp-24]
        pop edi
        pop esi
        pop ebx
        mov esp, ebp
        pop ebp
        ret 32
