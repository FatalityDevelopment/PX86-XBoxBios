/*******************************************************************************
 Kernel - objects and handles

 An object has $10 bytes in front of it: references, handles, type, flags. It
 goes when its last reference does. A handle is 4, 8, 12 ... and stands for one.
 ******************************************************************************/

processor x86


//==============================================================================
// Types
//==============================================================================

memalign quad

//------------------------------------------------------------------------------
// Functions: allocate, free, close, delete, parse. Then where the part to wait
// for is, and four letters.
//------------------------------------------------------------------------------
ExEventObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $76657645

ExMutantObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, :DeleteMutant, 0, 0, $6174754d

ExSemaphoreObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $616d6553

ExTimerObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, :DeleteTimer, 0, 0, $656d6954

PsThreadObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $65726854


//==============================================================================
// Objects
//==============================================================================

ObCreateObject:                             // Type, Attributes, Size, address for the object
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    call :CreateObject
    mov ecx, [esp+16]
    mov [ecx], eax
    cmp eax, 1
    sbb eax, eax
    and eax, $c0000017
    ret 16


//------------------------------------------------------------------------------
CreateObject:                               // Type, Attributes, Size. Gives a cleared object with one reference, or 0
    push edi
    mov eax, [esp+16]
    add eax, $10
    push eax
    call :ExAllocatePool
    test eax, eax
    je :CreateObject.end

    mov edi, eax
    mov ecx, [esp+16]
    add ecx, $13
    shr ecx, 2
    push eax
    xor eax, eax
    rep stosd
    pop eax
    add eax, $10
    mov dword ptr [eax+:Header.Pointers], 1
    mov ecx, [esp+8]
    mov [eax+:Header.Type], ecx

    CreateObject.end:
        pop edi
        ret 12


//------------------------------------------------------------------------------
ObfReferenceObject:                         // ecx = object
    inc dword ptr [ecx+:Header.Pointers]
    ret


//------------------------------------------------------------------------------
ObfDereferenceObject:                       // ecx = object
    dec dword ptr [ecx+:Header.Pointers]
    jne :ObfDereferenceObject.end

    push ebx
    mov ebx, ecx
    call :RemoveName
    mov eax, [ebx+:Header.Type]
    mov eax, [eax+:Type.Delete]
    test eax, eax
    je :ObfDereferenceObject.free

    push ebx
    call eax

    ObfDereferenceObject.free:
        sub ebx, $10
        push ebx
        call :ExFreePool
        pop ebx

    ObfDereferenceObject.end:
        ret


//------------------------------------------------------------------------------
ObReferenceObjectByPointer:                 // Object, Type
    mov ecx, [esp+4]
    mov edx, [esp+8]
    test edx, edx
    je :ObReferenceObjectByPointer.good
    cmp edx, [ecx+:Header.Type]
    je :ObReferenceObjectByPointer.good

    mov eax, $c0000024
    ret 8

    ObReferenceObjectByPointer.good:
        inc dword ptr [ecx+:Header.Pointers]
        xor eax, eax
        ret 8


//==============================================================================
// Handles
//==============================================================================

//------------------------------------------------------------------------------
// Gives an object its handle. The reference of the caller goes over to it.
//------------------------------------------------------------------------------
ObInsertObject:                             // Object, Attributes or 0, more references, address for the handle
    mov ecx, [esp+8]
    test ecx, ecx
    je :InsertPlain
    cmp dword ptr [ecx+4], 0
    jne :InsertNamed


//------------------------------------------------------------------------------
InsertPlain:                                // the same for one without a name
    mov ecx, [esp+4]
    mov eax, [esp+12]
    add [ecx+:Header.Pointers], eax
    call :NewHandle
    mov edx, [esp+16]
    mov [edx], eax
    test eax, eax
    je :InsertPlain.full

    xor eax, eax
    ret 16

    InsertPlain.full:
        mov ecx, [esp+4]
        mov eax, [esp+12]
        sub [ecx+:Header.Pointers], eax
        call :ObfDereferenceObject
        mov eax, $c000009a
        ret 16


