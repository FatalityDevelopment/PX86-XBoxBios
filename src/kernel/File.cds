/*******************************************************************************
 Kernel - files, as programs use them. Those of the disc cannot be changed.
 ******************************************************************************/

processor x86

define File.Event           $00             // file object: set after each transfer
define File.Sector          $10             // the first one; on the hard disk the first cluster
define File.Size            $14
define File.Attributes      $18
define File.Position        $1c
define File.Scan            $20             // place in a folder for the next entry
define File.Mask            $24             // names that are wanted: length and text, or 0
define File.Volume          $28             // of the hard disk, or 0
define File.EntrySector     $2c             // where its entry is, as K.FoundSector and .FoundPlace
define File.EntryPlace      $30
define File.Parent          $34             // first cluster of its folder
define File.LastIndex       $38             // cluster of the last transfer: number in the file,
define File.LastCluster     $3c             //   and on the disk, or 0
define File.Next            $40             // in K.Files
define File.Deleted         $44             // 1: goes when the last handle is closed
define File.Port            $48             // completion port that hears of transfers, or 0
define File.PortKey         $4c
define File.ObjectSize      $50

define FilesHead            $800409ec       // K.Files, as if it were in an object

define Way.Replace          0               // of opening
define Way.Open             1
define Way.Create           2
define Way.OpenOrCreate     3
define Way.Overwrite        4
define Way.OverwriteOrCreate 5


//==============================================================================
// Types
//==============================================================================

memalign quad

IoFileObjectType:                           // as in Object.cds
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, :DeleteFile, 0, 0, $656c6946

ObSymbolicLinkObjectType:
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $626d7953


//------------------------------------------------------------------------------
DeleteFile:                                 // Object
    push ebx
    push esi
    push edi
    mov esi, [esp+16]
    mov ecx, [esi+:File.Port]
    test ecx, ecx
    je :DeleteFile.mask

    call :ObfDereferenceObject

    DeleteFile.mask:
        mov eax, [esi+:File.Mask]
        test eax, eax
        je :DeleteFile.disk

    push eax
    call :ExFreePool

    DeleteFile.disk:
        mov ebx, [esi+:File.Volume]
        test ebx, ebx
        je :DeleteFile.end

    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, :FilesHead

    DeleteFile.look:                        // out of the list
        mov eax, [ecx+:File.Next]
        cmp eax, esi
        je :DeleteFile.found

        mov ecx, eax
        test ecx, ecx
        jne :DeleteFile.look

        jmp :DeleteFile.leave

    DeleteFile.found:
        mov eax, [esi+:File.Next]
        mov [ecx+:File.Next], eax
        cmp dword ptr [esi+:File.Deleted], 0
        je :DeleteFile.leave

        mov eax, [esi+:File.EntrySector]
        mov [:K.FoundSector], eax
        mov eax, [esi+:File.EntryPlace]
        mov [:K.FoundPlace], eax
        call :FindOpen
        test eax, eax
        jne :DeleteFile.leave               // later, by another one

        call :DeleteEntry
        call :SaveBlocks

    DeleteFile.leave:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion

    DeleteFile.end:
        pop edi
        pop esi
        pop ebx
        ret 4


//==============================================================================
// Opening
//==============================================================================

NtOpenFile:                                 // address for the handle, Access, Attributes, IoStatus, Share, Options
    push dword ptr [esp+24]
    push 1
    push dword ptr [esp+28]
    push 0
    push 0
    push dword ptr [esp+36]
    push dword ptr [esp+36]
    push dword ptr [esp+36]
    push dword ptr [esp+36]
    call :NtCreateFile
    ret 24


//------------------------------------------------------------------------------
IoCreateFile:                               // as NtCreateFile, then options for the kernel: nothing here needs them
    push 9
    pop ecx

    IoCreateFile.next:
        push dword ptr [esp+36]
        dec ecx
        jne :IoCreateFile.next

    call :NtCreateFile
    ret 40


//------------------------------------------------------------------------------
// address for the handle, Access, Attributes, IoStatus, Size, FileAttributes, Share,
// Way, Options: 1 a folder, $40 a file, $1000 delete it when it is closed
//------------------------------------------------------------------------------
NtCreateFile:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    push 0                                  // ebp-16: what was done
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [ebp+16]
    call :FindObject
    mov ebx, [:K.FoundVolume]
    mov edx, [ebp+36]
    mov esi, eax
    cmp esi, $c0000034                      // it would have to be created
    jne :NtCreateFile.exists
    cmp edx, :Way.Open
    je :NtCreateFile.end
    cmp edx, :Way.Overwrite
    je :NtCreateFile.end

    mov esi, $c00000a2
    test ebx, ebx
    je :NtCreateFile.end

    mov ecx, [ebp+28]
    and ecx, $27
    test dword ptr [ebp+40], 1
    je :NtCreateFile.create

    or ecx, :Attribute.Folder

    NtCreateFile.create:
        call :MakeEntry
        mov esi, eax
        test esi, esi
        jne :NtCreateFile.save

        mov dword ptr [ebp-16], 2
        jmp :NtCreateFile.object

    NtCreateFile.exists:
        test esi, esi
        js :NtCreateFile.end

        mov esi, $c0000035
        cmp edx, :Way.Create
        je :NtCreateFile.end

        mov esi, $c000000d
        cmp edx, :Way.OverwriteOrCreate
        ja :NtCreateFile.end

        mov dword ptr [ebp-16], 1
        mov eax, [:K.Found+8]               // folder or file, as it is wanted?
        mov ecx, [ebp+40]
        test eax, :Attribute.Folder
        jne :NtCreateFile.folder

        mov esi, $c0000103
        test ecx, 1
        jne :NtCreateFile.end

        jmp :NtCreateFile.kind

    NtCreateFile.folder:
        mov esi, $c00000ba
        test ecx, $40
        jne :NtCreateFile.end

    NtCreateFile.kind:
        test dl, 1                          // only 1 and 3 leave it as it is
        je :NtCreateFile.change
        cmp edx, :Way.OpenOrCreate
        ja :NtCreateFile.change

        test ebx, ebx
        je :NtCreateFile.object

        jmp :NtCreateFile.access

    NtCreateFile.change:
        mov esi, $c00000a2
        test ebx, ebx
        je :NtCreateFile.end

        mov esi, $c0000022
        test eax, :Attribute.Folder+1
        jne :NtCreateFile.end
        cmp dword ptr [:K.FoundSector], 0   // a volume itself
        je :NtCreateFile.end

        mov dword ptr [ebp-16], 3
        cmp edx, :Way.Replace
        jne :NtCreateFile.access

        mov dword ptr [ebp-16], 0

    NtCreateFile.access:
        test eax, :Attribute.Folder
        jne :NtCreateFile.pending
        test eax, 1
        je :NtCreateFile.pending

        mov esi, $c0000022                  // it cannot be written
        test dword ptr [ebp+12], $50000006
        jne :NtCreateFile.end

    NtCreateFile.pending:
        cmp dword ptr [:K.FoundSector], 0
        je :NtCreateFile.object

        call :FindOpen
        test eax, eax
        je :NtCreateFile.object

        mov esi, $c0000056                  // it is about to go
        cmp dword ptr [eax+:File.Deleted], 0
        jne :NtCreateFile.end

    NtCreateFile.object:
        push :File.ObjectSize
        push 0
        push :IoFileObjectType
        call :CreateObject
        mov esi, $c0000017
        test eax, eax
        je :NtCreateFile.save

    mov esi, eax
    mov eax, [:K.Found]
    mov [esi+:File.Sector], eax
    mov eax, [:K.Found+4]
    mov [esi+:File.Size], eax
    mov eax, [:K.Found+8]
    mov [esi+:File.Attributes], eax
    mov [esi+:File.Volume], ebx
    push 0
    push 0
    push esi
    call :KeInitializeEvent
    test ebx, ebx
    je :NtCreateFile.handle

    mov eax, [:K.FoundSector]
    mov [esi+:File.EntrySector], eax
    mov eax, [:K.FoundPlace]
    mov [esi+:File.EntryPlace], eax
    mov eax, [:K.FoundParent]
    mov [esi+:File.Parent], eax
    mov eax, [:K.Files]
    mov [esi+:File.Next], eax
    mov [:K.Files], esi
    cmp dword ptr [ebp+36], :Way.Replace
    je :NtCreateFile.empty
    cmp dword ptr [ebp+36], :Way.Overwrite
    jb :NtCreateFile.close

    NtCreateFile.empty:
        xor ecx, ecx
        call :ResizeFile
        test eax, eax
        jne :NtCreateFile.failed

    NtCreateFile.close:
        test dword ptr [ebp+40], $1000
        je :NtCreateFile.handle

        call :MayDelete
        test eax, eax
        jne :NtCreateFile.failed

        mov ecx, :SetDeleted
        call :EachHandle

    NtCreateFile.handle:
        push dword ptr [ebp+8]
        push 0
        push 0
        push esi
        call :ObInsertObject
        mov esi, eax
        jmp :NtCreateFile.save

    NtCreateFile.failed:
        mov ecx, esi
        mov esi, eax
        call :ObfDereferenceObject

    NtCreateFile.save:
        test ebx, ebx
        je :NtCreateFile.end

        call :SaveBlocks
        test esi, esi
        jne :NtCreateFile.end

        mov esi, eax

    NtCreateFile.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov ecx, [ebp+20]
        mov [ecx], esi
        pop edx
        test esi, esi
        je :NtCreateFile.information

        xor edx, edx

    NtCreateFile.information:
        mov [ecx+4], edx
        mov eax, esi
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 36


