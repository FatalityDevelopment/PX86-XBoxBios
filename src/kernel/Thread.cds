/*******************************************************************************
 Kernel - threads
 ******************************************************************************/

processor x86


//==============================================================================
// Setup: the code that runs since the start becomes the idle thread
//==============================================================================

SetupThreads:
    push ebx
    push esi
    mov eax, cr0                            // the processor's floating point unit and SSE
    and eax, $fffffff3
    or eax, $22
    mov cr0, eax
    mov eax, cr4
    or eax, $600
    mov cr4, eax
    fninit

    mov dword ptr [:Pcr], $ffffffff
    mov dword ptr [:Pcr.StackBase], :Kernel.IdleStackEnd-$210
    mov dword ptr [:Pcr.StackLimit], :Kernel.IdleStack
    mov dword ptr [:Pcr.TibSelf], :Pcr
    mov dword ptr [:Pcr.Self], :Pcr
    mov dword ptr [:Pcr.Prcb], :Pcr.Thread
    mov dword ptr [:Pcr.Thread], :K.IdleThread
    mov dword ptr [:Pcr.Idle], :K.IdleThread

    mov ecx, :K.DpcList
    call :InitList
    mov ecx, :K.TimerList
    call :InitList
    mov ecx, :K.ReapList
    call :InitList
    push 0
    push :ReapThreads
    push :K.ReapDpc
    call :KeInitializeDpc

    mov ecx, :K.Ready

    SetupThreads.ready:
        call :InitList
        add ecx, 8
        cmp ecx, :K.Ready+256
        jne :SetupThreads.ready

    mov ecx, :K.SystemProcess
    call :InitProcess
    mov ecx, :K.TitleProcess
    call :InitProcess
    mov ecx, :K.IdleProcess
    call :InitProcess

    mov ebx, :K.IdleThread
    mov esi, :K.IdleProcess
    call :InitThread
    mov dword ptr [ebx+:Th.StackBase], :Kernel.IdleStackEnd
    mov dword ptr [ebx+:Th.StackLimit], :Kernel.IdleStack
    mov byte ptr [ebx+:Th.State], 2
    mov byte ptr [ebx+:Th.Priority], $ff
    mov byte ptr [ebx+:Th.BasePriority], $ff
    pop esi
    pop ebx
    ret


//------------------------------------------------------------------------------
InitProcess:                                // ecx
    mov dword ptr [ecx+:Process.StackCount], 0
    mov dword ptr [ecx+:Process.Quantum], 60
    mov dword ptr [ecx+:Process.Priority], 8
    add ecx, :Process.Threads
    jmp :InitList


//------------------------------------------------------------------------------
// The parts of a cleared thread that are not 0
//------------------------------------------------------------------------------
InitThread:                                 // ebx = thread, esi = process
    mov dword ptr [ebx], $00440006
    lea ecx, [ebx+:Obj.Waiting]
    call :InitList
    lea ecx, [ebx+:Th.Mutants]
    call :InitList
    lea ecx, [ebx+:Th.KernelApcs]
    call :InitList
    lea ecx, [ebx+:Th.UserApcs]
    call :InitList
    lea ecx, [ebx+:Th.Irps]
    call :InitList
    mov byte ptr [ebx+:Th.ApcQueueable], 1
    mov dword ptr [ebx+:Th.Quantum], 60
    mov al, [esi+:Process.Priority]
    mov [ebx+:Th.Priority], al
    mov [ebx+:Th.BasePriority], al
    mov [ebx+:Th.Process], esi
    push 0
    lea eax, [ebx+:Th.Timer]
    push eax
    call :KeInitializeTimerEx
    push 2
    push 0
    lea eax, [ebx+:Th.SuspendSemaphore]
    push eax
    call :KeInitializeSemaphore
    push 0
    push 0
    push :SuspendWait
    push 0
    push :SuspendKernel
    push ebx
    lea eax, [ebx+:Th.SuspendApc]
    push eax
    call :KeInitializeApc
    call :KeRaiseIrqlToDpcLevel
    push eax
    lea ecx, [esi+:Process.Threads]
    lea edx, [ebx+:Th.ListEntry]
    call :InsertTail
    inc dword ptr [esi+:Process.StackCount]
    inc dword ptr [:K.ThreadId]
    mov eax, [:K.ThreadId]
    mov [ebx+:Th.Id], eax
    pop ecx
    jmp :KfLowerIrql


//==============================================================================
// Creating
//==============================================================================

