/*******************************************************************************
 Kernel - events, semaphores, mutants, critical sections and read/write locks
 ******************************************************************************/

processor x86


//==============================================================================
// Events
//==============================================================================

KeInitializeEvent:                          // Event, Type, State
    mov ecx, [esp+4]
    mov eax, [esp+8]
    mov ah, 0
    movzx eax, ax
    or eax, $00040000
    mov [ecx], eax
    movzx eax, byte ptr [esp+12]
    mov [ecx+:Obj.Signal], eax
    add ecx, :Obj.Waiting
    call :InitList
    ret 12


//------------------------------------------------------------------------------
KeSetEvent:                                 // Event, Increment, Wait
    push ebx
    push esi
    mov ebx, [esp+12]
    call :KeRaiseIrqlToDpcLevel
    push dword ptr [ebx+:Obj.Signal]
    mov esi, eax
    mov dword ptr [ebx+:Obj.Signal], 1
    mov ecx, ebx
    call :WaitTest
    mov ecx, esi
    mov dl, [esp+24]
    call :UnlockOrStay
    pop eax
    pop esi
    pop ebx
    ret 12


//------------------------------------------------------------------------------
// Back to the old level, unless the caller goes straight on to a wait
//------------------------------------------------------------------------------
UnlockOrStay:                               // cl = old level, dl = 1 to stay
    test dl, dl
    je :KfLowerIrql

    mov eax, [:Pcr.Thread]
    mov byte ptr [eax+:Th.WaitNext], 1
    mov [eax+:Th.WaitIrql], cl
    ret


//------------------------------------------------------------------------------
KeSetEventBoostPriority:                    // Event, address for the thread that wakes
    push ebx
    mov ebx, [esp+8]
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov edx, [esp+16]
    test edx, edx
    je :KeSetEventBoostPriority.set

    mov ecx, [ebx+:Obj.Waiting]
    lea eax, [ebx+:Obj.Waiting]
    cmp ecx, eax
    je :KeSetEventBoostPriority.set

    mov eax, [ecx+:Block.Thread]
    mov [edx], eax

    KeSetEventBoostPriority.set:
        mov dword ptr [ebx+:Obj.Signal], 1
        mov ecx, ebx
        call :WaitTest
        pop ecx
        call :KfLowerIrql
        pop ebx
        ret 8


//------------------------------------------------------------------------------
KePulseEvent:                               // Event, Increment, Wait
    push ebx
    push esi
    mov ebx, [esp+12]
    call :KeRaiseIrqlToDpcLevel
    push dword ptr [ebx+:Obj.Signal]
    mov esi, eax
    mov dword ptr [ebx+:Obj.Signal], 1
    mov ecx, ebx
    call :WaitTest
    mov dword ptr [ebx+:Obj.Signal], 0
    mov ecx, esi
    mov dl, [esp+24]
    call :UnlockOrStay
    pop eax
    pop esi
    pop ebx
    ret 12


//------------------------------------------------------------------------------
KeResetEvent:                               // Event
    mov ecx, [esp+4]
    xor eax, eax
    xchg eax, [ecx+:Obj.Signal]
    ret 4


//==============================================================================
// Semaphores
//==============================================================================

KeInitializeSemaphore:                      // Semaphore, Count, Limit
    mov ecx, [esp+4]
    mov dword ptr [ecx], $00050005
    mov eax, [esp+8]
    mov [ecx+:Obj.Signal], eax
    mov eax, [esp+12]
    mov [ecx+:Semaphore.Limit], eax
    add ecx, :Obj.Waiting
    call :InitList
    ret 12


//------------------------------------------------------------------------------
KeReleaseSemaphore:                         // Semaphore, Increment, Adjustment, Wait
    push ebx
    mov ecx, [esp+8]
    mov edx, [esp+16]
    mov bl, [esp+20]
    call :ReleaseSemaphore
    pop ebx
    test edx, edx
    je :KeReleaseSemaphore.end

    push edx
    call :ExRaiseStatus

    KeReleaseSemaphore.end:
        ret 16


//------------------------------------------------------------------------------
ReleaseSemaphore:                           // ecx, edx = adjustment, bl = 1 to stay. eax = old count, edx = status
    push esi
    push edi
    mov esi, ecx
    mov edi, edx
    call :KeRaiseIrqlToDpcLevel
    mov ecx, eax
    mov eax, [esi+:Obj.Signal]
    add edi, eax
    jo :ReleaseSemaphore.failed
    cmp edi, eax
    jl :ReleaseSemaphore.failed
    cmp edi, [esi+:Semaphore.Limit]
    jg :ReleaseSemaphore.failed

    mov [esi+:Obj.Signal], edi
    push eax
    push ecx
    mov ecx, esi
    call :WaitTest
    pop ecx
    mov dl, bl
    call :UnlockOrStay
    pop eax
    xor edx, edx
    jmp :ReleaseSemaphore.end

    ReleaseSemaphore.failed:
        call :KfLowerIrql
        mov edx, $c0000047

    ReleaseSemaphore.end:
        pop edi
        pop esi
        ret