//==============================================================================
// Reading and writing
//==============================================================================

NtWriteFile:                                // Handle, Event, Apc, Context, IoStatus, Buffer, Size, address of Place
    mov eax, 1
    jmp :NtReadFile.start


//------------------------------------------------------------------------------
NtReadFile:                                 // Handle, Event, Apc, Context, IoStatus, Buffer, Size, address of Place
    xor eax, eax

    NtReadFile.start:
        push ebp
        mov ebp, esp
        push ebx
        push esi
        push edi
        push 0                              // ebp-16: event of the caller
        push eax                            // ebp-20: 1: write
    mov ecx, [ebp+8]
    mov edx, :IoFileObjectType
    call :Reference
    test eax, eax
    js :NtReadFile.end

    mov ebx, ecx
    mov ecx, [ebp+12]
    test ecx, ecx
    je :NtReadFile.place

    mov edx, :ExEventObjectType
    call :Reference
    mov [ebp-16], ecx
    test eax, eax
    js :NtReadFile.release

    push ecx
    call :KeResetEvent

    NtReadFile.place:
        push :K.DriveLock
        call :RtlEnterCriticalSectionAndRegion
        mov esi, ebx
        call :RefreshFile
        xor edi, edi                        // edi = bytes
        test eax, eax
        jne :NtReadFile.failed

        mov eax, $c0000010
        test dword ptr [ebx+:File.Attributes], :Attribute.Folder
        jne :NtReadFile.failed

        mov esi, [ebx+:File.Position]
        mov ecx, [ebp+36]
        test ecx, ecx
        je :NtReadFile.size

        mov eax, [ecx]
        mov ecx, [ecx+4]
        test ecx, ecx
        je :NtReadFile.given
        jns :NtReadFile.behind
        cmp ecx, $ffffffff                  // -2: where the last one ended
        jne :NtReadFile.wrong
        cmp eax, $fffffffe
        je :NtReadFile.size
        cmp eax, $ffffffff                  // -1: write at the end
        jne :NtReadFile.wrong
        cmp dword ptr [ebp-20], 0
        je :NtReadFile.wrong

        mov esi, [ebx+:File.Size]
        jmp :NtReadFile.size

    NtReadFile.wrong:
        mov eax, $c000000d
        jmp :NtReadFile.failed

    NtReadFile.given:
        mov esi, eax

    NtReadFile.size:
        cmp dword ptr [ebp-20], 0
        jne :NtReadFile.write

        mov eax, [ebp+32]
        test eax, eax
        je :NtReadFile.done

        mov ecx, [ebx+:File.Size]
        sub ecx, esi
        jbe :NtReadFile.behind

        mov edi, eax
        cmp edi, ecx
        jbe :NtReadFile.read

        mov edi, ecx

    NtReadFile.read:
        push edi
        push dword ptr [ebp+28]
        cmp dword ptr [ebx+:File.Volume], 0
        jne :NtReadFile.disk

        mov ecx, [ebx+:File.Sector]
        mov edx, esi
        call :ReadDisc
        jmp :NtReadFile.moved

    NtReadFile.disk:
        push esi
        push ebx
        call :ReadData

    NtReadFile.moved:
        test eax, eax
        js :NtReadFile.none

        add esi, edi
        mov [ebx+:File.Position], esi

    NtReadFile.done:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov ecx, [ebp+24]
        mov dword ptr [ecx], 0
        mov [ecx+4], edi
        mov ecx, [ebp+20]
        mov edx, edi
        call :TellPort
        push 0
        push 1
        push ebx
        call :KeSetEvent
        cmp dword ptr [ebp-16], 0
        je :NtReadFile.apc

    push 0
    push 1
    push dword ptr [ebp-16]
    call :KeSetEvent

    NtReadFile.apc:
        xor eax, eax
        cmp [ebp+16], eax
        je :NtReadFile.release

    mov ecx, [ebp+24]
    mov edx, [ebp+20]
    push eax
    push ecx
    push edx
    push dword ptr [ebp+16]
    push $fffffffe
    call :NtQueueApcThread
    xor eax, eax
    jmp :NtReadFile.release

    NtReadFile.write:
        mov eax, $c00000a2
        cmp dword ptr [ebx+:File.Volume], 0
        je :NtReadFile.failed

        mov edi, [ebp+32]
        test edi, edi
        je :NtReadFile.done

        push edi
        push dword ptr [ebp+28]
        push esi
        push ebx
        call :WriteData
        test eax, eax
        js :NtReadFile.none

        add esi, edi
        mov [ebx+:File.Position], esi
        jmp :NtReadFile.done

    NtReadFile.behind:
        mov eax, $c0000011

    NtReadFile.none:
        xor edi, edi

    NtReadFile.failed:
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        mov ecx, [ebp+24]
        mov [ecx], eax
        mov [ecx+4], edi

    NtReadFile.release:
        mov esi, eax
        mov ecx, ebx
        call :ObfDereferenceObject
        mov eax, esi
        mov ecx, [ebp-16]
        test ecx, ecx
        je :NtReadFile.end

    call :ObfDereferenceObject
    mov eax, esi

    NtReadFile.end:
        pop ecx
        pop ecx
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 32