//------------------------------------------------------------------------------
NewHandle:                                  // ecx = object. Gives the handle or 0
    pushfd
    cli
    mov eax, [:K.HandleHint]

    NewHandle.next:
        cmp eax, 1024
        jae :NewHandle.full
        cmp dword ptr [eax*4+:Kernel.Handles], 0
        je :NewHandle.found

        inc eax
        jmp :NewHandle.next

    NewHandle.found:
        mov [eax*4+:Kernel.Handles], ecx
        inc dword ptr [ecx+:Header.Handles]
        inc eax
        mov [:K.HandleHint], eax
        shl eax, 2
        popfd
        ret

    NewHandle.full:
        xor eax, eax
        popfd
        ret


//------------------------------------------------------------------------------
ObOpenObjectByPointer:                      // Object, Type, address for the handle
    mov edx, [esp+4]
    mov ecx, [esp+8]
    push ecx
    push edx
    call :ObReferenceObjectByPointer
    test eax, eax
    js :ObOpenObjectByPointer.end

    push dword ptr [esp+12]
    push 0
    push 0
    push dword ptr [esp+16]
    call :ObInsertObject

    ObOpenObjectByPointer.end:
        ret 12


//------------------------------------------------------------------------------
Reference:                                  // ecx = handle, edx = type or 0. eax = status, ecx = object with a new reference
    pushfd
    cli
    cmp ecx, $fffffffe                      // the present thread
    jne :Reference.table

    mov ecx, [:Pcr.Thread]
    cmp ecx, :K.IdleThread
    je :Reference.invalid

    jmp :Reference.type

    Reference.table:
        mov eax, ecx
        shr eax, 2
        dec eax
        cmp eax, 1024
        jae :Reference.invalid

        mov ecx, [eax*4+:Kernel.Handles]
        test ecx, ecx
        je :Reference.invalid

    Reference.type:
        test edx, edx
        je :Reference.good
        cmp edx, [ecx+:Header.Type]
        jne :Reference.other

    Reference.good:
        inc dword ptr [ecx+:Header.Pointers]
        xor eax, eax
        popfd
        ret

    Reference.other:
        mov eax, $c0000024
        xor ecx, ecx
        popfd
        ret

    Reference.invalid:
        mov eax, $c0000008
        xor ecx, ecx
        popfd
        ret


//------------------------------------------------------------------------------
ObReferenceObjectByHandle:                  // Handle, Type, address for the object
    mov ecx, [esp+4]
    mov edx, [esp+8]
    call :Reference
    mov edx, [esp+12]
    mov [edx], ecx
    ret 12


//------------------------------------------------------------------------------
NtClose:                                    // Handle
    push ebx
    mov ecx, [esp+8]
    shr ecx, 2
    dec ecx
    mov eax, $c0000008
    cmp ecx, 1024
    jae :NtClose.end

    pushfd
    cli
    xor ebx, ebx
    xchg ebx, [ecx*4+:Kernel.Handles]
    test ebx, ebx
    je :NtClose.invalid
    cmp ecx, [:K.HandleHint]
    jae :NtClose.close

    mov [:K.HandleHint], ecx

    NtClose.close:
        popfd
        mov eax, [ebx+:Header.Type]
        mov eax, [eax+:Type.Close]
        test eax, eax
        je :NtClose.release

        push dword ptr [ebx+:Header.Handles]
        push ebx
        call eax

    NtClose.release:
        mov ecx, ebx
        dec dword ptr [ebx+:Header.Handles]
        jne :NtClose.reference
        test dword ptr [ebx+:Header.Flags], :Flag.Permanent
        jne :NtClose.reference

        call :RemoveName
        mov ecx, ebx

    NtClose.reference:
        call :ObfDereferenceObject
        xor eax, eax

    NtClose.end:
        pop ebx
        ret 4

    NtClose.invalid:
        popfd
        pop ebx
        ret 4


//------------------------------------------------------------------------------
NtDuplicateObject:                          // Handle, address for the new one, Options: 1 closes the old one
    push ebx
    mov ecx, [esp+8]
    xor edx, edx
    call :Reference
    test eax, eax
    js :NtDuplicateObject.end

    mov ebx, ecx
    test dword ptr [esp+16], 1
    je :NtDuplicateObject.insert

    push dword ptr [esp+8]
    call :NtClose

    NtDuplicateObject.insert:
        push dword ptr [esp+12]
        push 0
        push 0
        push ebx
        call :ObInsertObject

    NtDuplicateObject.end:
        pop ebx
        ret 12