//==============================================================================
// Mutants: locks that belong to a thread
//==============================================================================

KeInitializeMutant:                         // Mutant, Owned
    push ebx
    mov ebx, [esp+8]
    mov dword ptr [ebx], $00080002
    mov dword ptr [ebx+:Obj.Signal], 1
    mov dword ptr [ebx+:Mutant.Owner], 0
    mov dword ptr [ebx+:Mutant.Abandoned], 0
    lea ecx, [ebx+:Obj.Waiting]
    call :InitList
    cmp byte ptr [esp+12], 0
    je :KeInitializeMutant.end

    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, ebx
    mov edx, [:Pcr.Thread]
    call :Satisfy
    pop ecx
    call :KfLowerIrql

    KeInitializeMutant.end:
        pop ebx
        ret 8


//------------------------------------------------------------------------------
KeReleaseMutant:                            // Mutant, Increment, Abandoned, Wait
    push ebx
    mov ecx, [esp+8]
    mov dl, [esp+16]
    mov bl, [esp+20]
    call :ReleaseMutant
    pop ebx
    test edx, edx
    je :KeReleaseMutant.end

    push edx
    call :ExRaiseStatus

    KeReleaseMutant.end:
        ret 16


//------------------------------------------------------------------------------
ReleaseMutant:                              // ecx, dl = 1: abandoned, bl = 1 to stay. eax = old state, edx = status
    push esi
    push edi
    mov esi, ecx
    movzx edi, dl
    call :KeRaiseIrqlToDpcLevel
    mov ecx, eax
    test edi, edi
    jne :ReleaseMutant.abandon

    mov eax, [:Pcr.Thread]
    cmp eax, [esi+:Mutant.Owner]
    jne :ReleaseMutant.failed

    mov eax, [esi+:Obj.Signal]
    lea edx, [eax+1]
    jmp :ReleaseMutant.set

    ReleaseMutant.abandon:
        mov byte ptr [esi+:Mutant.Abandoned], 1
        mov eax, [esi+:Obj.Signal]
        mov edx, 1

    ReleaseMutant.set:
        mov [esi+:Obj.Signal], edx
        push eax
        push ecx
        cmp edx, 1
        jne :ReleaseMutant.unlock

        cmp dword ptr [esi+:Mutant.Owner], 0
        je :ReleaseMutant.test

        lea ecx, [esi+:Mutant.Entry]
        call :Unlink
        mov dword ptr [esi+:Mutant.Owner], 0

    ReleaseMutant.test:
        mov ecx, esi
        call :WaitTest

    ReleaseMutant.unlock:
        pop ecx
        mov dl, bl
        call :UnlockOrStay
        pop eax
        xor edx, edx
        jmp :ReleaseMutant.end

    ReleaseMutant.failed:
        call :KfLowerIrql
        mov edx, $c0000046

    ReleaseMutant.end:
        pop edi
        pop esi
        ret


//==============================================================================
// Critical sections: an event, then $10 count of threads - 1, $14 depth, $18 owner
//==============================================================================

RtlInitializeCriticalSection:               // Section
    mov ecx, [esp+4]
    mov dword ptr [ecx], $00040001
    mov dword ptr [ecx+:Obj.Signal], 0
    mov dword ptr [ecx+$10], $ffffffff
    mov dword ptr [ecx+$14], 0
    mov dword ptr [ecx+$18], 0
    add ecx, :Obj.Waiting
    call :InitList
    ret 4


//------------------------------------------------------------------------------
RtlEnterCriticalSectionAndRegion:           // Section
    call :KeEnterCriticalRegion

RtlEnterCriticalSection:                    // Section
    mov ecx, [esp+4]
    mov edx, [:Pcr.Thread]
    inc dword ptr [ecx+$10]
    je :RtlEnterCriticalSection.own

    cmp [ecx+$18], edx
    jne :RtlEnterCriticalSection.wait

    inc dword ptr [ecx+$14]
    ret 4

    RtlEnterCriticalSection.wait:
        xor eax, eax
        push eax
        push eax
        push eax
        push 7
        push ecx
        call :KeWaitForSingleObject
        mov ecx, [esp+4]
        mov edx, [:Pcr.Thread]

    RtlEnterCriticalSection.own:
        mov [ecx+$18], edx
        mov dword ptr [ecx+$14], 1
        ret 4


