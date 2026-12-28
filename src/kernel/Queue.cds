/*******************************************************************************
 Kernel - queues: requests that wait for a device, work that waits for threads
 ******************************************************************************/

processor x86

define Queue.Busy           $03             // device queue, $0c bytes: 1 the device works
define Queue.List           $04
define Wait.Key             $08             // its entries, $10 bytes: what they are sorted by
define Wait.Inserted        $0c

define Work.List            $10             // queue for threads, $28 bytes. Obj.Signal is the number of entries
define Work.Threads         $1c             // how many threads should work at the same time
define Work.ThreadList      $20

define Packet.Key           $08             // entry of a completion port, $18 bytes
define Packet.Context       $0c
define Packet.Status        $10
define Packet.Bytes         $14


//==============================================================================
// Device queues: the first request finds the device free and is not queued
//==============================================================================

KeInitializeDeviceQueue:                    // Queue
    mov ecx, [esp+4]
    mov dword ptr [ecx], $000c0014
    add ecx, :Queue.List
    call :InitList
    ret 4


//------------------------------------------------------------------------------
KeInsertDeviceQueue:                        // Queue, Entry. Gives 0 if the device was free
    mov ecx, [esp+4]
    mov edx, [esp+8]
    pushfd
    cli
    xor eax, eax
    mov [edx+:Wait.Inserted], al
    cmp [ecx+:Queue.Busy], al
    mov byte ptr [ecx+:Queue.Busy], 1
    je :KeInsertDeviceQueue.end

    mov byte ptr [edx+:Wait.Inserted], 1
    add ecx, :Queue.List
    call :InsertTail
    mov eax, 1

    KeInsertDeviceQueue.end:
        popfd
        ret 8


//------------------------------------------------------------------------------
KeInsertByKeyDeviceQueue:                   // Queue, Entry, Key. Gives 0 if the device was free
    push ebx
    mov ecx, [esp+8]
    mov edx, [esp+12]
    mov ebx, [esp+16]
    pushfd
    cli
    mov [edx+:Wait.Key], ebx
    xor eax, eax
    mov [edx+:Wait.Inserted], al
    cmp [ecx+:Queue.Busy], al
    mov byte ptr [ecx+:Queue.Busy], 1
    je :KeInsertByKeyDeviceQueue.end

    mov byte ptr [edx+:Wait.Inserted], 1
    add ecx, :Queue.List
    mov eax, ecx

    KeInsertByKeyDeviceQueue.next:          // in front of the first one with a larger key
        mov eax, [eax]
        cmp eax, ecx
        je :KeInsertByKeyDeviceQueue.put
        cmp ebx, [eax+:Wait.Key]
        jae :KeInsertByKeyDeviceQueue.next

    KeInsertByKeyDeviceQueue.put:
        mov ecx, eax
        call :InsertTail
        mov eax, 1

    KeInsertByKeyDeviceQueue.end:
        popfd
        pop ebx
        ret 12


//------------------------------------------------------------------------------
KeRemoveDeviceQueue:                        // Queue. Gives the next entry, or 0: then the device is free
    mov ecx, [esp+4]
    pushfd
    cli
    lea edx, [ecx+:Queue.List]
    mov eax, [edx]
    cmp eax, edx
    call :TakeWaiting
    popfd
    ret 4


//------------------------------------------------------------------------------
KeRemoveByKeyDeviceQueue:                   // Queue, Key. Gives the first entry from that key on, else the first of all, or 0
    push ebx
    mov ecx, [esp+8]
    mov ebx, [esp+12]
    pushfd
    cli
    lea edx, [ecx+:Queue.List]
    mov eax, edx

    KeRemoveByKeyDeviceQueue.next:
        mov eax, [eax]
        cmp eax, edx
        je :KeRemoveByKeyDeviceQueue.first
        cmp [eax+:Wait.Key], ebx
        jb :KeRemoveByKeyDeviceQueue.next

    KeRemoveByKeyDeviceQueue.take:
        cmp eax, edx
        call :TakeWaiting
        popfd
        pop ebx
        ret 8

    KeRemoveByKeyDeviceQueue.first:
        mov eax, [edx]
        jmp :KeRemoveByKeyDeviceQueue.take