//------------------------------------------------------------------------------
TellPort:                                   // ebx = file object, ecx = context or 0, edx = bytes. Changes eax, ecx, edx
    cmp dword ptr [ebx+:File.Port], 0
    je :TellPort.end
    test ecx, ecx
    je :TellPort.end

    push edx
    push 0
    push ecx
    push dword ptr [ebx+:File.PortKey]
    push dword ptr [ebx+:File.Port]
    call :IoSetIoCompletion

    TellPort.end:
        ret


//------------------------------------------------------------------------------
NtWriteFileGather:                          // Handle, Event, Apc, Context, IoStatus, address of the pages' addresses, Size, address of Place
    mov eax, :NtWriteFile
    jmp :MovePages


//------------------------------------------------------------------------------
NtReadFileScatter:                          // Handle, Event, Apc, Context, IoStatus, address of the pages' addresses, Size, address of Place
    mov eax, :NtReadFile


//------------------------------------------------------------------------------
// An address has 4 bytes here, or 8 with a word of 0 behind it
//------------------------------------------------------------------------------
MovePages:                                  // eax = function for each page
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    push eax                                // ebp-16
    push 4                                  // ebp-20: bytes of an address
    sub esp, 8                              // ebp-28: place
    mov esi, [ebp+28]
    mov ebx, [ebp+32]
    xor edi, edi                            // edi = bytes that moved
    cmp dword ptr [ebp+12], 0
    je :MovePages.kind

    push dword ptr [ebp+12]
    call :NtClearEvent

    MovePages.kind:
        cmp ebx, $1000
        jbe :MovePages.place
        cmp dword ptr [esi+4], 0
        jne :MovePages.place

        mov dword ptr [ebp-20], 8

    MovePages.place:
        mov ecx, [ebp+36]
        test ecx, ecx
        je :MovePages.next

        mov eax, [ecx]
        mov [ebp-28], eax
        mov eax, [ecx+4]
        mov [ebp-24], eax

    MovePages.next:
        xor eax, eax
        test ebx, ebx
        je :MovePages.done

        mov ecx, [ebp+36]
        test ecx, ecx
        je :MovePages.part

        lea ecx, [ebp-28]

    MovePages.part:
        mov eax, ebx
        cmp eax, $1000
        jbe :MovePages.size

        mov eax, $1000

    MovePages.size:
        push ecx
        push eax
        push dword ptr [esi]
        push dword ptr [ebp+24]
        push 0
        push 0
        push 0
        push dword ptr [ebp+8]
        call dword ptr [ebp-16]
        test eax, eax
        js :MovePages.failed

        mov ecx, [ebp+24]
        mov ecx, [ecx+4]
        add edi, ecx
        cmp dword ptr [ebp-24], 0           // -1 and -2 there stay as they are
        jl :MovePages.moved

        add [ebp-28], ecx
        adc dword ptr [ebp-24], 0

    MovePages.moved:
        add esi, [ebp-20]
        cmp ecx, $1000
        jne :MovePages.short

        sub ebx, ecx
        jmp :MovePages.next

    MovePages.short:
        xor eax, eax
        jmp :MovePages.done

    MovePages.failed:
        test edi, edi                       // the end of the file, after some of it
        je :MovePages.status
        cmp eax, $c0000011
        jne :MovePages.status

        xor eax, eax

    MovePages.done:
        mov ecx, [ebp+24]
        mov [ecx], eax
        mov [ecx+4], edi
        mov ecx, [ebp+8]
        mov edx, :IoFileObjectType
        call :Reference
        test eax, eax
        js :MovePages.status

        mov ebx, ecx
        mov ecx, [ebp+20]
        mov edx, edi
        call :TellPort
        mov ecx, ebx
        call :ObfDereferenceObject
        cmp dword ptr [ebp+12], 0
        je :MovePages.apc

        push 0
        push dword ptr [ebp+12]
        call :NtSetEvent

    MovePages.apc:
        xor eax, eax
        cmp [ebp+16], eax
        je :MovePages.status

        mov ecx, [ebp+24]
        mov edx, [ebp+20]
        push eax
        push ecx
        push edx
        push dword ptr [ebp+16]
        push $fffffffe
        call :NtQueueApcThread
        xor eax, eax

    MovePages.status:
        lea esp, [ebp-12]
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 32


//------------------------------------------------------------------------------
ReadData:                                   // File object, Place, Buffer, Size, all of it in the file. Gives the status
    push ebx
    push esi
    mov esi, [esp+12]
    mov ebx, [esi+:File.Volume]
    push 0
    push dword ptr [esp+28]
    push dword ptr [esp+28]
    push dword ptr [esp+28]
    call :MoveData
    pop esi
    pop ebx
    ret 16


//------------------------------------------------------------------------------
WriteData:                                  // File object, Place, Buffer, Size. Gives the status
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov esi, [ebp+8]
    mov ebx, [esi+:File.Volume]
    mov edi, [ebp+12]                       // edi = end
    add edi, [ebp+20]
    mov eax, $c000007f                      // no file is that large
    jc :WriteData.end
    cmp dword ptr [esi+:File.EntryPlace], $ffffffff
    jne :WriteData.file
    cmp edi, [esi+:File.Size]
    ja :WriteData.end

    mov dword ptr [ebx+:Vol.Mounted], 0     // it may be another file system now
    jmp :WriteData.move

    WriteData.file:
        cmp edi, [esi+:File.Size]
        jbe :WriteData.move

        push dword ptr [esi+:File.Size]
        mov ecx, edi
        call :ResizeFile
        pop ecx
        test eax, eax
        jne :WriteData.save

    WriteData.move:
        push 1
        push dword ptr [ebp+20]
        push dword ptr [ebp+16]
        push dword ptr [ebp+12]
        call :MoveData
        test eax, eax
        jne :WriteData.save
        cmp dword ptr [esi+:File.EntrySector], 0
        je :WriteData.save

        call :StoreFile

    WriteData.save:
        mov edi, eax
        call :SaveBlocks
        test edi, edi
        je :WriteData.end

        mov eax, edi

    WriteData.end:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 16


//==============================================================================
// Changing
//==============================================================================

