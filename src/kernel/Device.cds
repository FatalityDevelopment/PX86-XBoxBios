/*******************************************************************************
 Kernel - devices and the requests to them

 A driver has functions for each kind of request, Driver.Major. A request (IRP) has a place
 for each driver that it goes through, the last one first, and comes back through them when
 it is complete.

 The kernel has devices of this kind for the volumes of the hard disk and for the DVD drive.
 Those of programs can be opened by name if they have sectors, such as memory cards: they get
 sector numbers from $80000000 on, $01000000 for each, and the file system of Fatx.cds.
 ******************************************************************************/

processor x86

define Driver.StartIo       $00
define Driver.Delete        $04
define Driver.Major         $0c             // 14 functions
define Major.Read           2
define Major.Write          3
define Major.Control        10
define Major.Internal       11

define Dev.Users            $04             // device, $48 bytes, then those of its driver
define Dev.Driver           $08
define Dev.Mounted          $0c
define Dev.Irp              $10             // the one that it works on
define Dev.Flags            $14
define Dev.Extension        $18
define Dev.Type             $1c
define Dev.Stack            $1e             // places that a request needs
define Dev.Deleted          $1f
define Dev.Sector           $20
define Dev.Queue            $28
define Dev.Lock             $34
define Dev.Bytes            $48

define Irp.Flags            $04             // request, $68 bytes, then its places
define Irp.Thread           $08             // in the list of a thread
define Irp.Status           $10
define Irp.Information      $14
define Irp.Count            $18             // of its places
define Irp.Current          $19
define Irp.Pending          $1a
define Irp.Cancel           $1b
define Irp.UserStatus       $1c
define Irp.UserEvent        $20
define Irp.Buffer           $30
define Irp.Entry            $3c             // in a device queue
define Irp.Owner            $50
define Irp.Place            $5c
define Irp.Bytes            $68

define Place.Control        $03             // $24 bytes. 1: later, then call the routine if it was $20 canceled, $40 good, $80 bad
define Place.Length         $04
define Place.Offset         $0c
define Place.Code           $10
define Place.Device         $14
define Place.Routine        $1c
define Place.Context        $20
define Place.Bytes          $24

define Vol.Device           $28             // only of programs' devices
define Vol.DeviceBytes      $30
define DeviceVolumes        8
define DeviceRoom           $0180           // for all of them
define DeviceEnd            $88000000       // sector behind the last one


//==============================================================================
// Devices
//==============================================================================

memalign quad

IoDeviceObjectType:                         // as in Object.cds
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $69766544

KernelDriver:
    .word 0, 0, 0
    .word :IoInvalidDeviceRequest, :IoInvalidDeviceRequest, :KernelTransfer, :KernelTransfer
    .word :IoInvalidDeviceRequest, :IoInvalidDeviceRequest, :IoInvalidDeviceRequest, :IoInvalidDeviceRequest
    .word :IoInvalidDeviceRequest, :IoInvalidDeviceRequest, :KernelControl, :KernelControl
    .word :IoInvalidDeviceRequest, :IoInvalidDeviceRequest


//------------------------------------------------------------------------------
SetupDevices:                               // Those of the kernel, and room for the volumes of others
    push ebx
    push esi
    push edi
    sub esp, 40                             // string, device, name
    mov eax, :DeviceRoom
    call :NewNode
    mov [:K.DeviceVolumes], eax
    mov dword ptr [esp], :DeviceLength
    mov dword ptr [esp+4], :DeviceText
    mov ecx, 2
    xor ebx, ebx
    call :SetupDevices.make
    cmp dword ptr [:K.DiskSectors], 0
    je :SetupDevices.end

    mov esi, :DiskText
    lea edi, [esp+12]
    mov [esp+4], edi
    mov word ptr [esp], :DiskLength+1
    mov ecx, :DiskLength
    rep movsb
    mov byte ptr [edi], $30
    mov ebx, :K.Volumes

    SetupDevices.next:
        mov ecx, 7
        call :SetupDevices.make
        inc byte ptr [edi]
        add ebx, :Vol.Size
        cmp byte ptr [edi], :VolumeCount+$30
        jne :SetupDevices.next

    SetupDevices.end:
        add esp, 40
        pop edi
        pop esi
        pop ebx
        ret

    SetupDevices.make:                      // ecx = type, ebx = volume or 0
        lea eax, [esp+12]
        lea edx, [esp+4]
        push eax
        push 0
        push ecx
        push edx
        push 4
        push :KernelDriver
        call :IoCreateDevice
        test eax, eax
        js :SetupDevices.made

        mov eax, [esp+12]
        mov [eax+:Dev.Bytes], ebx
        and dword ptr [eax+:Dev.Flags], $ffffffef

    SetupDevices.made:
        ret