PsCreateSystemThread:                       // Handle, Id, Routine, Context, Debugger
    push 0
    push dword ptr [esp+24]                 // debugger
    push 0
    push dword ptr [esp+28]                 // context
    push dword ptr [esp+28]                 // routine
    push dword ptr [esp+28]                 // id
    push 0
    push $3000
    push 0
    push dword ptr [esp+40]                 // handle
    call :PsCreateSystemThreadEx
    ret 20


//------------------------------------------------------------------------------
// Handle, ExtraSize, StackSize, TlsSize, Id, Routine, Context, Suspended,
// Debugger, SystemRoutine. The thread begins with SystemRoutine(Routine, Context),
// or with Routine(Context) if there is none.
//------------------------------------------------------------------------------
PsCreateSystemThreadEx:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    mov eax, [ebp+12]
    add eax, $140
    push eax
    push 0
    push :PsThreadObjectType
    call :CreateObject
    mov ebx, eax
    test ebx, ebx
    je :PsCreateSystemThreadEx.memory

    mov eax, [ebp+16]                       // stack: at least 12 KB, with the thread's own variables
    add eax, [ebp+20]
    add eax, $0fff
    and eax, $fffff000
    cmp eax, $3000
    jae :PsCreateSystemThreadEx.stack

    mov eax, $3000

    PsCreateSystemThreadEx.stack:
        mov edi, eax
        push 0
        push eax
        call :MmCreateKernelStack
        test eax, eax
        je :PsCreateSystemThreadEx.free

    mov [ebx+:Th.StackBase], eax
    mov ecx, eax
    sub ecx, edi
    mov [ebx+:Th.StackLimit], ecx
    lea edi, [eax-$210]

    mov ecx, 132                            // state of the floating point unit
    push edi
    xor eax, eax
    rep stosd
    pop edi
    mov dword ptr [edi], $027f
    mov dword ptr [edi+24], $1f80

    mov ecx, [ebp+20]                       // the thread's variables end there
    add ecx, 3
    and ecx, $fffffffc
    sub edi, ecx
    mov [ebx+:Th.Tls], edi
    push edi
    rep stosb
    pop edi
    and edi, $fffffff0

    mov eax, [ebp+44]                       // what SwapContext finds, and ThreadStart
    mov [edi-4], eax                        //   context, routine, system routine
    mov eax, [ebp+28]
    mov [edi-8], eax
    mov eax, [ebp+32]
    mov [edi-12], eax
    mov dword ptr [edi-16], :ThreadStart
    mov dword ptr [edi-20], $202
    mov dword ptr [edi-24], $ffffffff
    sub edi, 24
    mov [ebx+:Th.KernelStack], edi
    mov eax, [ebp+28]
    mov [ebx+:Th.Start], eax

    mov esi, [:Pcr.Thread]
    mov esi, [esi+:Th.Process]
    cmp esi, :K.IdleProcess
    jne :PsCreateSystemThreadEx.process

    mov esi, :K.SystemProcess

    PsCreateSystemThreadEx.process:
        call :InitThread
        lea eax, [ebx+:Th.CreateTime]
        push eax
        call :KeQuerySystemTime

    mov dl, 1
    call :NotifyThread
    mov eax, [ebp+24]
    test eax, eax
    je :PsCreateSystemThreadEx.handle

    mov ecx, [ebx+:Th.Id]
    mov [eax], ecx

    PsCreateSystemThreadEx.handle:
        inc dword ptr [ebx+:Header.Pointers]    // for as long as it runs
        push dword ptr [ebp+8]
        push 0
        push 0
        push ebx
        call :ObInsertObject
        mov edi, eax                        // without a handle it starts all the same, and ends

    cmp byte ptr [ebp+36], 0
    je :PsCreateSystemThreadEx.go

    push ebx
    call :KeSuspendThread

    PsCreateSystemThreadEx.go:
        test edi, edi
        jns :PsCreateSystemThreadEx.ready

        mov dword ptr [ebx+:Th.Start], 0

    PsCreateSystemThreadEx.ready:
        call :KeRaiseIrqlToDpcLevel
        push eax
        mov ecx, ebx
        call :ReadyThread
        pop ecx
        call :KfLowerIrql
        mov eax, edi
        jmp :PsCreateSystemThreadEx.end

    PsCreateSystemThreadEx.free:
        mov ecx, ebx
        call :ObfDereferenceObject

    PsCreateSystemThreadEx.memory:
        mov eax, $c0000017

    PsCreateSystemThreadEx.end:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 40