//------------------------------------------------------------------------------
TakeWaiting:                                // ecx = queue, eax = entry; the zero flag is set if there is none. Gives it or 0
    jne :TakeWaiting.take

    mov byte ptr [ecx+:Queue.Busy], 0
    xor eax, eax
    ret

    TakeWaiting.take:
        mov byte ptr [eax+:Wait.Inserted], 0
        push eax
        mov ecx, eax
        call :Unlink
        pop eax
        ret


//------------------------------------------------------------------------------
KeRemoveEntryDeviceQueue:                   // Queue, Entry. Gives 1 if it was in the queue
    mov ecx, [esp+8]
    pushfd
    cli
    movzx eax, byte ptr [ecx+:Wait.Inserted]
    mov byte ptr [ecx+:Wait.Inserted], 0
    test eax, eax
    je :KeRemoveEntryDeviceQueue.end

    call :Unlink
    mov eax, 1

    KeRemoveEntryDeviceQueue.end:
        popfd
        ret 8


//==============================================================================
// Queues that threads wait for
//==============================================================================

KeInitializeQueue:                          // Queue, Threads or 0
    push ebx
    mov ebx, [esp+8]
    mov dword ptr [ebx], $000a0004
    mov dword ptr [ebx+:Obj.Signal], 0
    lea ecx, [ebx+:Obj.Waiting]
    call :InitList
    lea ecx, [ebx+:Work.List]
    call :InitList
    lea ecx, [ebx+:Work.ThreadList]
    call :InitList
    mov dword ptr [ebx+$18], 0
    mov eax, [esp+12]
    cmp eax, 1                              // 0: as many as there are processors
    adc eax, 0
    mov [ebx+:Work.Threads], eax
    pop ebx
    ret 8


//------------------------------------------------------------------------------
KeInsertHeadQueue:                          // Queue, Entry. Gives the number of entries before
    mov eax, :InsertHead
    jmp :QueueWork


//------------------------------------------------------------------------------
KeInsertQueue:                              // Queue, Entry. Gives the number of entries before
    mov eax, :InsertTail


//------------------------------------------------------------------------------
QueueWork:                                  // eax = function for the list
    push ebx
    push esi
    push edi
    mov edi, eax
    mov ebx, [esp+16]
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov esi, [ebx+:Obj.Signal]
    lea ecx, [ebx+:Work.List]
    mov edx, [esp+24]
    call edi
    inc dword ptr [ebx+:Obj.Signal]
    mov ecx, ebx
    call :WaitTest
    pop ecx
    call :KfLowerIrql
    mov eax, esi
    pop edi
    pop esi
    pop ebx
    ret 8


//------------------------------------------------------------------------------
// The end of a wait takes one from Obj.Signal, so there is an entry for this thread
//------------------------------------------------------------------------------
KeRemoveQueue:                              // Queue, Mode, address of Timeout. Gives the entry, or the status of the wait
    mov edx, [esp+12]
    mov ecx, [esp+8]
    mov eax, [esp+4]
    push edx
    push 0
    push ecx
    push 15
    push eax
    call :KeWaitForSingleObject
    test eax, eax
    jne :KeRemoveQueue.end

    mov ecx, [esp+4]
    pushfd
    cli
    mov ecx, [ecx+:Work.List]
    push ecx
    call :Unlink
    pop eax
    mov dword ptr [eax], 0
    popfd

    KeRemoveQueue.end:
        ret 12


//------------------------------------------------------------------------------
KeRundownQueue:                             // Queue. Gives the first of its entries, which are a ring now, or 0
    mov ecx, [esp+4]
    pushfd
    cli
    mov dword ptr [ecx+:Obj.Signal], 0
    add ecx, :Work.List
    mov eax, [ecx]
    cmp eax, ecx
    je :KeRundownQueue.none

    push eax
    push ecx
    call :Unlink
    pop ecx
    call :InitList
    pop eax
    popfd
    ret 4

    KeRundownQueue.none:
        xor eax, eax
        popfd
        ret 4


//==============================================================================
// Completion ports: such a queue with a handle, that hears of finished transfers
//==============================================================================