//------------------------------------------------------------------------------
RtlTryEnterCriticalSection:                 // Section
    mov ecx, [esp+4]
    mov edx, [:Pcr.Thread]
    pushfd
    cli
    mov eax, 1
    cmp dword ptr [ecx+$10], $ffffffff
    je :RtlTryEnterCriticalSection.free
    cmp [ecx+$18], edx
    je :RtlTryEnterCriticalSection.deeper

    xor eax, eax
    jmp :RtlTryEnterCriticalSection.end

    RtlTryEnterCriticalSection.free:
        mov [ecx+$18], edx

    RtlTryEnterCriticalSection.deeper:
        inc dword ptr [ecx+$10]
        inc dword ptr [ecx+$14]

    RtlTryEnterCriticalSection.end:
        popfd
        ret 4


//------------------------------------------------------------------------------
RtlLeaveCriticalSection:                    // Section
    mov ecx, [esp+4]
    dec dword ptr [ecx+$14]
    jne :RtlLeaveCriticalSection.inner

    mov dword ptr [ecx+$18], 0
    dec dword ptr [ecx+$10]
    jl :RtlLeaveCriticalSection.end

    push 0                                  // somebody waits
    push 1
    push ecx
    call :KeSetEvent

    RtlLeaveCriticalSection.end:
        ret 4

    RtlLeaveCriticalSection.inner:
        dec dword ptr [ecx+$10]
        ret 4


//------------------------------------------------------------------------------
RtlLeaveCriticalSectionAndRegion:           // Section
    push dword ptr [esp+4]
    call :RtlLeaveCriticalSection
    call :KeLeaveCriticalRegion
    ret 4


//==============================================================================
// Read/write locks: $00 users - 1, $04 writers that wait, $08 readers that wait,
// $0c readers inside, $10 event for writers, $20 semaphore for readers
//==============================================================================

ExInitializeReadWriteLock:                  // Lock
    mov eax, [esp+4]
    push ebx
    mov ebx, eax
    mov dword ptr [ebx], $ffffffff
    mov dword ptr [ebx+4], 0
    mov dword ptr [ebx+8], 0
    mov dword ptr [ebx+12], 0
    push 0
    push 1
    lea eax, [ebx+$10]
    push eax
    call :KeInitializeEvent
    push $7fffffff
    push 0
    lea eax, [ebx+$20]
    push eax
    call :KeInitializeSemaphore
    pop ebx
    ret 4


//------------------------------------------------------------------------------
ExAcquireReadWriteLockExclusive:            // Lock
    mov ecx, [esp+4]
    pushfd
    cli
    inc dword ptr [ecx]
    je :ExAcquireReadWriteLock.got

    inc dword ptr [ecx+4]
    popfd
    add ecx, $10
    jmp :ExAcquireReadWriteLock.wait


//------------------------------------------------------------------------------
ExAcquireReadWriteLockShared:               // Lock
    mov ecx, [esp+4]
    pushfd
    cli
    inc dword ptr [ecx]
    je :ExAcquireReadWriteLock.reader

    cmp dword ptr [ecx+12], 0               // with other readers, unless a writer waits
    je :ExAcquireReadWriteLock.later
    cmp dword ptr [ecx+4], 0
    jne :ExAcquireReadWriteLock.later

    ExAcquireReadWriteLock.reader:
        inc dword ptr [ecx+12]

    ExAcquireReadWriteLock.got:
        popfd
        ret 4

    ExAcquireReadWriteLock.later:
        inc dword ptr [ecx+8]
        popfd
        add ecx, $20

    ExAcquireReadWriteLock.wait:
        push 0
        push 0
        push 0
        push 0
        push ecx
        call :KeWaitForSingleObject
        ret 4


//------------------------------------------------------------------------------
ExReleaseReadWriteLock:                     // Lock
    mov ecx, [esp+4]
    pushfd
    cli
    dec dword ptr [ecx]
    jl :ExReleaseReadWriteLock.last

    cmp dword ptr [ecx+12], 0
    je :ExReleaseReadWriteLock.writer

    dec dword ptr [ecx+12]
    jne :ExReleaseReadWriteLock.end

    ExReleaseReadWriteLock.wake:            // a writer is next
        dec dword ptr [ecx+4]
        popfd
        push 0
        push 0
        add ecx, $10
        push ecx
        call :KeSetEvent
        ret 4

    ExReleaseReadWriteLock.writer:
        mov eax, [ecx+8]
        test eax, eax
        je :ExReleaseReadWriteLock.wake

        mov [ecx+12], eax                   // all readers that wait are next
        mov dword ptr [ecx+8], 0
        popfd
        push 0
        push eax
        push 0
        add ecx, $20
        push ecx
        call :KeReleaseSemaphore
        ret 4

    ExReleaseReadWriteLock.last:
        mov dword ptr [ecx+12], 0

    ExReleaseReadWriteLock.end:
        popfd
        ret 4