NtDeleteFile:                               // Attributes
    push ebp
    mov ebp, esp
    sub esp, 12                             // status and information, handle
    push $4000
    push :Way.Open
    push 7
    push 0
    push 0
    lea eax, [ebp-8]
    push eax
    push dword ptr [ebp+8]
    push $00010000
    lea eax, [ebp-12]
    push eax
    call :NtCreateFile
    test eax, eax
    js :NtDeleteFile.end

    push 1
    mov eax, esp
    push 13
    push 1
    push eax
    lea eax, [ebp-8]
    push eax
    push dword ptr [ebp-12]
    call :NtSetInformationFile
    pop ecx
    push eax
    push dword ptr [ebp-12]
    call :NtClose
    pop eax

    NtDeleteFile.end:
        mov esp, ebp
        pop ebp
        ret 4


//------------------------------------------------------------------------------
NtFlushBuffersFile:                         // Handle, IoStatus
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    xor eax, eax
    cmp [:K.DiskSectors], eax
    je :NtFlushBuffersFile.end

    call :FlushDisk

    NtFlushBuffersFile.end:
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        mov ecx, [esp+8]
        mov [ecx], eax
        mov dword ptr [ecx+4], 0
        ret 8


//------------------------------------------------------------------------------
IoDismountVolumeByName:                     // Name
    push ebx
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov eax, [esp+8]
    movzx edx, word ptr [eax]
    mov ecx, [eax+4]
    call :FindDevice
    test eax, eax
    js :IoDismountVolumeByName.end

    mov ebx, [:K.FoundVolume]
    call :Dismount

    IoDismountVolumeByName.end:
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        pop ebx
        ret 4


//------------------------------------------------------------------------------
Dismount:                                   // ebx = volume or 0. It is read anew when it is used next. Gives the status
    xor eax, eax
    test ebx, ebx
    je :Dismount.end

    mov ecx, [ebx+:Vol.Start]
    mov edx, [ebx+:Vol.Sectors]
    call :DropBlocks
    mov dword ptr [ebx+:Vol.Mounted], 0

    Dismount.end:
        ret


//------------------------------------------------------------------------------
NtFsControlFile:                            // Handle, Event, Apc, Context, IoStatus, Code, In, Size, Out, Size
    push ebx
    push esi
    mov ecx, [esp+12]
    mov edx, :IoFileObjectType
    call :Reference
    mov esi, eax
    test eax, eax
    js :NtFsControlFile.end

    mov ebx, [ecx+:File.Volume]
    call :ObfDereferenceObject
    mov esi, $c0000010
    cmp dword ptr [esp+32], $00090020       // dismount the volume
    jne :NtFsControlFile.end

    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    call :Dismount
    mov esi, eax
    push :K.DriveLock
    call :RtlLeaveCriticalSectionAndRegion

    NtFsControlFile.end:
        mov ecx, [esp+28]
        mov [ecx], esi
        mov dword ptr [ecx+4], 0
        mov eax, esi
        pop esi
        pop ebx
        ret 40


//------------------------------------------------------------------------------
NtDeviceIoControlFile:                      // Handle, Event, Apc, Context, IoStatus, Code, In, Size, Out, Size
    push ebx
    push esi
    push edi
    mov ecx, [esp+16]
    mov edx, :IoFileObjectType
    call :Reference
    mov esi, eax
    mov ebx, 0                              // ebx = bytes
    test eax, eax
    js :NtDeviceIoControlFile.end

    mov edx, [ecx+:File.Volume]
    push edx
    call :ObfDereferenceObject
    pop edx
    mov eax, [esp+36]
    mov edi, [esp+48]
    mov ecx, [esp+52]
    test edx, edx
    je :NtDeviceIoControlFile.own
    cmp dword ptr [edx+:Vol.Start], 0
    jl :NtDeviceIoControlFile.device

    NtDeviceIoControlFile.own:
        cmp eax, $0004d014
        je :NtDeviceIoControlFile.packet

        call :VolumeControl
        mov esi, eax
        mov ebx, ecx
        jmp :NtDeviceIoControlFile.end

    NtDeviceIoControlFile.packet:           // a command for the DVD drive
        mov esi, $c0000010
        test edx, edx
        jne :NtDeviceIoControlFile.end

        mov esi, $c000000d
        cmp dword ptr [esp+44], $2c
        jb :NtDeviceIoControlFile.end

        mov ecx, [esp+40]
        call :PassPacket
        mov esi, eax
        mov ebx, ecx
        jmp :NtDeviceIoControlFile.end

    NtDeviceIoControlFile.device:           // of a program
        mov esi, $c000000e
        mov edx, [edx+:Vol.Device]
        test edx, edx
        je :NtDeviceIoControlFile.end

        push 0
        mov ebx, esp
        push 0
        push ebx
        push ecx
        push edi
        push dword ptr [esp+64]
        push dword ptr [esp+64]
        push edx
        push eax
        call :IoSynchronousDeviceIoControlRequest
        pop ebx
        mov esi, eax

    NtDeviceIoControlFile.end:
        mov ecx, [esp+32]
        mov [ecx], esi
        mov [ecx+4], ebx
        mov eax, esi
        pop edi
        pop esi
        pop ebx
        ret 40


//------------------------------------------------------------------------------
PutBytes:                                   // edi = address, eax = sectors. Writes their bytes, 8 bytes. Changes eax, ecx
    mov ecx, eax
    shl eax, 9
    stosd
    mov eax, ecx
    shr eax, 23
    stosd
    ret