memalign quad

IoCompletionObjectType:                     // as in Object.cds
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, :DeletePort, 0, 0, $706d6f43


//------------------------------------------------------------------------------
DeletePort:                                 // Object
    push ebx
    push esi
    push dword ptr [esp+12]
    call :KeRundownQueue
    mov ebx, eax
    mov esi, eax
    test eax, eax
    je :DeletePort.end

    DeletePort.next:
        mov eax, esi
        mov esi, [esi]
        push eax
        call :ExFreePool
        cmp esi, ebx
        jne :DeletePort.next

    DeletePort.end:
        pop esi
        pop ebx
        ret 4


//------------------------------------------------------------------------------
NtCreateIoCompletion:                       // address for the handle, Access, Attributes, Threads
    push $28
    push 0
    push :IoCompletionObjectType
    call :CreateObject
    test eax, eax
    je :NoMemory16

    push eax
    push dword ptr [esp+20]
    push eax
    call :KeInitializeQueue
    pop eax
    push dword ptr [esp+4]
    push 0
    push dword ptr [esp+20]
    push eax
    call :ObInsertObject
    ret 16


//------------------------------------------------------------------------------
IoSetIoCompletion:                          // Port, Key, Context, Status, Bytes
    push $18
    call :ExAllocatePool
    test eax, eax
    je :IoSetIoCompletion.full

    mov ecx, [esp+8]
    mov [eax+:Packet.Key], ecx
    mov ecx, [esp+12]
    mov [eax+:Packet.Context], ecx
    mov ecx, [esp+16]
    mov [eax+:Packet.Status], ecx
    mov ecx, [esp+20]
    mov [eax+:Packet.Bytes], ecx
    push eax
    push dword ptr [esp+8]
    call :KeInsertQueue
    xor eax, eax
    ret 20

    IoSetIoCompletion.full:
        mov eax, $c000009a
        ret 20


//------------------------------------------------------------------------------
NtSetIoCompletion:                          // Handle, Key, Context, Status, Bytes
    push ebx
    mov ecx, [esp+8]
    mov edx, :IoCompletionObjectType
    call :Reference
    test eax, eax
    js :NtSetIoCompletion.end

    mov ebx, ecx
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push ebx
    call :IoSetIoCompletion
    push eax
    mov ecx, ebx
    call :ObfDereferenceObject
    pop eax

    NtSetIoCompletion.end:
        pop ebx
        ret 20


//------------------------------------------------------------------------------
NtRemoveIoCompletion:                       // Handle, addresses for Key, Context and IoStatus, address of Timeout
    push ebx
    push esi
    mov ecx, [esp+12]
    mov edx, :IoCompletionObjectType
    call :Reference
    test eax, eax
    js :NtRemoveIoCompletion.end

    mov ebx, ecx
    push dword ptr [esp+28]
    push 1
    push ebx
    call :KeRemoveQueue
    mov esi, eax
    cmp esi, $102                           // no entry: a status
    jbe :NtRemoveIoCompletion.release

    mov ecx, [esp+16]
    mov eax, [esi+:Packet.Key]
    mov [ecx], eax
    mov ecx, [esp+20]
    mov eax, [esi+:Packet.Context]
    mov [ecx], eax
    mov ecx, [esp+24]
    mov eax, [esi+:Packet.Status]
    mov [ecx], eax
    mov eax, [esi+:Packet.Bytes]
    mov [ecx+4], eax
    push esi
    call :ExFreePool
    xor esi, esi

    NtRemoveIoCompletion.release:
        mov ecx, ebx
        call :ObfDereferenceObject
        mov eax, esi

    NtRemoveIoCompletion.end:
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
NtQueryIoCompletion:                        // Handle, address for the number of entries
    mov ecx, [esp+4]
    mov edx, :IoCompletionObjectType
    call :Reference
    test eax, eax
    js :NtQueryIoCompletion.end

    mov edx, [esp+8]
    mov eax, [ecx+:Obj.Signal]
    mov [edx], eax
    call :ObfDereferenceObject
    xor eax, eax

    NtQueryIoCompletion.end:
        ret 8