//------------------------------------------------------------------------------
// The first code of a thread, at level 2. On the stack: context, routine, system
// routine, in the order of their addresses.
//------------------------------------------------------------------------------
ThreadStart:
    xor ecx, ecx
    call :KfLowerIrql
    xor ebp, ebp
    mov eax, [:Pcr.Thread]
    cmp dword ptr [eax+:Th.Start], 0
    je :ThreadStart.end

    pop ecx
    pop edx
    pop eax
    push ecx
    test eax, eax
    je :ThreadStart.plain

    push edx
    call eax
    jmp :ThreadStart.end

    ThreadStart.plain:
        call edx

    ThreadStart.end:
        push 0
        call :PsTerminateSystemThread


//==============================================================================
// Ending
//==============================================================================

PsTerminateSystemThread:                    // Status. Does not come back
    mov ebx, [:Pcr.Thread]
    mov eax, [esp+4]
    mov [ebx+:Th.ExitStatus], eax
    mov byte ptr [ebx+:Th.Terminated], 1
    xor ecx, ecx
    call :KfLowerIrql
    xor edx, edx
    call :NotifyThread
    call :RundownApcs
    lea eax, [ebx+:Th.ExitTime]
    push eax
    call :KeQuerySystemTime
    call :KeRaiseIrqlToDpcLevel

    PsTerminateSystemThread.mutants:        // others get them, and are told
        mov ecx, [ebx+:Th.Mutants]
        lea eax, [ebx+:Th.Mutants]
        cmp ecx, eax
        je :PsTerminateSystemThread.signal

        sub ecx, :Mutant.Entry
        push ebx
        mov dl, 1
        xor ebx, ebx
        call :ReleaseMutant
        pop ebx
        jmp :PsTerminateSystemThread.mutants

    PsTerminateSystemThread.signal:
        mov dword ptr [ebx+:Obj.Signal], 1
        mov ecx, ebx
        call :WaitTest
        lea ecx, [ebx+:Th.ListEntry]
        call :Unlink
        mov eax, [ebx+:Th.Process]
        dec dword ptr [eax+:Process.StackCount]
        mov byte ptr [ebx+:Th.State], 4
        mov ecx, :K.ReapList
        lea edx, [ebx+:Th.ReapEntry]
        call :InsertTail
        push 0
        push 0
        push :K.ReapDpc
        call :KeInsertQueueDpc
        call :SwapThread
        int3


//------------------------------------------------------------------------------
// Another thread runs now: stacks of the ones that ended can go
//------------------------------------------------------------------------------
ReapThreads:                                // DPC
    push ebx

    ReapThreads.next:
        mov ecx, [:K.ReapList]
        cmp ecx, :K.ReapList
        je :ReapThreads.end

        lea ebx, [ecx-:Th.ReapEntry]
        call :Unlink
        push dword ptr [ebx+:Th.StackLimit]
        push dword ptr [ebx+:Th.StackBase]
        call :MmDeleteKernelStack
        mov dword ptr [ebx+:Th.StackBase], 0
        mov ecx, ebx
        call :ObfDereferenceObject
        jmp :ReapThreads.next

    ReapThreads.end:
        pop ebx
        ret 16


//==============================================================================
// Functions that hear of new and ended threads
//==============================================================================

PsSetCreateThreadNotifyRoutine:             // Routine
    mov edx, [esp+4]
    mov ecx, :K.ThreadNotify

    PsSetCreateThreadNotifyRoutine.next:
        xor eax, eax
        cmp [ecx], eax
        je :PsSetCreateThreadNotifyRoutine.free

        add ecx, 4
        cmp ecx, :K.ThreadNotify+32
        jne :PsSetCreateThreadNotifyRoutine.next

        mov eax, $c000009a
        ret 4

    PsSetCreateThreadNotifyRoutine.free:
        mov [ecx], edx
        ret 4


//------------------------------------------------------------------------------
NotifyThread:                               // ebx = thread, dl = 1 new, 0 ended
    push esi
    push edi
    movzx edi, dl
    mov esi, :K.ThreadNotify

    NotifyThread.next:
        mov eax, [esi]
        test eax, eax
        je :NotifyThread.end

        push edi
        push dword ptr [ebx+:Th.Id]
        push ebx
        call eax
        add esi, 4
        cmp esi, :K.ThreadNotify+32
        jne :NotifyThread.next

    NotifyThread.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