//------------------------------------------------------------------------------
// Classes: 4 times and attributes, 10 name, 13 delete, 14 place for the next transfer,
// 19 room on the disk, 20 size, 30 completion port and a number for it
//------------------------------------------------------------------------------
NtSetInformationFile:                       // Handle, IoStatus, Information, Size, Class
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ecx, [ebp+8]
    mov edx, :IoFileObjectType
    call :Reference
    mov edi, eax
    test eax, eax
    js :NtSetInformationFile.status

    mov esi, ecx
    mov ebx, [esi+:File.Volume]
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [ebp+16]
    mov eax, [ebp+24]
    cmp eax, 14
    je :NtSetInformationFile.position
    cmp eax, 30
    je :NtSetInformationFile.port

    mov edi, $c00000a2                      // the others change the file
    test ebx, ebx
    je :NtSetInformationFile.done

    mov edi, $c0000022
    cmp dword ptr [esi+:File.EntrySector], 0
    je :NtSetInformationFile.done

    call :RefreshFile
    mov edi, eax
    test eax, eax
    jne :NtSetInformationFile.done

    mov ecx, [ebp+16]
    mov eax, [ebp+24]
    cmp eax, 4
    je :NtSetInformationFile.basic
    cmp eax, 10
    je :NtSetInformationFile.name
    cmp eax, 13
    je :NtSetInformationFile.delete

    mov edi, $c0000003
    cmp eax, 20
    je :NtSetInformationFile.size
    cmp eax, 19
    jne :NtSetInformationFile.done

    NtSetInformationFile.size:
        mov edi, $c000000d
        test dword ptr [esi+:File.Attributes], :Attribute.Folder
        jne :NtSetInformationFile.done

        mov edi, $c000007f
        cmp dword ptr [ecx+4], 0
        jne :NtSetInformationFile.done

        mov ecx, [ecx]
        cmp eax, 20
        je :NtSetInformationFile.resize
        cmp ecx, [esi+:File.Size]
        jbe :NtSetInformationFile.resize

        push ecx                            // more room, but the same size
        mov eax, ecx
        call :ClustersOf
        call :GrowFile
        pop ecx
        jmp :NtSetInformationFile.save

    NtSetInformationFile.resize:
        call :ResizeFile
        jmp :NtSetInformationFile.save

    NtSetInformationFile.basic:
        call :SetBasic
        jmp :NtSetInformationFile.save

    NtSetInformationFile.name:
        call :RenameFile
        jmp :NtSetInformationFile.save

    NtSetInformationFile.delete:
        cmp byte ptr [ecx], 0
        mov ecx, :ClearDeleted
        je :NtSetInformationFile.mark

        call :MayDelete
        test eax, eax
        jne :NtSetInformationFile.save

        mov ecx, :SetDeleted

    NtSetInformationFile.mark:
        call :EachHandle
        xor eax, eax

    NtSetInformationFile.save:
        mov edi, eax
        call :SaveBlocks
        test edi, edi
        jne :NtSetInformationFile.done

        mov edi, eax
        jmp :NtSetInformationFile.done

    NtSetInformationFile.port:
        mov edi, $c000000d
        cmp dword ptr [esi+:File.Port], 0   // only once
        jne :NtSetInformationFile.done

        mov ecx, [ecx]
        mov edx, :IoCompletionObjectType
        call :Reference
        mov edi, eax
        test eax, eax
        js :NtSetInformationFile.done

        mov [esi+:File.Port], ecx
        mov ecx, [ebp+16]
        mov ecx, [ecx+4]
        mov [esi+:File.PortKey], ecx
        jmp :NtSetInformationFile.done

    NtSetInformationFile.position:
        mov edi, $c000000d
        cmp dword ptr [ecx+4], 0
        jne :NtSetInformationFile.done

        mov eax, [ecx]
        mov [esi+:File.Position], eax
        xor edi, edi

    NtSetInformationFile.done:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov ecx, esi
        call :ObfDereferenceObject

    NtSetInformationFile.status:
        mov ecx, [ebp+12]
        mov [ecx], edi
        mov dword ptr [ecx+4], 0
        mov eax, edi
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 20


//------------------------------------------------------------------------------
MayDelete:                                  // esi = file object, ebx = volume. Gives the status. Changes ecx, edx
    mov eax, $c0000121
    cmp dword ptr [esi+:File.EntrySector], 0
    je :MayDelete.end
    test dword ptr [esi+:File.Attributes], 1
    jne :MayDelete.end

    xor eax, eax
    test dword ptr [esi+:File.Attributes], :Attribute.Folder
    je :MayDelete.end

    mov ecx, [esi+:File.Sector]
    jmp :IsEmpty

    MayDelete.end:
        ret


//------------------------------------------------------------------------------
// Four times: made, used, written, changed; then attributes. What is 0 stays as it was.
//------------------------------------------------------------------------------
SetBasic:                                   // ecx = address, esi = file object. Gives the status. Changes edx
    push edi
    push ebp
    mov ebp, ecx
    call :FileEntry
    jne :SetBasic.end

    mov edi, edx
    lea ecx, [ebp]
    lea edx, [edi+:Fat.Made]
    call :SetTime
    lea ecx, [ebp+8]
    lea edx, [edi+:Fat.Used]
    call :SetTime
    lea ecx, [ebp+16]
    lea edx, [edi+:Fat.Written]
    call :SetTime
    mov eax, [ebp+32]
    test eax, eax
    je :SetBasic.done

    and eax, $27
    mov cl, [edi+:Fat.Attributes]
    and cl, :Attribute.Folder
    or al, cl
    mov [edi+:Fat.Attributes], al

    SetBasic.done:
        mov edx, edi
        call :MarkBlock
        xor eax, eax

    SetBasic.end:
        pop ebp
        pop edi
        ret


//------------------------------------------------------------------------------
SetTime:                                    // ecx = address of a time, edx = address of its word. Changes eax, ecx, edx
    mov eax, [ecx]
    or eax, [ecx+4]
    je :SetTime.end

    push edx
    call :PackTime
    pop edx
    mov [edx], eax

    SetTime.end:
        ret


//------------------------------------------------------------------------------
RenameFile:                                 // ecx = information: 1 replaces another file, folder, name. Gives the status
    push edi
    movzx edi, byte ptr [ecx]
    lea eax, [ecx+8]
    push eax                                // attributes for FindObject
    push dword ptr [ecx+4]
    mov ecx, esp
    call :FindObject
    add esp, 8
    cmp eax, $c0000034
    je :RenameFile.free
    test eax, eax
    jne :RenameFile.end

    mov eax, [:K.FoundSector]               // itself, with other letters
    cmp eax, [esi+:File.EntrySector]
    jne :RenameFile.other

    mov eax, [:K.FoundPlace]
    cmp eax, [esi+:File.EntryPlace]
    je :RenameFile.free

    RenameFile.other:
        mov eax, $c0000035
        test edi, edi
        je :RenameFile.end

        mov eax, $c00000d4
        cmp ebx, [:K.FoundVolume]
        jne :RenameFile.end

        mov eax, $c0000022
        cmp dword ptr [:K.FoundSector], 0
        je :RenameFile.end
        test dword ptr [:K.Found+8], :Attribute.Folder+1
        jne :RenameFile.end

        call :FindOpen
        test eax, eax
        mov eax, $c0000022
        jne :RenameFile.end

        mov ecx, [:K.FoundSector]
        call :GetBlock
        test eax, eax
        jne :RenameFile.end

        add edx, [:K.FoundPlace]
        mov byte ptr [edx], $e5
        call :MarkBlock
        mov ecx, [:K.Found]
        call :FreeClusters
        test eax, eax
        jne :RenameFile.end

    RenameFile.free:
        mov eax, $c00000d4                  // another volume
        cmp ebx, [:K.FoundVolume]
        jne :RenameFile.end

        call :MoveFile

    RenameFile.end:
        pop edi
        ret


//==============================================================================
// Questions
//==============================================================================