//==============================================================================
// Events, mutants, semaphores and timers with handles
//==============================================================================

NtCreateEvent:                              // address for the handle, Attributes, Type, State
    mov eax, $c000000d
    cmp dword ptr [esp+12], 1
    ja :NtCreateEvent.end

    push $10
    push 0
    push :ExEventObjectType
    call :CreateObject
    test eax, eax
    je :NoMemory16

    push eax
    push dword ptr [esp+20]
    push dword ptr [esp+20]
    push eax
    call :KeInitializeEvent
    jmp :InsertNew16

    NtCreateEvent.end:
        ret 16


//------------------------------------------------------------------------------
// The object is on the stack, in front of the return address and 4 arguments, of
// which the first is the address for the handle
//------------------------------------------------------------------------------
InsertNew16:
    pop eax
    push dword ptr [esp+4]
    push 0
    push dword ptr [esp+16]
    push eax
    call :ObInsertObject
    ret 16


//------------------------------------------------------------------------------
NoMemory16:
    mov eax, $c0000017
    ret 16


//------------------------------------------------------------------------------
NtCreateSemaphore:                          // address for the handle, Attributes, Count, Limit
    mov eax, $c000000d
    mov ecx, [esp+16]
    test ecx, ecx
    jle :NtCreateSemaphore.end
    cmp [esp+12], ecx                       // as unsigned numbers, so not below 0 either
    ja :NtCreateSemaphore.end

    push $14
    push 0
    push :ExSemaphoreObjectType
    call :CreateObject
    test eax, eax
    je :NoMemory16

    push eax
    push dword ptr [esp+20]
    push dword ptr [esp+20]
    push eax
    call :KeInitializeSemaphore
    jmp :InsertNew16

    NtCreateSemaphore.end:
        ret 16


//------------------------------------------------------------------------------
NtCreateMutant:                             // address for the handle, Attributes, Owned
    push $20
    push 0
    push :ExMutantObjectType
    call :CreateObject
    test eax, eax
    je :NoMemory12

    push eax
    push dword ptr [esp+16]
    push eax
    call :KeInitializeMutant


//------------------------------------------------------------------------------
InsertNew12:                                // the same with 3 arguments
    pop eax
    push dword ptr [esp+4]
    push 0
    push dword ptr [esp+16]
    push eax
    call :ObInsertObject
    ret 12


//------------------------------------------------------------------------------
NoMemory12:
    mov eax, $c0000017
    ret 12


//------------------------------------------------------------------------------
NtCreateTimer:                              // address for the handle, Attributes, Type
    mov eax, $c000000d
    cmp dword ptr [esp+12], 1
    ja :NtCreateTimer.end

    push $70
    push 0
    push :ExTimerObjectType
    call :CreateObject
    test eax, eax
    je :NoMemory12

    push eax
    push eax
    lea ecx, [eax+:HTimer.Dpc]
    push :TimerDpc
    push ecx
    call :KeInitializeDpc
    mov eax, [esp]
    push dword ptr [esp+16]
    push eax
    call :KeInitializeTimerEx
    jmp :InsertNew12

    NtCreateTimer.end:
        ret 12


//------------------------------------------------------------------------------
DeleteMutant:                               // Object: no thread owns it any more
    push ebx
    mov ebx, [esp+8]
    call :KeRaiseIrqlToDpcLevel
    push eax
    cmp dword ptr [ebx+:Mutant.Owner], 0
    je :DeleteMutant.end

    lea ecx, [ebx+:Mutant.Entry]
    call :Unlink

    DeleteMutant.end:
        pop ecx
        call :KfLowerIrql
        pop ebx
        ret 4


//------------------------------------------------------------------------------
DeleteTimer:                                // Object
    mov ecx, [esp+4]
    call :StopTimer
    ret 4


//==============================================================================
// Using them
//==============================================================================

NtSetEvent:                                 // Handle, address for the old state or 0
    mov eax, :KeSetEvent
    jmp :EventCall


