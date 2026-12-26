/*******************************************************************************
 Kernel - which thread runs. All of this happens at level 2.

 Priorities go from 0 to 31, and the highest that is ready runs. Threads of the
 same priority take turns of 20 ms. The idle thread has -1 and is in no list.
 ******************************************************************************/

processor x86


//==============================================================================
// Ready threads
//==============================================================================

//------------------------------------------------------------------------------
// A thread that can run. It is next if it is better than the one that is.
//------------------------------------------------------------------------------
ReadyThread:                                // ecx = thread
    mov al, [ecx+:Th.Priority]
    mov edx, [:Pcr.Next]
    test edx, edx
    jne :ReadyThread.compare

    mov edx, [:Pcr.Thread]
    cmp al, [edx+:Th.Priority]
    jle :ReadyThread.queue

    mov byte ptr [ecx+:Th.State], 3
    mov [:Pcr.Next], ecx
    bts dword ptr [:K.Pending], 2
    ret

    ReadyThread.compare:
        cmp al, [edx+:Th.Priority]
        jle :ReadyThread.queue

        mov byte ptr [ecx+:Th.State], 3
        mov [:Pcr.Next], ecx
        mov ecx, edx                        // the one that was next goes back to the front
        mov edx, 1
        jmp :QueueReady

    ReadyThread.queue:
        xor edx, edx


//------------------------------------------------------------------------------
QueueReady:                                 // ecx = thread, edx = 1 for the front, 0 for the end
    cmp ecx, [:Pcr.Idle]
    je :QueueReady.end

    mov byte ptr [ecx+:Th.State], 1
    movzx eax, byte ptr [ecx+:Th.Priority]
    bts dword ptr [:K.ReadySummary], eax
    push edx
    lea edx, [ecx+:Th.Entry]
    lea ecx, [eax*8+:K.Ready]
    pop eax
    test eax, eax
    jne :InsertHead

    jmp :InsertTail

    QueueReady.end:
        ret


//------------------------------------------------------------------------------
// Takes the best thread out of the lists, if its priority is at least ecx
//------------------------------------------------------------------------------
TakeReady:                                  // ecx = lowest priority. Gives a thread or 0
    bsr eax, dword ptr [:K.ReadySummary]
    je :TakeReady.none

    cmp eax, ecx
    jl :TakeReady.none

    mov ecx, [eax*8+:K.Ready]
    sub ecx, :Th.Entry


//------------------------------------------------------------------------------
Unqueue:                                    // ecx = ready thread. Gives it
    push ecx
    movzx eax, byte ptr [ecx+:Th.Priority]
    push eax
    add ecx, :Th.Entry
    call :Unlink
    pop eax
    lea edx, [eax*8+:K.Ready]
    cmp [edx], edx
    jne :Unqueue.end

    btr dword ptr [:K.ReadySummary], eax

    Unqueue.end:
        pop eax
        mov byte ptr [eax+:Th.State], 3
        ret

    TakeReady.none:
        xor eax, eax
        ret


//------------------------------------------------------------------------------
SetPriority:                                // ecx = thread, dl = priority
    cmp dl, [ecx+:Th.Priority]
    je :SetPriority.end

    mov dword ptr [ecx+:Th.Quantum], 60
    mov al, [ecx+:Th.State]
    cmp al, 1
    je :SetPriority.ready
    cmp al, 2
    je :SetPriority.running
    cmp al, 3
    je :SetPriority.next

    mov [ecx+:Th.Priority], dl

    SetPriority.end:
        ret

    SetPriority.ready:
        push edx
        push ecx
        call :Unqueue
        pop ecx
        pop edx
        mov [ecx+:Th.Priority], dl
        jmp :ReadyThread

    SetPriority.next:
        mov [ecx+:Th.Priority], dl
        mov dword ptr [:Pcr.Next], 0
        mov edx, 1
        call :QueueReady
        jmp :SetPriority.choose

    SetPriority.running:
        mov [ecx+:Th.Priority], dl
        cmp dword ptr [:Pcr.Next], 0
        jne :SetPriority.end

    SetPriority.choose:
        mov ecx, [:Pcr.Thread]
        movsx ecx, byte ptr [ecx+:Th.Priority]
        inc ecx
        call :TakeReady
        test eax, eax
        je :SetPriority.end

        mov [:Pcr.Next], eax
        bts dword ptr [:K.Pending], 2
        ret


//==============================================================================
// The switch
//==============================================================================

//------------------------------------------------------------------------------
// The present thread waits or has ended: another one runs. Comes back when it is
// ready again, at the level that the wait began with, and gives the wait's result.
//------------------------------------------------------------------------------
SwapThread:
    mov ecx, [:Pcr.Next]
    test ecx, ecx
    jne :SwapThread.go

    call :TakeReady                         // ecx is 0
    mov ecx, eax
    test ecx, ecx
    jne :SwapThread.go

    mov ecx, [:Pcr.Idle]

    SwapThread.go:
        call :SwitchTo
        mov edx, [:Pcr.Thread]
        push dword ptr [edx+:Th.WaitStatus]
        mov cl, [edx+:Th.WaitIrql]
        call :KfLowerIrql
        pop eax
        ret


//------------------------------------------------------------------------------
// The image header tells debuggers where a thread goes on that lost the processor here,
// and where its ebp and the address of the caller are then: see ImageHeader.debugger.
//------------------------------------------------------------------------------
SwitchTo:                                   // ecx = thread
    push ebp
    push ebx
    push esi
    push edi
    mov edi, [:Pcr.Thread]
    mov esi, ecx
    call :SwapContext

    SwitchTo.back:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret


//------------------------------------------------------------------------------
SwapContext:                                // esi = new thread, edi = old one
    pushfd
    push dword ptr [:Pcr]                   // its exception handlers
    cli
    mov eax, [edi+:Th.StackBase]
    fxsave [eax-$210]
    mov [edi+:Th.KernelStack], esp
    mov dword ptr [:Pcr.Next], 0
    mov [:Pcr.Thread], esi
    mov byte ptr [esi+:Th.State], 2
    inc dword ptr [esi+:Th.Switches]
    mov eax, [esi+:Th.StackBase]
    fxrstor [eax-$210]
    sub eax, $210
    mov [:Pcr.StackBase], eax
    mov eax, [esi+:Th.StackLimit]
    mov [:Pcr.StackLimit], eax
    mov esp, [esi+:Th.KernelStack]
    cmp byte ptr [esi+:Th.KernelApcPending], 0
    je :SwapContext.end

    bts dword ptr [:K.Pending], 1

    SwapContext.end:
        pop dword ptr [:Pcr]
        popfd
        ret


//------------------------------------------------------------------------------
NtYieldExecution:
    call :KeRaiseIrqlToDpcLevel
    push eax
    cmp dword ptr [:Pcr.Next], 0
    jne :NtYieldExecution.go

    xor ecx, ecx
    call :TakeReady
    test eax, eax
    je :NtYieldExecution.none

    mov [:Pcr.Next], eax

    NtYieldExecution.go:
        mov ecx, [:Pcr.Thread]
        mov dword ptr [ecx+:Th.Quantum], 60
        xor edx, edx
        call :QueueReady
        mov ecx, [:Pcr.Next]
        call :SwitchTo
        pop ecx
        call :KfLowerIrql
        xor eax, eax
        ret

    NtYieldExecution.none:
        pop ecx
        call :KfLowerIrql
        mov eax, $40000024                  // nobody else is ready
        ret