//------------------------------------------------------------------------------
// Fills in K.Times, K.Unit and K.ReadOnly for a file
//------------------------------------------------------------------------------
Describe:                                   // ecx = volume or 0, edx = sector of its entry, eax = place there. Changes them
    push ebx
    push edi
    mov ebx, ecx
    push eax
    push edx
    mov dword ptr [:K.Unit], $07ff
    mov dword ptr [:K.ReadOnly], 1
    mov edi, :K.Times
    mov ecx, 4

    Describe.disc:
        mov eax, [:K.DiscTime]
        stosd
        mov eax, [:K.DiscTime+4]
        stosd
        dec ecx
        jne :Describe.disc

    pop ecx
    test ebx, ebx
    je :Describe.end

    mov edi, :K.Times
    push ecx
    xor eax, eax
    mov ecx, 8
    rep stosd
    mov [:K.ReadOnly], eax
    mov dword ptr [:K.Unit], $01ff
    cmp [ebx+:Vol.Mounted], eax
    je :Describe.entry

    mov ecx, [ebx+:Vol.Shift]
    mov eax, $0200
    shl eax, cl
    dec eax
    mov [:K.Unit], eax

    Describe.entry:
        pop ecx
        test ecx, ecx                       // the first folder has no times
        je :Describe.end

        call :GetBlock
        test eax, eax
        jne :Describe.end

        add edx, [esp]
        call :EntryTimes

    Describe.end:
        pop eax
        pop edi
        pop ebx
        ret


//------------------------------------------------------------------------------
EntryTimes:                                 // edx = entry on the hard disk. Fills in K.Times. Changes eax, ecx
    push edx
    push edi
    mov edi, edx
    mov eax, [edi+:Fat.Made]
    mov ecx, :K.Times
    call :UnpackTime
    mov eax, [edi+:Fat.Used]
    mov ecx, :K.Times+8
    call :UnpackTime
    mov eax, [edi+:Fat.Written]
    mov ecx, :K.Times+16
    call :UnpackTime
    mov eax, [:K.Times+16]
    mov [:K.Times+24], eax
    mov eax, [:K.Times+20]
    mov [:K.Times+28], eax
    pop edi
    pop edx
    ret


//------------------------------------------------------------------------------
// Writes times, size and attributes: $38 bytes
//------------------------------------------------------------------------------
PutInformation:                             // edi = address, eax = attributes, edx = size. Changes eax, ecx, edi
    push eax
    call :PutTimes
    call :PutRoom
    mov eax, edx
    stosd
    xor eax, eax
    stosd
    pop eax
    call :PutAttributes
    xor eax, eax
    stosd
    ret


//------------------------------------------------------------------------------
PutRoom:                                    // edi = address, edx = size. Writes what that takes on the disk. Changes eax
    mov eax, [:K.Unit]
    add eax, edx
    jnc :PutRoom.round

    mov eax, edx                            // almost 4 GB

    PutRoom.round:
        push ecx
        mov ecx, [:K.Unit]
        not ecx
        and eax, ecx
        pop ecx
        stosd
        xor eax, eax
        stosd
        ret


//------------------------------------------------------------------------------
PutTimes:                                   // edi = address for four times. Changes ecx
    push esi
    mov esi, :K.Times
    mov ecx, 8
    rep movsd
    pop esi
    ret


//------------------------------------------------------------------------------
PutAttributes:                              // edi = address, eax = attributes
    or eax, [:K.ReadOnly]
    and eax, $37
    jne :PutAttributes.end

    mov eax, $80                            // none

    PutAttributes.end:
        stosd
        ret


//------------------------------------------------------------------------------
NtQueryFullAttributesFile:                  // Attributes, address for the information
    push edi
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [esp+8]
    call :FindObject
    push eax
    test eax, eax
    js :NtQueryFullAttributesFile.end

    mov ecx, [:K.FoundVolume]
    mov edx, [:K.FoundSector]
    mov eax, [:K.FoundPlace]
    call :Describe
    mov edi, [esp+16]
    mov eax, [:K.Found+8]
    mov edx, [:K.Found+4]
    call :PutInformation

    NtQueryFullAttributesFile.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        pop edi
        ret 8


//------------------------------------------------------------------------------
NtQueryInformationFile:                     // Handle, IoStatus, address, Size, Class
    push ebx
    push esi
    push edi
    mov ecx, [esp+16]
    mov edx, :IoFileObjectType
    call :Reference
    test eax, eax
    js :NtQueryInformationFile.end

    mov ebx, ecx
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov esi, ebx
    call :RefreshFile
    mov ecx, [ebx+:File.Volume]
    mov edx, [ebx+:File.EntrySector]
    mov eax, [ebx+:File.EntryPlace]
    call :Describe
    mov edi, [esp+24]
    mov ecx, [esp+28]
    mov edx, [ebx+:File.Size]
    mov eax, [esp+32]
    cmp eax, 34
    je :NtQueryInformationFile.all
    cmp eax, 5
    je :NtQueryInformationFile.standard
    cmp eax, 4
    je :NtQueryInformationFile.basic
    cmp eax, 14
    je :NtQueryInformationFile.position
    cmp eax, 6
    je :NtQueryInformationFile.number

    mov esi, $c0000003
    jmp :NtQueryInformationFile.done

    NtQueryInformationFile.all:
        cmp ecx, $38
        jb :NtQueryInformationFile.small

        mov eax, [ebx+:File.Attributes]
        call :PutInformation
        jmp :NtQueryInformationFile.good

    NtQueryInformationFile.standard:        // sizes, 1 name, not going to be deleted, is it a folder
        cmp ecx, $18
        jb :NtQueryInformationFile.small

        call :PutRoom
        mov eax, edx
        stosd
        xor eax, eax
        stosd
        inc eax
        stosd
        mov ecx, [ebx+:File.Attributes]
        and ecx, :Attribute.Folder
        shl ecx, 4
        mov eax, [ebx+:File.Deleted]
        or eax, ecx
        stosd
        jmp :NtQueryInformationFile.good

    NtQueryInformationFile.basic:
        cmp ecx, $28
        jb :NtQueryInformationFile.small

        call :PutTimes
        mov eax, [ebx+:File.Attributes]
        call :PutAttributes
        xor eax, eax
        stosd
        jmp :NtQueryInformationFile.good

    NtQueryInformationFile.number:
        mov eax, [ebx+:File.EntrySector]    // on the hard disk by its entry
        shl eax, 3
        mov ecx, [ebx+:File.EntryPlace]
        shr ecx, 6
        add eax, ecx
        mov ecx, [esp+28]
        cmp dword ptr [ebx+:File.Volume], 0
        jne :NtQueryInformationFile.long

        mov eax, [ebx+:File.Sector]
        jmp :NtQueryInformationFile.long

    NtQueryInformationFile.position:
        mov eax, [ebx+:File.Position]

    NtQueryInformationFile.long:
        cmp ecx, 8
        jb :NtQueryInformationFile.small

        stosd
        xor eax, eax
        stosd

    NtQueryInformationFile.good:
        xor esi, esi
        jmp :NtQueryInformationFile.done

    NtQueryInformationFile.small:
        mov esi, $c0000004

    NtQueryInformationFile.done:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov ecx, ebx
        call :ObfDereferenceObject
        mov ecx, [esp+20]
        mov [ecx], esi
        sub edi, [esp+24]
        mov [ecx+4], edi
        mov eax, esi

    NtQueryInformationFile.end:
        pop edi
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
NtQueryVolumeInformationFile:               // Handle, IoStatus, address, Size, Class
    push ebx
    push edi
    push esi
    mov ecx, [esp+16]
    mov edx, :IoFileObjectType
    call :Reference
    test eax, eax
    js :NtQueryVolumeInformationFile.end

    mov esi, [ecx+:File.Volume]
    call :ObfDereferenceObject
    mov edi, [esp+24]
    mov ecx, [esp+28]
    mov eax, [esp+32]
    mov ebx, $c0000004
    test esi, esi
    jne :NtQueryVolumeInformationFile.disk
    cmp eax, 3
    je :NtQueryVolumeInformationFile.size
    cmp eax, 1
    je :NtQueryVolumeInformationFile.volume
    cmp eax, 4
    je :NtQueryVolumeInformationFile.device

    mov ebx, $c0000003
    jmp :NtQueryVolumeInformationFile.done

    NtQueryVolumeInformationFile.size:      // sectors, free ones, sectors of a unit, bytes of a sector
        cmp ecx, $18
        jb :NtQueryVolumeInformationFile.done

        mov eax, [:K.DiscSectors]
        stosd
        xor eax, eax
        stosd
        stosd
        stosd
        inc eax
        stosd
        mov eax, $0800
        stosd
        jmp :NtQueryVolumeInformationFile.good

    NtQueryVolumeInformationFile.volume:    // time, number, length of its name: it has none
        cmp ecx, $18
        jb :NtQueryVolumeInformationFile.done

        mov eax, [:K.DiscTime]
        stosd
        mov eax, [:K.DiscTime+4]
        stosd
        mov eax, [:K.DiscTime]
        stosd
        xor eax, eax
        stosd
        stosd
        stosd
        jmp :NtQueryVolumeInformationFile.good

    NtQueryVolumeInformationFile.device:    // DVD drive; discs can be changed, and not written
        cmp ecx, 8
        jb :NtQueryVolumeInformationFile.done

        mov eax, 2
        stosd
        mov eax, 3
        stosd

        jmp :NtQueryVolumeInformationFile.good

    NtQueryVolumeInformationFile.disk:
        push :K.DriveLock
        call :RtlEnterCriticalSectionAndRegion
        mov ecx, [esp+28]
        mov eax, [esp+32]
        mov ebx, esi
        call :DescribeVolume
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop ebx
        jmp :NtQueryVolumeInformationFile.done

    NtQueryVolumeInformationFile.good:
        xor ebx, ebx

    NtQueryVolumeInformationFile.done:
        mov ecx, [esp+20]
        mov [ecx], ebx
        sub edi, [esp+24]
        mov [ecx+4], edi
        mov eax, ebx

    NtQueryVolumeInformationFile.end:
        pop esi
        pop edi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