//------------------------------------------------------------------------------
IoCreateDevice:                             // Driver, Size, Name or 0, Type, Exclusive, address for the device
    push ebp
    mov ebp, esp
    push ebx
    push esi
    mov eax, [ebp+28]
    mov dword ptr [eax], 0
    mov eax, [ebp+12]
    add eax, :Dev.Bytes
    push eax
    push 0
    push :IoDeviceObjectType
    call :CreateObject
    mov ebx, eax
    mov eax, $c000009a
    test ebx, ebx
    je :IoCreateDevice.end

    mov eax, [ebp+12]
    add eax, :Dev.Bytes
    shl eax, 16
    or eax, 3
    mov [ebx], eax
    mov eax, [ebp+8]
    mov [ebx+:Dev.Driver], eax
    mov eax, [ebp+20]
    mov [ebx+:Dev.Type], al
    mov byte ptr [ebx+:Dev.Stack], 1
    movzx ecx, byte ptr [ebp+24]
    neg ecx
    sbb ecx, ecx
    and ecx, 2
    or ecx, $10                             // the driver has not finished yet
    mov [ebx+:Dev.Flags], ecx
    cmp dword ptr [ebp+12], 0
    je :IoCreateDevice.sector

    lea ecx, [ebx+:Dev.Bytes]
    mov [ebx+:Dev.Extension], ecx

    IoCreateDevice.sector:
        mov ecx, $0800
        cmp eax, 2
        je :IoCreateDevice.disk

        mov ecx, $0200
        cmp eax, 7
        je :IoCreateDevice.disk
        cmp eax, $3a
        je :IoCreateDevice.disk

        mov [ebx+:Dev.Mounted], ebx         // no file system belongs to it
        jmp :IoCreateDevice.queue

    IoCreateDevice.disk:
        mov [ebx+:Dev.Sector], ecx

    IoCreateDevice.queue:
        push 1
        push 1
        lea eax, [ebx+:Dev.Lock]
        push eax
        call :KeInitializeEvent
        lea eax, [ebx+:Dev.Queue]
        push eax
        call :KeInitializeDeviceQueue
        cmp dword ptr [ebp+16], 0
        je :IoCreateDevice.good

        sub esp, :NameRoom
        mov edx, esp
        push 0
        push dword ptr [ebp+16]
        push 0
        mov ecx, esp
        call :FullName
        add esp, 12
        mov esi, esp
        test eax, eax
        jne :IoCreateDevice.named

        call :InsertName

    IoCreateDevice.named:
        add esp, :NameRoom
        test eax, eax
        jne :IoCreateDevice.failed

        or dword ptr [ebx+:Header.Flags], :Flag.Permanent
        inc dword ptr [ebx+:Header.Pointers]

    IoCreateDevice.good:
        mov eax, [ebp+28]
        mov [eax], ebx
        xor eax, eax
        jmp :IoCreateDevice.end

    IoCreateDevice.failed:
        push eax
        mov ecx, ebx
        call :ObfDereferenceObject
        pop eax

    IoCreateDevice.end:
        pop esi
        pop ebx
        pop ebp
        ret 24


//------------------------------------------------------------------------------
IoDeleteDevice:                             // Device
    push ebx
    mov ebx, [esp+8]
    mov byte ptr [ebx+:Dev.Deleted], 1
    mov ecx, ebx
    call :FindDeviceVolume
    jne :IoDeleteDevice.name

    push ebx                                // files on it get errors from now on
    mov ebx, eax
    mov ecx, [ebx+:Vol.Start]
    call :ForgetBlocks
    mov dword ptr [ebx+:Vol.Device], 0
    mov dword ptr [ebx+:Vol.Mounted], 0
    pop ebx

    IoDeleteDevice.name:
        mov ecx, ebx
        call :RemoveName
        push ebx
        call :ObMakeTemporaryObject
        mov eax, [ebx+:Dev.Driver]
        test eax, eax
        je :IoDeleteDevice.release

        mov eax, [eax+:Driver.Delete]
        test eax, eax
        je :IoDeleteDevice.release

        push ebx
        call eax

    IoDeleteDevice.release:
        mov ecx, ebx
        call :ObfDereferenceObject
        pop ebx
        ret 4


//==============================================================================
// Requests
//==============================================================================

IoAllocateIrp:                              // Places. Gives it or 0
    push ebx
    push esi
    movzx esi, byte ptr [esp+12]
    imul ebx, esi, :Place.Bytes
    add ebx, :Irp.Bytes
    push ebx
    call :ExAllocatePool
    test eax, eax
    je :IoAllocateIrp.end

    push eax
    push esi
    push ebx
    push eax
    call :IoInitializeIrp
    pop eax

    IoAllocateIrp.end:
        pop esi
        pop ebx
        ret 4


//------------------------------------------------------------------------------
IoFreeIrp:                                  // Request
    push dword ptr [esp+4]
    call :ExFreePool
    ret 4