PsQueryStatistics:                          // address of size, threads, handles
    push ebx
    mov ebx, [esp+8]
    mov eax, $c000000d
    cmp dword ptr [ebx], 12
    jne :PsQueryStatistics.end

    mov eax, [:K.SystemProcess+:Process.StackCount]
    add eax, [:K.TitleProcess+:Process.StackCount]
    mov [ebx+4], eax
    xor eax, eax
    mov ecx, :Kernel.Handles

    PsQueryStatistics.next:
        cmp dword ptr [ecx], 1
        sbb eax, $ffffffff
        add ecx, 4
        cmp ecx, :Kernel.Handles+$1000
        jne :PsQueryStatistics.next

    mov [ebx+8], eax
    xor eax, eax

    PsQueryStatistics.end:
        pop ebx
        ret 4


//==============================================================================
// Priorities
//==============================================================================

KeGetCurrentThread:
    mov eax, [:Pcr.Thread]
    ret


//------------------------------------------------------------------------------
KeSetPriorityThread:                        // Thread, Priority. Gives the old one
    push ebx
    call :KeRaiseIrqlToDpcLevel
    mov ecx, [esp+8]
    mov dl, [esp+12]
    movsx ebx, byte ptr [ecx+:Th.Priority]
    push eax
    call :SetPriority
    pop ecx
    call :KfLowerIrql
    mov eax, ebx
    pop ebx
    ret 8


//------------------------------------------------------------------------------
KeQueryBasePriorityThread:                  // Thread. Gives the difference to its process
    mov ecx, [esp+4]
    movsx eax, byte ptr [ecx+:Th.Saturation]
    test eax, eax
    jne :KeQueryBasePriorityThread.saturated

    movsx eax, byte ptr [ecx+:Th.BasePriority]
    mov ecx, [ecx+:Th.Process]
    sub eax, [ecx+:Process.Priority]
    ret 4

    KeQueryBasePriorityThread.saturated:    // 1 or -1, for 16 or -16
        shl eax, 4
        ret 4


//------------------------------------------------------------------------------
KeSetBasePriorityThread:                    // Thread, difference. Gives the old one
    push ebx
    push esi
    push edi
    mov ebx, [esp+16]
    push ebx
    call :KeQueryBasePriorityThread
    mov esi, eax
    call :KeRaiseIrqlToDpcLevel
    mov edi, eax
    mov eax, [esp+20]
    mov byte ptr [ebx+:Th.Saturation], 0
    cmp eax, 16
    jge :KeSetBasePriorityThread.highest
    cmp eax, -16
    jle :KeSetBasePriorityThread.lowest

    mov ecx, [ebx+:Th.Process]
    add eax, [ecx+:Process.Priority]
    cmp dword ptr [ecx+:Process.Priority], 16
    jge :KeSetBasePriorityThread.realtime
    cmp eax, 1                              // 1 to 15, or 16 to 31
    jl :KeSetBasePriorityThread.one
    cmp eax, 15
    jle :KeSetBasePriorityThread.set

    mov eax, 15
    jmp :KeSetBasePriorityThread.set

    KeSetBasePriorityThread.one:
        mov eax, 1
        jmp :KeSetBasePriorityThread.set

    KeSetBasePriorityThread.highest:
        mov byte ptr [ebx+:Th.Saturation], 1
        mov ecx, [ebx+:Th.Process]
        cmp dword ptr [ecx+:Process.Priority], 16
        mov eax, 15
        jl :KeSetBasePriorityThread.set

        mov eax, 31
        jmp :KeSetBasePriorityThread.set

    KeSetBasePriorityThread.lowest:
        mov byte ptr [ebx+:Th.Saturation], $ff
        mov ecx, [ebx+:Th.Process]
        cmp dword ptr [ecx+:Process.Priority], 16
        jl :KeSetBasePriorityThread.one

        mov eax, 16
        jmp :KeSetBasePriorityThread.set

    KeSetBasePriorityThread.realtime:
        cmp eax, 16
        jge :KeSetBasePriorityThread.most

        mov eax, 16

    KeSetBasePriorityThread.most:
        cmp eax, 31
        jle :KeSetBasePriorityThread.set

        mov eax, 31

    KeSetBasePriorityThread.set:
        mov [ebx+:Th.BasePriority], al
        mov dl, al
        mov ecx, ebx
        call :SetPriority
        mov ecx, edi
        call :KfLowerIrql
        mov eax, esi
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
KeBoostPriorityThread:                      // Thread, Increment: threads here keep their priority
    ret 8


//------------------------------------------------------------------------------
KeSetDisableBoostThread:                    // Thread, Disable. Gives the old value
    mov ecx, [esp+4]
    movzx eax, byte ptr [ecx+:Th.DisableBoost]
    mov dl, [esp+8]
    mov [ecx+:Th.DisableBoost], dl
    ret 8