DescribeVolume:                             // ebx = volume, eax = class, edi = address, ecx = size. Gives the status. Changes edx
    cmp eax, 4
    je :DescribeVolume.device

    push eax
    push ecx
    call :MountVolume
    pop ecx
    pop edx
    test eax, eax
    jne :DescribeVolume.end
    cmp edx, 3
    je :DescribeVolume.size
    cmp edx, 1
    je :DescribeVolume.volume
    cmp edx, 5
    je :DescribeVolume.system

    mov eax, $c0000003
    ret

    DescribeVolume.size:                    // clusters (8), free ones (8), sectors of a cluster, bytes of a sector
        cmp ecx, $18
        jb :DescribeVolume.small

        call :CountFree
        test eax, eax
        jne :DescribeVolume.end

        mov eax, [ebx+:Vol.Clusters]
        stosd
        xor eax, eax
        stosd
        mov eax, [ebx+:Vol.Free]
        stosd
        xor eax, eax
        stosd
        inc eax
        mov ecx, [ebx+:Vol.Shift]
        shl eax, cl
        stosd
        mov eax, $0200
        stosd
        jmp :DescribeVolume.good

    DescribeVolume.volume:                  // time, number, length of its name: it has none
        cmp ecx, $18
        jb :DescribeVolume.small

        xor eax, eax
        stosd
        stosd
        mov eax, [ebx+:Vol.Serial]
        stosd
        xor eax, eax
        stosd
        stosd
        stosd
        jmp :DescribeVolume.good

    DescribeVolume.system:                  // attributes, longest name, length of the system's name, name
        cmp ecx, $10
        jb :DescribeVolume.small

        xor eax, eax
        stosd
        mov eax, :NameLimit
        stosd
        mov eax, 4
        stosd
        mov eax, $58544146
        stosd
        jmp :DescribeVolume.good

    DescribeVolume.device:                  // a hard disk
        cmp ecx, 8
        jb :DescribeVolume.small

        mov eax, 7
        stosd
        xor eax, eax
        stosd

    DescribeVolume.good:
        xor eax, eax
        ret

    DescribeVolume.small:
        mov eax, $c0000004

    DescribeVolume.end:
        ret


//==============================================================================
// Folders
//==============================================================================