//------------------------------------------------------------------------------
IoInitializeIrp:                            // Request, Size, Places
    push edi
    mov edi, [esp+8]
    movzx ecx, word ptr [esp+12]
    push edi
    xor eax, eax
    rep stosb
    pop edi
    mov eax, [esp+12]
    shl eax, 16
    or eax, 6
    mov [edi], eax
    movzx eax, byte ptr [esp+16]
    mov [edi+:Irp.Count], al
    imul ecx, eax, :Place.Bytes
    inc eax
    mov [edi+:Irp.Current], al
    lea eax, [edi+ecx+:Irp.Bytes]
    mov [edi+:Irp.Place], eax
    lea ecx, [edi+:Irp.Thread]
    call :InitList
    pop edi
    ret 12


//------------------------------------------------------------------------------
IoQueueThreadIrp:                           // Request: belongs to this thread
    mov edx, [esp+4]
    mov ecx, [:Pcr.Thread]
    mov [edx+:Irp.Owner], ecx
    add ecx, :Th.Irps
    add edx, :Irp.Thread
    pushfd
    cli
    call :InsertTail
    popfd
    ret 4


//------------------------------------------------------------------------------
IoMarkIrpMustComplete:                      // Request
    mov eax, [esp+4]
    or dword ptr [eax+:Irp.Flags], $0800
    ret 4


//------------------------------------------------------------------------------
IofCallDriver:                              // ecx = device, edx = request. Gives the status
    dec byte ptr [edx+:Irp.Current]
    jle :IofCallDriver.none

    mov eax, [edx+:Irp.Place]
    sub eax, :Place.Bytes
    mov [edx+:Irp.Place], eax
    mov [eax+:Place.Device], ecx
    movzx eax, byte ptr [eax]
    push edx
    push ecx
    mov ecx, [ecx+:Dev.Driver]
    call dword ptr [ecx+eax*4+:Driver.Major]
    ret

    IofCallDriver.none:
        xor eax, eax
        push eax
        push eax
        push eax
        push edx
        push $35
        call :KeBugCheckEx


//------------------------------------------------------------------------------
IoInvalidDeviceRequest:                     // Device, Request
    mov ecx, [esp+8]
    mov dword ptr [ecx+:Irp.Status], $c0000010
    mov dword ptr [ecx+:Irp.Information], 0
    xor edx, edx
    call :IofCompleteRequest
    mov eax, $c0000010
    ret 8


//------------------------------------------------------------------------------
// Back through the drivers. A routine that gives $c0000016 keeps the request for itself.
//------------------------------------------------------------------------------
IofCompleteRequest:                         // ecx = request, edx = more priority for who waits
    push ebx
    push esi
    push edi
    mov ebx, ecx

    IofCompleteRequest.next:
        mov al, [ebx+:Irp.Current]
        cmp al, [ebx+:Irp.Count]
        jg :IofCompleteRequest.all

        mov esi, [ebx+:Irp.Place]           // esi = place that is done
        inc byte ptr [ebx+:Irp.Current]
        add dword ptr [ebx+:Irp.Place], :Place.Bytes
        mov al, [esi+:Place.Control]
        and al, 1
        mov [ebx+:Irp.Pending], al
        mov ecx, $40
        cmp dword ptr [ebx+:Irp.Status], 0
        jns :IofCompleteRequest.canceled

        mov ecx, $80

    IofCompleteRequest.canceled:
        cmp byte ptr [ebx+:Irp.Cancel], 0
        je :IofCompleteRequest.wanted

        or ecx, $20

    IofCompleteRequest.wanted:
        mov dl, [ebx+:Irp.Current]
        test [esi+:Place.Control], cl
        je :IofCompleteRequest.pass

        xor eax, eax                        // device of the driver above, or 0
        cmp dl, [ebx+:Irp.Count]
        jg :IofCompleteRequest.call

        mov eax, [ebx+:Irp.Place]
        mov eax, [eax+:Place.Device]

    IofCompleteRequest.call:
        push dword ptr [esi+:Place.Context]
        push ebx
        push eax
        call dword ptr [esi+:Place.Routine]
        cmp eax, $c0000016
        jne :IofCompleteRequest.next

        jmp :IofCompleteRequest.end

    IofCompleteRequest.pass:
        cmp dl, [ebx+:Irp.Count]
        jg :IofCompleteRequest.next

        mov ecx, [ebx+:Irp.Place]
        mov al, [ebx+:Irp.Pending]
        or [ecx+:Place.Control], al
        jmp :IofCompleteRequest.next

    IofCompleteRequest.all:
        mov ecx, [ebx+:Irp.UserStatus]
        test ecx, ecx
        je :IofCompleteRequest.free

        mov eax, [ebx+:Irp.Status]
        mov [ecx], eax
        mov eax, [ebx+:Irp.Information]
        mov [ecx+4], eax

    IofCompleteRequest.free:
        mov edi, [ebx+:Irp.UserEvent]
        pushfd
        cli
        lea ecx, [ebx+:Irp.Thread]
        call :Unlink
        popfd
        push ebx
        call :IoFreeIrp
        test edi, edi
        je :IofCompleteRequest.end

        push 0
        push 0
        push edi
        call :KeSetEvent

    IofCompleteRequest.end:
        pop edi
        pop esi
        pop ebx
        ret