//==============================================================================
// Suspending: the thread waits for its own semaphore, in an APC
//==============================================================================

KeSuspendThread:                            // Thread. Gives the count before
    push ebx
    push esi
    push edi
    mov esi, [esp+16]
    call :KeRaiseIrqlToDpcLevel
    mov edi, eax
    movzx eax, byte ptr [esi+:Th.SuspendCount]
    cmp eax, 127
    je :KeSuspendThread.failed
    cmp byte ptr [esi+:Th.ApcQueueable], 0
    je :KeSuspendThread.end

    push eax
    inc byte ptr [esi+:Th.SuspendCount]
    test eax, eax
    jne :KeSuspendThread.done

    lea ebx, [esi+:Th.SuspendApc]
    cmp byte ptr [ebx+:Apc.Inserted], 0
    jne :KeSuspendThread.again              // it was resumed before it ever ran

    call :InsertApc
    jmp :KeSuspendThread.done

    KeSuspendThread.again:
        dec dword ptr [esi+:Th.SuspendSemaphore+:Obj.Signal]

    KeSuspendThread.done:
        pop eax

    KeSuspendThread.end:
        push eax
        mov ecx, edi
        call :KfLowerIrql
        pop eax
        pop edi
        pop esi
        pop ebx
        ret 4

    KeSuspendThread.failed:
        mov ecx, edi
        call :KfLowerIrql
        push $c000004a
        call :ExRaiseStatus


//------------------------------------------------------------------------------
KeResumeThread:                             // Thread. Gives the count before
    push ebx
    push esi
    mov esi, [esp+12]
    call :KeRaiseIrqlToDpcLevel
    movzx ebx, byte ptr [esi+:Th.SuspendCount]
    push eax
    test ebx, ebx
    je :KeResumeThread.end

    dec byte ptr [esi+:Th.SuspendCount]
    jne :KeResumeThread.end

    inc dword ptr [esi+:Th.SuspendSemaphore+:Obj.Signal]
    lea ecx, [esi+:Th.SuspendSemaphore]
    call :WaitTest

    KeResumeThread.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop esi
        pop ebx
        ret 4


//------------------------------------------------------------------------------
SuspendKernel:                              // Apc, addresses of routine, context and arguments
    ret 20


//------------------------------------------------------------------------------
SuspendWait:                                // Context, Argument1, Argument2
    push 0
    push 0
    push 0
    push 5
    mov eax, [:Pcr.Thread]
    add eax, :Th.SuspendSemaphore
    push eax
    call :KeWaitForSingleObject
    ret 12


//==============================================================================
// Alerts: they end a wait that allows it
//==============================================================================

KeAlertThread:                              // Thread, Mode. Gives 1 if it was alerted already
    push ebx
    push esi
    mov esi, [esp+12]
    call :KeRaiseIrqlToDpcLevel
    push eax
    movzx ecx, byte ptr [esp+20]
    movzx ebx, byte ptr [esi+ecx+:Th.Alerted]
    test ebx, ebx
    jne :KeAlertThread.end

    call :AlertThread

    KeAlertThread.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
AlertThread:                                // esi = thread, ecx = mode
    cmp byte ptr [esi+:Th.State], 5
    jne :AlertThread.later
    cmp byte ptr [esi+:Th.Alertable], 0
    je :AlertThread.later
    cmp cl, [esi+:Th.WaitMode]              // kernel alerts end waits of both modes
    ja :AlertThread.later

    mov ecx, esi
    mov edx, $101
    jmp :EndWait

    AlertThread.later:
        mov byte ptr [esi+ecx+:Th.Alerted], 1
        ret


//------------------------------------------------------------------------------
KeAlertResumeThread:                        // Thread. Gives the suspend count before
    push dword ptr [esp+4]
    push 0
    push dword ptr [esp+4]
    call :KeAlertThread
    call :KeResumeThread
    ret 4


//------------------------------------------------------------------------------
KeTestAlertThread:                          // Mode. Gives 1 if the thread was alerted
    push ebx
    mov ecx, [:Pcr.Thread]
    movzx edx, byte ptr [esp+8]
    xor eax, eax
    xchg al, [ecx+edx+:Th.Alerted]
    movzx ebx, al
    test edx, edx
    je :KeTestAlertThread.end

    call :DeliverUserApcs

    KeTestAlertThread.end:
        mov eax, ebx
        pop ebx
        ret 4