//------------------------------------------------------------------------------
NtPulseEvent:                               // Handle, address for the old state or 0
    mov eax, :KePulseEvent


//------------------------------------------------------------------------------
EventCall:                                  // eax = function
    push ebx
    push eax
    mov ecx, [esp+12]
    mov edx, :ExEventObjectType
    call :Reference
    pop edx
    test eax, eax
    js :EventCall.end

    mov ebx, ecx
    push 0
    push 0
    push ebx
    call edx
    mov ecx, [esp+12]
    call :StoreAndRelease

    EventCall.end:
        pop ebx
        ret 8


//------------------------------------------------------------------------------
StoreAndRelease:                            // eax = value, ecx = address for it or 0, ebx = object. Gives 0
    test ecx, ecx
    je :StoreAndRelease.release

    mov [ecx], eax

    StoreAndRelease.release:
        mov ecx, ebx
        call :ObfDereferenceObject
        xor eax, eax
        ret


//------------------------------------------------------------------------------
NtClearEvent:                               // Handle
    mov ecx, [esp+4]
    mov edx, :ExEventObjectType
    call :Reference
    test eax, eax
    js :NtClearEvent.end

    mov dword ptr [ecx+:Obj.Signal], 0
    call :ObfDereferenceObject
    xor eax, eax

    NtClearEvent.end:
        ret 4


//------------------------------------------------------------------------------
NtReleaseSemaphore:                         // Handle, Increment, address for the old count or 0
    push ebx
    push esi
    mov eax, $c000000d
    cmp dword ptr [esp+16], 0
    jle :NtReleaseSemaphore.end

    mov ecx, [esp+12]
    mov edx, :ExSemaphoreObjectType
    call :Reference
    test eax, eax
    js :NtReleaseSemaphore.end

    mov esi, ecx
    mov edx, [esp+16]
    xor ebx, ebx
    call :ReleaseSemaphore
    mov ecx, [esp+20]
    jmp :ReleaseDone

    NtReleaseSemaphore.end:
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
ReleaseDone:                                // of three arguments: eax = value, edx = status, ecx = address, esi = object
    test edx, edx
    jne :ReleaseDone.release
    test ecx, ecx
    je :ReleaseDone.release

    mov [ecx], eax

    ReleaseDone.release:
        push edx
        mov ecx, esi
        call :ObfDereferenceObject
        pop eax
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
NtReleaseMutant:                            // Handle, address for the old state or 0
    push ebx
    push esi
    mov ecx, [esp+12]
    mov edx, :ExMutantObjectType
    call :Reference
    test eax, eax
    js :NtReleaseMutant.end

    mov esi, ecx
    xor edx, edx
    xor ebx, ebx
    call :ReleaseMutant
    test edx, edx
    jne :NtReleaseMutant.release

    mov ecx, [esp+16]
    test ecx, ecx
    je :NtReleaseMutant.release

    mov [ecx], eax

    NtReleaseMutant.release:
        push edx
        mov ecx, esi
        call :ObfDereferenceObject
        pop eax

    NtReleaseMutant.end:
        pop esi
        pop ebx
        ret 8


//==============================================================================
// What they are like now
//==============================================================================

NtQueryEvent:                               // Handle, Information: type, state
    mov ecx, [esp+4]
    mov edx, :ExEventObjectType
    call :Reference
    test eax, eax
    js :QueryEnd

    mov edx, [esp+8]
    movzx eax, byte ptr [ecx]
    mov [edx], eax
    mov eax, [ecx+:Obj.Signal]
    mov [edx+4], eax


//------------------------------------------------------------------------------
QueryRelease:                               // ecx = object. The end of functions with two arguments
    call :ObfDereferenceObject
    xor eax, eax

QueryEnd:
    ret 8


//------------------------------------------------------------------------------
NtQuerySemaphore:                           // Handle, Information: count, limit
    mov ecx, [esp+4]
    mov edx, :ExSemaphoreObjectType
    call :Reference
    test eax, eax
    js :QueryEnd

    mov edx, [esp+8]
    mov eax, [ecx+:Obj.Signal]
    mov [edx], eax
    mov eax, [ecx+:Semaphore.Limit]
    mov [edx+4], eax
    jmp :QueryRelease