//==============================================================================
// Making requests
//==============================================================================

//------------------------------------------------------------------------------
IoBuildAsynchronousFsdRequest:              // Kind, Device, Buffer, Size, address of Place or 0, IoStatus or 0. Gives it or 0
    push ebx
    push edi
    mov eax, [esp+16]
    movzx eax, byte ptr [eax+:Dev.Stack]
    push eax
    call :IoAllocateIrp
    test eax, eax
    je :IoBuildAsynchronousFsdRequest.end

    mov ebx, eax
    mov edi, [ebx+:Irp.Place]
    sub edi, :Place.Bytes                   // edi = place of the driver
    mov eax, [esp+12]
    mov [edi], al
    mov eax, [esp+20]
    mov [ebx+:Irp.Buffer], eax
    mov eax, [esp+32]
    mov [ebx+:Irp.UserStatus], eax
    mov eax, [esp+24]
    mov [edi+:Place.Length], eax
    mov ecx, [esp+28]
    test ecx, ecx
    je :IoBuildAsynchronousFsdRequest.made

    mov eax, [ecx]
    mov [edi+:Place.Offset], eax
    mov eax, [ecx+4]
    mov [edi+:Place.Offset+4], eax

    IoBuildAsynchronousFsdRequest.made:
        mov eax, ebx

    IoBuildAsynchronousFsdRequest.end:
        pop edi
        pop ebx
        ret 24


//------------------------------------------------------------------------------
IoBuildSynchronousFsdRequest:               // Kind, Device, Buffer, Size, address of Place or 0, Event, IoStatus. Gives it or 0
    push dword ptr [esp+28]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    push dword ptr [esp+24]
    call :IoBuildAsynchronousFsdRequest
    test eax, eax
    je :IoBuildSynchronousFsdRequest.end

    mov ecx, [esp+24]
    mov [eax+:Irp.UserEvent], ecx
    push eax
    push eax
    call :IoQueueThreadIrp
    pop eax

    IoBuildSynchronousFsdRequest.end:
        ret 28


//------------------------------------------------------------------------------
// Code, Device, In, Size, Out, Size, 1 for another driver, Event, IoStatus. Gives it or 0
//------------------------------------------------------------------------------
IoBuildDeviceIoControlRequest:
    push ebp
    mov ebp, esp
    mov eax, [ebp+12]
    movzx eax, byte ptr [eax+:Dev.Stack]
    push eax
    call :IoAllocateIrp
    test eax, eax
    je :IoBuildDeviceIoControlRequest.end

    mov edx, [eax+:Irp.Place]
    sub edx, :Place.Bytes
    movzx ecx, byte ptr [ebp+32]
    neg ecx
    sbb ecx, ecx
    neg ecx
    add ecx, :Major.Control
    mov [edx], cl
    mov ecx, [ebp+28]
    mov [edx+:Place.Length], ecx
    mov ecx, [ebp+16]
    mov [edx+8], ecx
    mov ecx, [ebp+20]
    mov [edx+12], ecx
    mov ecx, [ebp+8]
    mov [edx+:Place.Code], ecx
    mov ecx, [ebp+24]
    mov [eax+:Irp.Buffer], ecx
    mov ecx, [ebp+36]
    mov [eax+:Irp.UserEvent], ecx
    mov ecx, [ebp+40]
    mov [eax+:Irp.UserStatus], ecx
    push eax
    push eax
    call :IoQueueThreadIrp
    pop eax

    IoBuildDeviceIoControlRequest.end:
        pop ebp
        ret 36


//------------------------------------------------------------------------------
// Code, Device, In, Size, Out, Size, address for the bytes or 0, 1 for another driver. Gives the status
//------------------------------------------------------------------------------
IoSynchronousDeviceIoControlRequest:
    push ebp
    mov ebp, esp
    sub esp, 24                             // event (16), status and bytes
    call :SmallEvent
    lea edx, [ebp-8]                        // status, then the event
    push edx
    sub edx, 16
    push edx
    lea edx, [ebp+8]
    push dword ptr [edx+28]
    push dword ptr [edx+20]
    push dword ptr [edx+16]
    push dword ptr [edx+12]
    push dword ptr [edx+8]
    push dword ptr [edx+4]
    push dword ptr [edx]
    call :IoBuildDeviceIoControlRequest
    call :SendRequest
    mov ecx, [ebp+32]
    test ecx, ecx
    je :IoSynchronousDeviceIoControlRequest.end

    mov edx, [ebp-4]
    mov [ecx], edx

    IoSynchronousDeviceIoControlRequest.end:
        mov esp, ebp
        pop ebp
        ret 32