//------------------------------------------------------------------------------
// Gives the next entry whose name fits the mask of the first call: next entry (0), number,
// four times, size, size on the disc, attributes, length of the name, name
//------------------------------------------------------------------------------
NtQueryDirectoryFile:                       // Handle, Event, Apc, Context, IoStatus, address, Size, Class, Mask, Restart
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ecx, [ebp+8]
    mov edx, :IoFileObjectType
    call :Reference
    test eax, eax
    js :NtQueryDirectoryFile.end

    mov ebx, ecx
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov eax, $c000000d
    test dword ptr [ebx+:File.Attributes], :Attribute.Folder
    je :NtQueryDirectoryFile.done

    cmp byte ptr [ebp+44], 0
    je :NtQueryDirectoryFile.mask

    mov dword ptr [ebx+:File.Scan], 0

    NtQueryDirectoryFile.mask:
        mov esi, [ebp+40]
        test esi, esi
        je :NtQueryDirectoryFile.next
        cmp dword ptr [ebx+:File.Mask], 0
        jne :NtQueryDirectoryFile.next

        movzx edi, word ptr [esi]
        test edi, edi
        je :NtQueryDirectoryFile.next

        lea eax, [edi+4]
        push eax
        call :ExAllocatePool
        mov ecx, eax
        mov eax, $c0000017
        test ecx, ecx
        je :NtQueryDirectoryFile.done

        mov [ebx+:File.Mask], ecx
        mov [ecx], edi
        mov esi, [esi+4]
        mov eax, edi
        lea edi, [ecx+4]
        mov ecx, eax
        rep movsb

    NtQueryDirectoryFile.next:
        cmp dword ptr [ebx+:File.Volume], 0
        je :NtQueryDirectoryFile.disc

        mov esi, ebx
        call :NextOnDisk
        test eax, eax
        jne :NtQueryDirectoryFile.done

        jmp :NtQueryDirectoryFile.name

    NtQueryDirectoryFile.disc:
        mov esi, [ebx+:File.Scan]
        lea eax, [esi+:Entry.Name]
        cmp eax, [ebx+:File.Size]
        ja :NtQueryDirectoryFile.none

        mov ecx, esi
        shr ecx, 11
        add ecx, [ebx+:File.Sector]
        call :GetSector
        test eax, eax
        js :NtQueryDirectoryFile.done

        mov edx, esi                        // the rest of a sector can be empty
        and edx, $07ff
        cmp edx, $07f2                          // no room for an entry
        ja :NtQueryDirectoryFile.sector

        add edx, [:K.SectorData]
        cmp dword ptr [edx], $ffffffff
        je :NtQueryDirectoryFile.sector

        movzx edi, byte ptr [edx+:Entry.Length]
        mov [:K.EntryLength], edi
        lea eax, [esi+edi+:Entry.Name+3]
        and eax, $fffffffc
        mov [ebx+:File.Scan], eax
        lea eax, [edx+:Entry.Name]
        mov [:K.EntryName], eax
        mov eax, [edx+:Entry.Size]
        mov [:K.EntrySize], eax
        movzx eax, byte ptr [edx+:Entry.Attributes]
        mov [:K.EntryAttributes], eax
        xor ecx, ecx
        call :Describe

    NtQueryDirectoryFile.name:
        mov eax, [ebx+:File.Mask]
        test eax, eax
        je :NtQueryDirectoryFile.fits

        mov ecx, [eax]
        lea esi, [eax+4]
        mov edi, [:K.EntryName]
        mov edx, [:K.EntryLength]
        call :FitsMask
        test eax, eax
        je :NtQueryDirectoryFile.next

    NtQueryDirectoryFile.fits:
        mov ecx, [:K.EntryLength]
        add ecx, $40
        mov eax, $c0000023
        cmp ecx, [ebp+32]
        ja :NtQueryDirectoryFile.done

        mov edi, [ebp+28]
        xor eax, eax
        stosd
        mov eax, [ebx+:File.Scan]
        stosd
        call :PutTimes
        mov edx, [:K.EntrySize]
        mov eax, edx
        stosd
        xor eax, eax
        stosd
        call :PutRoom
        mov eax, [:K.EntryAttributes]
        call :PutAttributes
        mov ecx, [:K.EntryLength]
        mov eax, ecx
        stosd
        mov esi, [:K.EntryName]
        rep movsb
        sub edi, [ebp+28]
        xor eax, eax
        jmp :NtQueryDirectoryFile.status

    NtQueryDirectoryFile.sector:
        or esi, $07ff
        inc esi
        mov [ebx+:File.Scan], esi
        jmp :NtQueryDirectoryFile.next

    NtQueryDirectoryFile.none:
        mov eax, $80000006

    NtQueryDirectoryFile.done:
        xor edi, edi

    NtQueryDirectoryFile.status:
        mov esi, eax
        mov ecx, [ebp+24]
        mov [ecx], esi
        mov [ecx+4], edi
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov ecx, ebx
        call :ObfDereferenceObject
        mov ecx, [ebp+12]
        mov eax, esi
        test ecx, ecx
        je :NtQueryDirectoryFile.end
        test esi, esi
        jne :NtQueryDirectoryFile.end

    push 0
    push ecx
    call :NtSetEvent
    mov eax, esi

    NtQueryDirectoryFile.end:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 40


//------------------------------------------------------------------------------
// The next entry of a folder on the hard disk, for K.EntryName and what follows it
//------------------------------------------------------------------------------
NextOnDisk:                                 // esi = file object: File.Scan is the number of the entry. Gives the status
    push ebx
    push edi
    mov ebx, [esi+:File.Volume]
    mov ecx, [esi+:File.Volume]
    mov edx, 0
    mov eax, 0
    call :Describe
    mov ecx, [esi+:File.Sector]
    call :StartScan
    mov edi, [esi+:File.Scan]

    NextOnDisk.skip:                        // whole clusters
        mov eax, 8
        mov ecx, [ebx+:Vol.Shift]
        shl eax, cl
        cmp edi, eax
        jbe :NextOnDisk.place

        sub edi, eax
        mov ecx, [:K.ScanCluster]
        call :ReadFat
        test eax, eax
        jne :NextOnDisk.end

        mov eax, $80000006
        cmp ecx, $ffffffff
        je :NextOnDisk.end

        mov [:K.ScanCluster], ecx
        jmp :NextOnDisk.skip

    NextOnDisk.place:
        mov [:K.ScanIndex], edi

    NextOnDisk.next:
        call :ScanEntry
        test eax, eax
        js :NextOnDisk.end

        movzx edi, byte ptr [edx]
        test edi, edi
        je :NextOnDisk.last
        cmp edi, $ff
        je :NextOnDisk.last

        inc dword ptr [esi+:File.Scan]
        inc dword ptr [:K.ScanIndex]
        cmp edi, :NameLimit                 // deleted
        ja :NextOnDisk.next

    mov [:K.EntryLength], edi
    lea eax, [edx+:Fat.Name]
    mov [:K.EntryName], eax
    mov eax, [edx+:Fat.Size]
    mov [:K.EntrySize], eax
    movzx eax, byte ptr [edx+:Fat.Attributes]
    mov [:K.EntryAttributes], eax
    call :EntryTimes
    xor eax, eax
    jmp :NextOnDisk.end

    NextOnDisk.last:
        mov eax, $80000006

    NextOnDisk.end:
        pop edi
        pop ebx
        ret


//------------------------------------------------------------------------------
// Does a name fit a mask? ? stands for a letter, * for any number of them.
//------------------------------------------------------------------------------
FitsMask:                                   // esi = mask, ecx = its length, edi = name, edx = its length. Gives 1 or 0
    push ebx
    cmp ecx, 3
    jne :FitsMask.next
    cmp word ptr [esi], $2e2a               // *.* means all, also names without a dot
    jne :FitsMask.next
    cmp byte ptr [esi+2], $2a
    je :FitsMask.yes

    FitsMask.next:
        test ecx, ecx
        jne :FitsMask.letter
        test edx, edx
        jne :FitsMask.no

    FitsMask.yes:
        mov eax, 1
        pop ebx
        ret

    FitsMask.letter:
        movzx eax, byte ptr [esi]
        inc esi
        dec ecx
        cmp eax, $2a
        je :FitsMask.any
        test edx, edx
        je :FitsMask.no
        cmp eax, $3f
        je :FitsMask.same

        call :LargeLetter
        mov ebx, eax
        movzx eax, byte ptr [edi]
        call :LargeLetter
        cmp eax, ebx
        jne :FitsMask.no

    FitsMask.same:
        inc edi
        dec edx
        jmp :FitsMask.next

    FitsMask.any:                           // try each rest of the name
        push esi
        push ecx
        push edi
        push edx
        call :FitsMask
        pop edx
        pop edi
        pop ecx
        pop esi
        test eax, eax
        jne :FitsMask.yes
        test edx, edx
        je :FitsMask.no

        inc edi
        dec edx
        jmp :FitsMask.any

    FitsMask.no:
        xor eax, eax
        pop ebx
        ret