//------------------------------------------------------------------------------
NtQueryMutant:                              // Handle, Information: state, bytes: owned by this thread, abandoned
    mov ecx, [esp+4]
    mov edx, :ExMutantObjectType
    call :Reference
    test eax, eax
    js :QueryEnd

    mov edx, [esp+8]
    mov eax, [ecx+:Obj.Signal]
    mov [edx], eax
    mov eax, [ecx+:Mutant.Owner]
    cmp eax, [:Pcr.Thread]
    sete al
    mov [edx+4], al
    mov al, [ecx+:Mutant.Abandoned]
    mov [edx+5], al
    jmp :QueryRelease


//------------------------------------------------------------------------------
NtQueryTimer:                               // Handle, Information: time left (8), byte: signaled
    mov ecx, [esp+4]
    mov edx, :ExTimerObjectType
    call :Reference
    test eax, eax
    js :QueryEnd

    push ebx
    push ecx
    mov ebx, ecx
    call :KeQueryInterruptTime
    mov ecx, [esp+16]
    push eax
    mov eax, [ebx+:Obj.Signal]
    mov [ecx+8], al
    pop eax
    sub eax, [ebx+:Timer.Due]
    sbb edx, [ebx+:Timer.Due+4]
    neg eax                                 // due - now
    adc edx, 0
    neg edx
    mov [ecx], eax
    mov [ecx+4], edx
    pop ecx
    pop ebx
    jmp :QueryRelease


//==============================================================================
// Timers with handles, whose time may bring an APC
//==============================================================================

//------------------------------------------------------------------------------
// Handle, address of Time, Routine or 0, Mode, Context, WakeTimer, Period, address for the old state or 0
//------------------------------------------------------------------------------
NtSetTimerEx:
    push ebp
    mov ebp, esp
    push ebx
    mov eax, $c000000d
    cmp dword ptr [ebp+32], 0
    jl :NtSetTimerEx.end

    mov ecx, [ebp+8]
    mov edx, :ExTimerObjectType
    call :Reference
    test eax, eax
    js :NtSetTimerEx.end

    mov ebx, ecx
    call :StopTimer
    mov ecx, [ebp+36]
    test ecx, ecx
    je :NtSetTimerEx.routine

    mov eax, [ebx+:Obj.Signal]
    mov [ecx], al

    NtSetTimerEx.routine:
        xor ecx, ecx                        // DPC
        cmp dword ptr [ebp+16], 0
        je :NtSetTimerEx.set

        mov ecx, [:Pcr.Thread]
        mov [ebx+:HTimer.Thread], ecx
        call :ObfReferenceObject
        push dword ptr [ebp+24]
        push dword ptr [ebp+20]
        push dword ptr [ebp+16]
        push :KeepApc
        push :TimerApc
        push ecx
        lea eax, [ebx+:HTimer.Apc]
        push eax
        call :KeInitializeApc
        lea ecx, [ebx+:HTimer.Dpc]

    NtSetTimerEx.set:
        push ecx
        push dword ptr [ebp+32]
        mov eax, [ebp+12]
        push dword ptr [eax+4]
        push dword ptr [eax]
        push ebx
        call :KeSetTimerEx
        mov ecx, ebx
        call :ObfDereferenceObject
        xor eax, eax

    NtSetTimerEx.end:
        pop ebx
        pop ebp
        ret 32


//------------------------------------------------------------------------------
NtCancelTimer:                              // Handle, address for the old state or 0
    push ebx
    mov ecx, [esp+8]
    mov edx, :ExTimerObjectType
    call :Reference
    test eax, eax
    js :NtCancelTimer.end

    mov ebx, ecx
    call :StopTimer
    mov ecx, [esp+12]
    test ecx, ecx
    je :NtCancelTimer.release

    mov eax, [ebx+:Obj.Signal]
    mov [ecx], al

    NtCancelTimer.release:
        mov ecx, ebx
        call :ObfDereferenceObject
        xor eax, eax

    NtCancelTimer.end:
        pop ebx
        ret 8