//------------------------------------------------------------------------------
IoSynchronousFsdRequest:                    // Kind, Device, Buffer, Size, address of Place or 0. Gives the status
    push ebp
    mov ebp, esp
    sub esp, 24
    call :SmallEvent
    lea edx, [ebp-8]                        // status, then the event
    push edx
    sub edx, 16
    push edx
    lea edx, [ebp+8]
    push dword ptr [edx+16]
    push dword ptr [edx+12]
    push dword ptr [edx+8]
    push dword ptr [edx+4]
    push dword ptr [edx]
    call :IoBuildSynchronousFsdRequest
    call :SendRequest
    mov esp, ebp
    pop ebp
    ret 20


//------------------------------------------------------------------------------
SmallEvent:                                 // with the frame of the two functions above
    mov dword ptr [ebp-4], 0
    push 0
    push 0
    lea eax, [ebp-24]
    push eax
    call :KeInitializeEvent
    ret


//------------------------------------------------------------------------------
SendRequest:                                // eax = request or 0, with that frame. Gives the status when it is complete
    test eax, eax
    je :SendRequest.full

    mov edx, eax
    mov ecx, [ebp+12]
    call :IofCallDriver
    cmp eax, $0103
    jne :SendRequest.end

    push 0
    push 0
    push 0
    push 0
    lea eax, [ebp-24]
    push eax
    call :KeWaitForSingleObject
    mov eax, [ebp-8]
    ret

    SendRequest.full:
        mov eax, $c000009a

    SendRequest.end:
        ret


//==============================================================================
// One request after the other, for devices whose driver has StartIo
//==============================================================================

IoStartPacket:                              // Device, Request, address of a key or 0
    push ebx
    push esi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ebx, [esp+16]
    mov esi, [esp+20]
    mov ecx, [esp+24]
    lea eax, [esi+:Irp.Entry]
    lea edx, [ebx+:Dev.Queue]
    test ecx, ecx
    je :IoStartPacket.last

    push dword ptr [ecx]
    push eax
    push edx
    call :KeInsertByKeyDeviceQueue
    jmp :IoStartPacket.queued

    IoStartPacket.last:
        push eax
        push edx
        call :KeInsertDeviceQueue

    IoStartPacket.queued:
        test eax, eax
        jne :IoStartPacket.end

        call :StartRequest

    IoStartPacket.end:
        pop ecx
        call :KfLowerIrql
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
StartRequest:                               // ebx = device, esi = request
    mov [ebx+:Dev.Irp], esi
    push esi
    push ebx
    mov eax, [ebx+:Dev.Driver]
    call dword ptr [eax]
    ret


//------------------------------------------------------------------------------
IoStartNextPacket:                          // Device
    push ebx
    push esi
    mov ebx, [esp+12]
    lea eax, [ebx+:Dev.Queue]
    push eax
    mov dword ptr [ebx+:Dev.Irp], 0
    call :KeRemoveDeviceQueue
    call :StartWaiting
    pop esi
    pop ebx
    ret 4


//------------------------------------------------------------------------------
IoStartNextPacketByKey:                     // Device, Key
    push ebx
    push esi
    mov ebx, [esp+12]
    push dword ptr [esp+16]
    lea eax, [ebx+:Dev.Queue]
    push eax
    mov dword ptr [ebx+:Dev.Irp], 0
    call :KeRemoveByKeyDeviceQueue
    call :StartWaiting
    pop esi
    pop ebx
    ret 8


//------------------------------------------------------------------------------
StartWaiting:                               // eax = entry or 0, ebx = device. Changes esi
    test eax, eax
    je :StartWaiting.end

    lea esi, [eax-:Irp.Entry]
    jmp :StartRequest

    StartWaiting.end:
        ret


//==============================================================================
// Who else may use an open file: $01 $20 read, $02 $04 write, $00010000 delete
//==============================================================================

//------------------------------------------------------------------------------
// Counts, a byte each: all, readers, writers, deleters, and those who share it with each
//------------------------------------------------------------------------------
ShareBits:                                  // ecx = access, edx = share. Gives eax: 1 2 4 access, 8 $10 $20 share
    xor eax, eax
    test ecx, $21
    je :ShareBits.write

    or eax, 1

    ShareBits.write:
        test ecx, $06
        je :ShareBits.delete

        or eax, 2

    ShareBits.delete:
        test ecx, $00010000
        je :ShareBits.share

        or eax, 4

    ShareBits.share:
        and edx, 7
        shl edx, 3
        or eax, edx
        ret


//------------------------------------------------------------------------------
IoCheckShareAccess:                         // Access, Share, File, Counts, 1 to count it. Gives the status
    push ebx
    push esi
    mov ecx, [esp+12]
    mov edx, [esp+16]
    call :ShareBits
    mov ecx, [esp+20]                       // the file object has them, in bits 1 to 6 of byte 2
    mov edx, eax
    shl edx, 1
    mov bl, [ecx+2]
    and bl, $81
    or bl, dl
    mov [ecx+2], bl
    mov esi, [esp+24]
    test eax, 7
    je :IoCheckShareAccess.good

    xor ecx, ecx

    IoCheckShareAccess.next:
        mov bl, [esi]
        bt eax, ecx
        jnc :IoCheckShareAccess.share
        cmp [esi+ecx+4], bl                 // does somebody not share it?
        jb :IoCheckShareAccess.no

    IoCheckShareAccess.share:
        lea edx, [ecx+3]
        bt eax, edx
        jc :IoCheckShareAccess.fits
        cmp byte ptr [esi+ecx+1], 0         // does somebody have it already?
        jne :IoCheckShareAccess.no

    IoCheckShareAccess.fits:
        inc ecx
        cmp ecx, 3
        jne :IoCheckShareAccess.next
        cmp byte ptr [esp+28], 0
        je :IoCheckShareAccess.good

        mov dl, 1
        call :CountShare

    IoCheckShareAccess.good:
        xor eax, eax
        jmp :IoCheckShareAccess.end

    IoCheckShareAccess.no:
        mov eax, $c0000043

    IoCheckShareAccess.end:
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
CountShare:                                 // eax = bits, esi = counts, dl = 1 or -1. Changes ecx
    test eax, 7
    je :CountShare.end

    add [esi], dl
    xor ecx, ecx

    CountShare.next:
        bt eax, ecx
        jnc :CountShare.other

        add [esi+ecx+1], dl

    CountShare.other:
        inc ecx
        cmp ecx, 6
        jne :CountShare.next

    CountShare.end:
        ret


//------------------------------------------------------------------------------
IoSetShareAccess:                           // Access, Share, File, Counts: the first one who opens it
    push esi
    mov ecx, [esp+8]
    mov edx, [esp+12]
    call :ShareBits
    mov ecx, [esp+16]
    lea edx, [eax+eax]
    and byte ptr [ecx+2], $81
    or [ecx+2], dl
    mov esi, [esp+20]
    mov dword ptr [esi], 0
    mov dword ptr [esi+3], 0
    mov dl, 1
    call :CountShare
    pop esi
    ret 16


//------------------------------------------------------------------------------
IoRemoveShareAccess:                        // File, Counts
    push esi
    mov ecx, [esp+8]
    movzx eax, byte ptr [ecx+2]
    shr eax, 1
    and eax, $3f
    mov esi, [esp+12]
    mov dl, $ff
    call :CountShare
    pop esi
    ret 8


//==============================================================================
// Volumes of programs' devices
//==============================================================================

FindDeviceVolume:                           // ecx = device. The zero flag is set if it has a volume: eax. Changes edx
    mov eax, [:K.DeviceVolumes]
    mov edx, :DeviceVolumes

    FindDeviceVolume.next:
        cmp ecx, [eax+:Vol.Device]
        je :FindDeviceVolume.end

        add eax, :Vol.DeviceBytes
        dec edx
        jne :FindDeviceVolume.next

    or edx, 1

    FindDeviceVolume.end:
        ret


//------------------------------------------------------------------------------
DeviceVolume:                               // ecx = device. Gives the status, ecx = its volume. Changes edx
    push ebx
    push esi
    push edi
    sub esp, 36                             // answer, bytes of it
    mov esi, ecx
    call :FindDeviceVolume
    mov ebx, eax
    je :DeviceVolume.good

    mov ebx, [:K.DeviceVolumes]             // one that is free, also of files
    mov edi, $80000000

    DeviceVolume.next:
        cmp dword ptr [ebx+:Vol.Device], 0
        jne :DeviceVolume.other

        mov eax, [:K.Files]

    DeviceVolume.file:
        test eax, eax
        je :DeviceVolume.free
        cmp ebx, [eax+:File.Volume]
        je :DeviceVolume.other

        mov eax, [eax+:File.Next]
        jmp :DeviceVolume.file

    DeviceVolume.other:
        add ebx, :Vol.DeviceBytes
        add edi, $01000000
        cmp edi, :DeviceEnd
        jne :DeviceVolume.next

        mov eax, $c000009a
        jmp :DeviceVolume.end

    DeviceVolume.free:                      // how large is it?
        mov eax, esp
        push 0
        lea ecx, [eax+32]
        push ecx
        push 32
        push eax
        push 0
        push 0
        push esi
        push $00074004
        call :IoSynchronousDeviceIoControlRequest
        test eax, eax
        js :DeviceVolume.end

        mov eax, [esp+8]
        mov ecx, [esp+12]
        shrd eax, ecx, 9
        cmp eax, $01000000
        jbe :DeviceVolume.size

        mov eax, $01000000

    DeviceVolume.size:
        mov [ebx+:Vol.Sectors], eax
        mov [ebx+:Vol.Start], edi
        mov dword ptr [ebx+:Vol.Mounted], 0
        mov dword ptr [ebx+:Vol.Shift], 0
        mov [ebx+:Vol.Device], esi
        mov ecx, edi
        call :ForgetBlocks

    DeviceVolume.good:
        mov ecx, ebx
        xor eax, eax

    DeviceVolume.end:
        add esp, 36
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
ForgetBlocks:                               // ecx = first sector of a device's volume. Its blocks go without being written. Changes eax, ecx, edx
    shr ecx, 24
    xor edx, edx

    ForgetBlocks.next:
        mov eax, [edx*4+:K.BlockTags]
        cmp eax, $ffffffff
        je :ForgetBlocks.other

        shr eax, 24
        cmp eax, ecx
        jne :ForgetBlocks.other

        mov dword ptr [edx*4+:K.BlockTags], $ffffffff
        mov dword ptr [edx*4+:K.BlockChanged], 0

    ForgetBlocks.other:
        inc edx
        cmp edx, :BlockCount
        jne :ForgetBlocks.next

    ret