//------------------------------------------------------------------------------
// Also takes back its DPC and its APC, and lets go of the thread
//------------------------------------------------------------------------------
StopTimer:                                  // ecx = timer that has a handle
    push ebx
    push esi
    mov esi, ecx
    call :KeRaiseIrqlToDpcLevel
    push eax
    push esi
    call :KeCancelTimer
    lea eax, [esi+:HTimer.Dpc]
    push eax
    call :KeRemoveQueueDpc
    lea ebx, [esi+:HTimer.Apc]
    cmp byte ptr [ebx+:Apc.Inserted], 0
    je :StopTimer.thread

    call :TakeApc

    StopTimer.thread:
        xor ecx, ecx
        xchg ecx, [esi+:HTimer.Thread]
        test ecx, ecx
        je :StopTimer.end

        call :ObfDereferenceObject

    StopTimer.end:
        pop ecx
        call :KfLowerIrql
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
TimerDpc:                                   // Dpc, timer, time (8)
    mov ecx, [esp+8]
    mov eax, [esp+12]
    mov edx, [esp+16]
    push 0
    push edx
    push eax
    add ecx, :HTimer.Apc
    push ecx
    call :KeInsertQueueApc
    ret 16


//------------------------------------------------------------------------------
TimerApc:                                   // Apc, addresses of routine, context and arguments: nothing to free
    ret 20


//------------------------------------------------------------------------------
KeepApc:                                    // Apc
    ret 4


//==============================================================================
// Waiting for handles
//==============================================================================

NtWaitForSingleObject:                      // Handle, Alertable, address of Timeout
    lea ecx, [esp+4]
    push dword ptr [ecx+8]
    push dword ptr [ecx+4]
    push 1
    push dword ptr [ecx]
    call :NtWaitForSingleObjectEx
    ret 12


//------------------------------------------------------------------------------
NtWaitForSingleObjectEx:                    // Handle, Mode, Alertable, address of Timeout
    push ebx
    mov ecx, [esp+8]
    xor edx, edx
    call :Reference
    test eax, eax
    js :NtWaitForSingleObjectEx.end

    mov ebx, ecx
    call :WaitPart
    lea edx, [esp+12]                       // mode, alertable, time
    push dword ptr [edx+8]
    push dword ptr [edx+4]
    push dword ptr [edx]
    push 6
    push ecx
    call :KeWaitForSingleObject
    push eax
    mov ecx, ebx
    call :ObfDereferenceObject
    pop eax

    NtWaitForSingleObjectEx.end:
        pop ebx
        ret 16


//------------------------------------------------------------------------------
WaitPart:                                   // ecx = object. Gives ecx = its part to wait for. Changes eax
    mov eax, [ecx+:Header.Type]
    mov eax, [eax+:Type.Default]
    test eax, eax
    js :WaitPart.address                    // one for all objects of the type

    add ecx, eax
    ret

    WaitPart.address:
        mov ecx, eax
        ret


//------------------------------------------------------------------------------
NtWaitForMultipleObjectsEx:                 // Count, Handles, Type, Mode, Alertable, address of Timeout
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 512                            // 64 objects, and 64 parts to wait for
    mov edi, $c00000ef
    mov eax, [ebp+8]
    dec eax
    cmp eax, 64
    jae :NtWaitForMultipleObjectsEx.end

    xor esi, esi

    NtWaitForMultipleObjectsEx.next:
        mov eax, [ebp+12]
        mov ecx, [eax+esi*4]
        xor edx, edx
        call :Reference
        mov edi, eax
        test eax, eax
        js :NtWaitForMultipleObjectsEx.release

        mov [esp+esi*4], ecx
        call :WaitPart
        mov [esp+esi*4+256], ecx
        inc esi
        cmp esi, [ebp+8]
        jne :NtWaitForMultipleObjectsEx.next

    lea eax, [esp+256]
    mov ecx, [ebp+24]
    mov edx, [ebp+20]
    push 0
    push dword ptr [ebp+28]
    push ecx
    push edx
    push 6
    push dword ptr [ebp+16]
    push eax
    push esi
    call :KeWaitForMultipleObjects
    mov edi, eax

    NtWaitForMultipleObjectsEx.release:
        dec esi
        js :NtWaitForMultipleObjectsEx.end

        mov ecx, [esp+esi*4]
        call :ObfDereferenceObject
        jmp :NtWaitForMultipleObjectsEx.release

    NtWaitForMultipleObjectsEx.end:
        mov eax, edi
        add esp, 512
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 24