//------------------------------------------------------------------------------
MoveOnDevice:                               // MoveSectors for a device: al, ecx, edx, Count. Gives the status
    push ebp
    mov ebp, esp
    sub esp, 8                              // place in bytes
    push ebx
    mov ebx, :Major.Read
    cmp al, :Disk.Read
    je :MoveOnDevice.device

    inc ebx

    MoveOnDevice.device:
        lea eax, [ebp-8]
        push eax
        mov eax, [ebp+8]
        shl eax, 9
        push eax
        push edx
        mov eax, ecx
        and ecx, $00ffffff
        mov edx, ecx
        shl ecx, 9
        shr edx, 23
        mov [ebp-8], ecx
        mov [ebp-4], edx
        shr eax, 24
        and eax, $7f
        imul eax, eax, :Vol.DeviceBytes
        add eax, [:K.DeviceVolumes]
        mov ecx, [eax+:Vol.Device]
        mov eax, $c000000e
        test ecx, ecx
        je :MoveOnDevice.gone

        push ecx
        push ebx
        call :IoSynchronousFsdRequest
        jmp :MoveOnDevice.end

    MoveOnDevice.gone:
        add esp, 12

    MoveOnDevice.end:
        pop ebx
        mov esp, ebp
        pop ebp
        ret 4


//==============================================================================
// The kernel's own devices
//==============================================================================

//------------------------------------------------------------------------------
KernelTransfer:                             // Device, Request: whole sectors
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 12                             // ebp-16: buffer, ebp-20: sectors, ebp-24: kind
    mov ebx, [ebp+12]
    mov dword ptr [ebx+:Irp.Information], 0
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov edi, [ebx+:Irp.Place]
    mov eax, [ebx+:Irp.Buffer]
    add eax, [edi+8]
    mov [ebp-16], eax
    mov esi, [ebp+8]
    mov ecx, [edi+:Place.Offset]            // eax = sector in it
    mov eax, [edi+:Place.Offset+4]
    shld eax, ecx, 23
    mov edx, [edi+:Place.Length]
    mov esi, [esi+:Dev.Bytes]
    test esi, esi
    je :KernelTransfer.disc

    or ecx, edx
    test ecx, $01ff
    mov ecx, $c000000d
    jne :KernelTransfer.end

    shr edx, 9
    mov [ebp-20], edx
    add edx, eax
    jc :KernelTransfer.end
    cmp edx, [esi+:Vol.Sectors]
    ja :KernelTransfer.end

    add eax, [esi+:Vol.Start]
    mov dword ptr [ebp-24], :Disk.Read
    cmp byte ptr [edi], :Major.Read
    je :KernelTransfer.next

    xor ecx, ecx
    mov [esi+:Vol.Mounted], ecx
    mov dword ptr [ebp-24], :Disk.Write

    KernelTransfer.next:
        mov esi, eax                        // esi = sector on the disk
        xor ecx, ecx
        mov eax, [ebp-20]
        test eax, eax
        je :KernelTransfer.end
        cmp eax, :Disk.MostSectors
        jbe :KernelTransfer.part

        mov eax, :Disk.MostSectors

    KernelTransfer.part:
        mov edx, eax
        push eax
        push eax
        mov ecx, esi
        call :DropBlocks
        test eax, eax
        jne :KernelTransfer.bad

        mov eax, [ebp-24]
        mov ecx, esi
        mov edx, [ebp-16]
        call :MoveSectors
        pop edx
        mov ecx, eax
        test eax, eax
        jne :KernelTransfer.end

        sub [ebp-20], edx
        lea eax, [esi+edx]
        shl edx, 9
        add [ebp-16], edx
        add [ebx+:Irp.Information], edx
        jmp :KernelTransfer.next

    KernelTransfer.bad:
        pop ecx
        pop ecx
        mov ecx, eax
        jmp :KernelTransfer.end

    KernelTransfer.disc:
        test ecx, $07ff
        mov ecx, $c000000d
        jne :KernelTransfer.end
        test edx, $07ff
        jne :KernelTransfer.end

        mov ecx, $c00000a2
        cmp byte ptr [edi], :Major.Read
        jne :KernelTransfer.end

        push edx
        push edx
        push dword ptr [ebp-16]
        mov ecx, eax
        shr ecx, 2
        xor edx, edx
        call :ReadDisc
        pop edx
        mov ecx, eax
        test eax, eax
        js :KernelTransfer.end

        mov [ebx+:Irp.Information], edx

    KernelTransfer.end:
        mov [ebx+:Irp.Status], ecx
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion

    KernelTransfer.done:
        mov esi, [ebx+:Irp.Status]
        mov ecx, ebx
        xor edx, edx
        call :IofCompleteRequest
        mov eax, esi
        lea esp, [ebp-12]
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 8


//------------------------------------------------------------------------------
KernelControl:                              // Device, Request
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ebx, [ebp+12]
    mov ecx, [ebx+:Irp.Place]
    mov eax, [ecx+:Place.Code]
    mov ecx, [ecx+:Place.Length]
    mov edi, [ebx+:Irp.Buffer]
    mov edx, [ebp+8]
    mov edx, [edx+:Dev.Bytes]
    call :VolumeControl
    mov [ebx+:Irp.Status], eax
    mov [ebx+:Irp.Information], ecx
    jmp :KernelTransfer.done


//------------------------------------------------------------------------------
VolumeControl:                              // eax = code, edx = volume or 0, edi = address, ecx = its room. Gives the status, ecx = bytes. Changes edx, edi
    test edx, edx
    je :VolumeControl.disc
    cmp eax, $00070000
    je :VolumeControl.shape
    cmp eax, $00074004
    jne :VolumeControl.unknown

    cmp ecx, 32                             // place (8), size (8), hidden sectors, number, 4 bytes
    jb :VolumeControl.small

    mov eax, [edx+:Vol.Start]
    call :PutBytes
    mov eax, [edx+:Vol.Sectors]
    call :PutBytes
    xor eax, eax
    stosd
    mov eax, edx
    sub eax, :K.Volumes
    xor edx, edx
    mov ecx, :Vol.Size
    div ecx
    stosd
    mov eax, $00010000
    stosd
    xor eax, eax
    stosd
    mov ecx, 32
    ret

    VolumeControl.shape:                    // cylinders (8), 12: a hard disk, tracks, sectors, bytes
        cmp ecx, 24
        jb :VolumeControl.small

        mov eax, [edx+:Vol.Sectors]
        mov edx, 12
        mov ecx, $0200

    VolumeControl.put:
        stosd
        xor eax, eax
        stosd
        mov eax, edx
        stosd
        mov eax, 1
        stosd
        stosd
        mov eax, ecx
        stosd
        mov ecx, 24
        xor eax, eax
        ret

    VolumeControl.disc:                     // 11: discs can be changed
        cmp eax, $00024000
        jne :VolumeControl.unknown
        cmp ecx, 24
        jb :VolumeControl.small

        mov eax, [:K.DiscSectors]
        mov edx, 11
        mov ecx, $0800
        jmp :VolumeControl.put

    VolumeControl.small:
        mov eax, $c0000023
        xor ecx, ecx
        ret

    VolumeControl.unknown:
        mov eax, $c0000010
        xor ecx, ecx
        ret


//------------------------------------------------------------------------------
IoDismountVolume:                           // Device
    push ebx
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [esp+8]
    mov ebx, [ecx+:Dev.Bytes]
    cmp dword ptr [ecx+:Dev.Driver], :KernelDriver
    je :IoDismountVolume.volume

    xor ebx, ebx
    call :FindDeviceVolume
    jne :IoDismountVolume.volume

    mov ebx, eax

    IoDismountVolume.volume:
        call :Dismount
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        pop ebx
        ret 4


//==============================================================================
// Questions about an open file, by its object
//==============================================================================

IoQueryFileInformation:                     // File, Class, Size, address, address for the bytes. Gives the status
    mov eax, :NtQueryInformationFile
    jmp :AskFile


//------------------------------------------------------------------------------
IoQueryVolumeInformation:                   // File, Class, Size, address, address for the bytes. Gives the status
    mov eax, :NtQueryVolumeInformationFile


//------------------------------------------------------------------------------
AskFile:                                    // eax = function that wants a handle
    push ebp
    mov ebp, esp
    push ebx
    sub esp, 12                             // status and bytes, handle
    mov ebx, eax
    lea eax, [ebp-8]
    push eax
    push :IoFileObjectType
    push dword ptr [ebp+8]
    call :ObOpenObjectByPointer
    test eax, eax
    js :AskFile.end

    push dword ptr [ebp+12]
    push dword ptr [ebp+16]
    push dword ptr [ebp+20]
    lea eax, [ebp-16]
    push eax
    push dword ptr [ebp-8]
    call ebx
    mov ebx, eax
    push dword ptr [ebp-8]
    call :NtClose
    mov ecx, [ebp+24]
    mov eax, [ebp-12]
    mov [ecx], eax
    mov eax, ebx

    AskFile.end:
        add esp, 12
        pop ebx
        pop ebp
        ret 20