//------------------------------------------------------------------------------
NtSignalAndWaitForSingleObjectEx:           // Handle to signal, Handle, Mode, Alertable, address of Timeout
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ecx, [ebp+12]
    xor edx, edx
    call :Reference
    mov edi, eax
    test eax, eax
    js :NtSignalAndWaitForSingleObjectEx.end

    mov ebx, ecx
    mov ecx, [ebp+8]
    xor edx, edx
    call :Reference
    mov edi, eax
    test eax, eax
    js :NtSignalAndWaitForSingleObjectEx.release

    mov esi, ecx
    push ebx
    mov ebx, 1                              // stay at level 2 up to the wait
    xor edi, edi
    mov eax, [esi+:Header.Type]
    cmp eax, :ExEventObjectType
    je :NtSignalAndWaitForSingleObjectEx.event
    cmp eax, :ExSemaphoreObjectType
    je :NtSignalAndWaitForSingleObjectEx.semaphore
    cmp eax, :ExMutantObjectType
    je :NtSignalAndWaitForSingleObjectEx.mutant

    mov edi, $c0000024
    jmp :NtSignalAndWaitForSingleObjectEx.signaled

    NtSignalAndWaitForSingleObjectEx.event:
        push 1
        push 0
        push esi
        call :KeSetEvent
        jmp :NtSignalAndWaitForSingleObjectEx.signaled

    NtSignalAndWaitForSingleObjectEx.semaphore:
        mov edx, 1
        call :ReleaseSemaphore
        mov edi, edx
        jmp :NtSignalAndWaitForSingleObjectEx.signaled

    NtSignalAndWaitForSingleObjectEx.mutant:
        xor edx, edx
        call :ReleaseMutant
        mov edi, edx

    NtSignalAndWaitForSingleObjectEx.signaled:
        pop ebx
        test edi, edi
        jne :NtSignalAndWaitForSingleObjectEx.both

        mov ecx, ebx
        call :WaitPart
        mov eax, [ebp+20]
        mov edx, [ebp+16]
        push dword ptr [ebp+24]
        push eax
        push edx
        push 6
        push ecx
        call :KeWaitForSingleObject
        mov edi, eax

    NtSignalAndWaitForSingleObjectEx.both:
        mov ecx, esi
        call :ObfDereferenceObject

    NtSignalAndWaitForSingleObjectEx.release:
        mov ecx, ebx
        call :ObfDereferenceObject

    NtSignalAndWaitForSingleObjectEx.end:
        mov eax, edi
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 20


//==============================================================================
// Threads by handle
//==============================================================================

NtSuspendThread:                            // Handle, address for the old count or 0
    push ebx
    mov ecx, [esp+8]
    mov edx, :PsThreadObjectType
    call :Reference
    test eax, eax
    js :NtSuspendThread.end

    mov ebx, ecx
    mov eax, $c000004b
    cmp byte ptr [ebx+:Th.Terminated], 0
    jne :NtSuspendThread.failed

    mov eax, $c000004a
    cmp byte ptr [ebx+:Th.SuspendCount], 127
    je :NtSuspendThread.failed

    push ebx
    call :KeSuspendThread
    mov ecx, [esp+12]
    call :StoreAndRelease

    NtSuspendThread.end:
        pop ebx
        ret 8

    NtSuspendThread.failed:
        push eax
        mov ecx, ebx
        call :ObfDereferenceObject
        pop eax
        pop ebx
        ret 8


//------------------------------------------------------------------------------
NtResumeThread:                             // Handle, address for the old count or 0
    push ebx
    mov ecx, [esp+8]
    mov edx, :PsThreadObjectType
    call :Reference
    test eax, eax
    js :NtResumeThread.end

    mov ebx, ecx
    push ebx
    call :KeResumeThread
    mov ecx, [esp+12]
    call :StoreAndRelease

    NtResumeThread.end:
        pop ebx
        ret 8
