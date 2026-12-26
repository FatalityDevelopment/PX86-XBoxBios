/*******************************************************************************
 Kernel - names of files

 \Device\CdRom0\...                 the disc in the drive
 \Device\Harddisk0\Partition1\...   a volume of the hard disk: 1 to 5, see Fatx.cds. Without
                                    the last backslash the volume itself, 0 is the disk
 \??\D:\...                         through the link with the name D:

 A disc has its description in sector 32: 20 letters, then the sector and size of the first
 folder. The entries of a folder are a tree in the order of their names:
   $00 where the smaller ones go on, in words of 4 bytes, $02 the larger ones,
   $04 first sector, $08 size, $0c attributes, $0d length of the name, $0e name

 All of this works with K.DriveLock.
 ******************************************************************************/

processor x86

define Entry.Smaller        $00
define Entry.Larger         $02
define Entry.Sector         $04
define Entry.Size           $08
define Entry.Attributes     $0c
define Entry.Length         $0d
define Entry.Name           $0e

define Attribute.Folder     $10

define Link.Next            $00             // link object
define Link.NameLength      $04
define Link.TargetLength    $08
define Link.Text            $0c             // name, then target

define DeviceLength         14              // of its name
define DiskLength           27              // without the number


//==============================================================================
// Disc
//==============================================================================

MountDisc:                                  // Gives the status
    push esi
    push edi
    mov dword ptr [:K.DiscRoot], 0
    mov dword ptr [:K.DrivePacket], $25     // how large it is
    mov dword ptr [:K.DrivePacket+4], 0
    mov dword ptr [:K.DrivePacket+8], 0
    mov edx, :K.DriveSense
    mov ecx, 8
    call :DriveCommand
    test eax, eax
    jne :MountDisc.end

    mov eax, [:K.DriveSense]
    bswap eax
    inc eax
    mov [:K.DiscSectors], eax
    mov ecx, 32
    call :GetSector
    test eax, eax
    jne :MountDisc.end

    mov esi, :DiscText
    mov edi, [:K.SectorData]
    mov ecx, 5
    mov eax, $c000014f                      // a disc of another kind
    repe cmpsd
    jne :MountDisc.end

    mov eax, [edi]
    mov [:K.DiscRoot], eax
    mov eax, [edi+4]
    mov [:K.DiscRootSize], eax
    mov eax, [edi+8]
    mov [:K.DiscTime], eax
    mov eax, [edi+12]
    mov [:K.DiscTime+4], eax
    xor eax, eax

    MountDisc.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
// Follows a path from the folder K.Found on, to what is then in K.Found
//------------------------------------------------------------------------------
FindFile:                                   // ecx = path, edx = its length. Gives the status
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    lea edi, [ecx+edx]
    test edx, edx
    je :FindFile.part
    cmp dword ptr [:K.FoundPlace], $ffffffff
    jne :FindFile.part

    mov ebx, [:K.FoundVolume]               // from a volume itself to its first folder
    call :MountVolume
    test eax, eax
    jne :FindFile.end

    call :FindRoot

    FindFile.part:
        xor eax, eax
        cmp esi, edi
        jae :FindFile.end
        cmp byte ptr [esi], $5c
        jne :FindFile.name

        inc esi
        jmp :FindFile.part

    FindFile.name:                          // esi to ebx
        mov eax, $c000003a
        test dword ptr [:K.Found+8], :Attribute.Folder
        je :FindFile.end

        mov ecx, edi
        sub ecx, esi
        mov edx, esi
        call :PartLength
        lea ebx, [esi+eax]
        cmp dword ptr [:K.FoundVolume], 0
        jne :FindFile.disk

        xor ebp, ebp                        // ebp = place in the folder
        mov dword ptr [:K.Steps], 4096      // a damaged tree could have a circle

    FindFile.entry:
        dec dword ptr [:K.Steps]
        je :FindFile.damaged

        lea eax, [ebp+:Entry.Name]
        cmp eax, [:K.Found+4]
        ja :FindFile.missing

        mov ecx, ebp
        shr ecx, 11
        add ecx, [:K.Found]
        call :GetSector
        test eax, eax
        jne :FindFile.end

        mov edx, ebp
        and edx, $07ff
        add edx, [:K.SectorData]
        call :CompareName
        je :FindFile.found

        movzx ecx, word ptr [edx+:Entry.Smaller]
        js :FindFile.side

        movzx ecx, word ptr [edx+:Entry.Larger]

    FindFile.side:
        test ecx, ecx
        je :FindFile.missing
        cmp ecx, $ffff
        je :FindFile.missing

        lea ebp, [ecx*4]
        jmp :FindFile.entry

    FindFile.disk:
        mov [:K.NewName], esi
        mov [:K.NewLength], eax
        mov ecx, [:K.Found]
        mov [:K.FoundParent], ecx
        push ebx
        mov ebx, [:K.FoundVolume]
        call :FindEntry
        pop ebx
        cmp eax, $c0000034
        je :FindFile.missing
        test eax, eax
        jne :FindFile.end

        call :TakeEntry
        mov esi, ebx
        jmp :FindFile.part

    FindFile.found:
        mov eax, [edx+:Entry.Sector]
        mov [:K.Found], eax
        mov eax, [edx+:Entry.Size]
        mov [:K.Found+4], eax
        movzx eax, byte ptr [edx+:Entry.Attributes]
        mov [:K.Found+8], eax
        mov esi, ebx
        jmp :FindFile.part

    FindFile.missing:
        mov eax, $c0000034                  // the last part, or a folder on the way
        cmp ebx, edi
        je :FindFile.end
        cmp byte ptr [ebx], $5c
        jne :FindFile.way

        inc ebx
        jmp :FindFile.missing

    FindFile.way:
        mov eax, $c000003a
        jmp :FindFile.end

    FindFile.damaged:
        mov eax, $c0000102

    FindFile.end:
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
FindRoot:                                   // ebx = volume. Tells K.Found about its first folder
    mov dword ptr [:K.Found], 1
    mov dword ptr [:K.Found+4], 0
    mov dword ptr [:K.Found+8], :Attribute.Folder
    mov [:K.FoundVolume], ebx
    mov dword ptr [:K.FoundSector], 0
    mov dword ptr [:K.FoundPlace], 0
    mov dword ptr [:K.FoundParent], 0
    ret


//------------------------------------------------------------------------------
PartLength:                                 // edx = text, ecx = its length. eax = that up to a backslash
    xor eax, eax

    PartLength.next:
        cmp eax, ecx
        je :PartLength.end
        cmp byte ptr [edx+eax], $5c
        je :PartLength.end

        inc eax
        jmp :PartLength.next

    PartLength.end:
        ret


//------------------------------------------------------------------------------
// Compares the name from esi to ebx with that of an entry, and sets the flags by it
//------------------------------------------------------------------------------
CompareName:                                // edx = entry. Changes eax, ecx
    push esi
    push edi
    push ebp
    movzx ebp, byte ptr [edx+:Entry.Length]
    lea edi, [edx+:Entry.Name]

    CompareName.next:
        cmp esi, ebx
        je :CompareName.short
        test ebp, ebp
        je :CompareName.long

        movzx eax, byte ptr [esi]
        call :LargeLetter
        mov ecx, eax
        movzx eax, byte ptr [edi]
        call :LargeLetter
        sub ecx, eax
        jne :CompareName.end

        inc esi
        inc edi
        dec ebp
        jmp :CompareName.next

    CompareName.short:
        mov ecx, ebp
        neg ecx
        jmp :CompareName.end

    CompareName.long:
        mov ecx, 1

    CompareName.end:
        pop ebp
        pop edi
        pop esi
        test ecx, ecx
        ret


//------------------------------------------------------------------------------
LargeLetter:                                // eax = letter
    cmp eax, $61
    jb :LargeLetter.end
    cmp eax, $7a
    ja :LargeLetter.end

    sub eax, $20

    LargeLetter.end:
        ret


//------------------------------------------------------------------------------
SameText:                                   // esi, edi = texts, ecx = length. eax = 0 if they are the same. Changes ecx, edx
    push esi
    push edi

    SameText.next:
        xor eax, eax
        test ecx, ecx
        je :SameText.end

        movzx eax, byte ptr [esi]
        call :LargeLetter
        mov edx, eax
        movzx eax, byte ptr [edi]
        call :LargeLetter
        sub eax, edx
        jne :SameText.end

        inc esi
        inc edi
        dec ecx
        jmp :SameText.next

    SameText.end:
        pop edi
        pop esi
        ret


//==============================================================================
// Paths
//==============================================================================

//------------------------------------------------------------------------------
// Finds what the attributes of an object name
//------------------------------------------------------------------------------
FindObject:                                 // ecx = attributes: root, address of the name. Gives the status
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov eax, $c0000033
    mov ecx, [ebx+4]
    test ecx, ecx
    je :FindObject.end

    movzx edi, word ptr [ecx]               // esi = name, edi = length
    mov esi, [ecx+4]
    mov ecx, [ebx]
    cmp ecx, $fffffffd                      // the folder of links
    je :FindObject.link
    test ecx, ecx
    je :FindObject.whole

    mov edx, :IoFileObjectType              // from an open folder on
    call :Reference
    test eax, eax
    js :FindObject.end

    mov eax, [ecx+:File.Sector]
    mov [:K.Found], eax
    mov eax, [ecx+:File.Size]
    mov [:K.Found+4], eax
    mov eax, [ecx+:File.Attributes]
    mov [:K.Found+8], eax
    mov eax, [ecx+:File.Volume]
    mov [:K.FoundVolume], eax
    mov eax, [ecx+:File.EntrySector]
    mov [:K.FoundSector], eax
    mov eax, [ecx+:File.EntryPlace]
    mov [:K.FoundPlace], eax
    mov eax, [ecx+:File.Parent]
    mov [:K.FoundParent], eax
    call :ObfDereferenceObject
    jmp :FindObject.rest

    FindObject.whole:
        call :SkipLinks
        jne :FindObject.device

    FindObject.link:
        mov edx, esi
        mov ecx, edi
        call :PartLength
        mov ebx, eax
        mov ecx, eax
        call :FindLink
        mov ecx, eax
        mov eax, $c000003a
        test ecx, ecx
        je :FindObject.end

        add esi, ebx                        // on with its target, then the rest
        sub edi, ebx
        mov edx, [ecx+:Link.TargetLength]
        mov eax, [ecx+:Link.NameLength]
        lea ecx, [ecx+eax+:Link.Text]
        call :FindDevice
        test eax, eax
        js :FindObject.end

    FindObject.rest:
        mov ecx, esi
        mov edx, edi
        call :FindFile
        jmp :FindObject.end

    FindObject.device:
        mov ecx, esi
        mov edx, edi
        call :FindDevice

    FindObject.end:
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
// Takes \??\ off the name in esi and edi. The zero flag is set if it was there.
//------------------------------------------------------------------------------
SkipLinks:                                  // Changes eax
    cmp edi, 4
    jb :SkipLinks.end
    cmp dword ptr [esi], $5c3f3f5c
    jne :SkipLinks.end

    add esi, 4
    sub edi, 4
    xor eax, eax

    SkipLinks.end:
        ret


//------------------------------------------------------------------------------
FindDevice:                                 // ecx = path with a device, edx = length. Gives the status
    push esi
    push edi
    mov esi, ecx
    mov edi, edx
    cmp edi, :DiskLength+1
    jb :FindDevice.drive

    push edi
    mov edi, :DiskText
    mov ecx, :DiskLength
    call :SameText
    pop edi
    test eax, eax
    je :FindDevice.disk

    FindDevice.drive:
        cmp edi, :DeviceLength
        jb :FindDevice.missing

    push edi
    mov edi, :DeviceText
    mov ecx, :DeviceLength
    call :SameText
    pop edi
    test eax, eax
    jne :FindDevice.missing

    add esi, :DeviceLength
    sub edi, :DeviceLength
    je :FindDevice.disc
    cmp byte ptr [esi], $5c
    jne :FindDevice.missing

    FindDevice.disc:                        // is it still the same? Else K.DiscRoot is 0 then
        xor ecx, ecx
        mov [:K.DrivePacket], ecx
        mov [:K.DrivePacket+4], ecx
        mov [:K.DrivePacket+8], ecx
        call :DriveCommand
        test eax, eax
        jne :FindDevice.end
        cmp [:K.DiscRoot], eax
        jne :FindDevice.root

        call :MountDisc
        test eax, eax
        jne :FindDevice.end

    FindDevice.root:
        mov eax, [:K.DiscRoot]
        mov [:K.Found], eax
        mov eax, [:K.DiscRootSize]
        mov [:K.Found+4], eax
        mov dword ptr [:K.Found+8], :Attribute.Folder
        xor eax, eax
        mov [:K.FoundVolume], eax
        mov [:K.FoundSector], eax
        mov [:K.FoundPlace], eax

    FindDevice.rest:
        mov ecx, esi
        mov edx, edi
        call :FindFile
        jmp :FindDevice.end

    FindDevice.disk:
        movzx eax, byte ptr [esi+:DiskLength]
        sub eax, $30
        cmp eax, :VolumeCount
        jae :FindDevice.missing

        add esi, :DiskLength+1
        sub edi, :DiskLength+1
        je :FindDevice.volume
        cmp byte ptr [esi], $5c
        jne :FindDevice.missing

    FindDevice.volume:
        imul ecx, eax, :Vol.Size
        add ecx, :K.Volumes
        mov eax, $c000000e
        cmp dword ptr [:K.DiskSectors], 0
        je :FindDevice.end

    FindDevice.whole:
        mov [:K.FoundVolume], ecx
        mov dword ptr [:K.Found], 0
        mov eax, [ecx+:Vol.Sectors]         // its bytes, as far as a word goes
        shl eax, 9
        test dword ptr [ecx+:Vol.Sectors], $ff800000
        je :FindDevice.size

        mov eax, $fffffe00

    FindDevice.size:
        mov [:K.Found+4], eax
        mov dword ptr [:K.Found+8], 0
        mov dword ptr [:K.FoundSector], 0
        mov dword ptr [:K.FoundPlace], $ffffffff
        jmp :FindDevice.rest

    FindDevice.missing:                     // a device of a program, with sectors?
        mov eax, $c000003a
        cmp edi, 8
        jbe :FindDevice.end

        lea edx, [esi+8]                    // behind \Device\
        lea ecx, [edi-8]
        call :PartLength
        push ebx
        lea ebx, [eax+8]
        mov ecx, ebx
        mov edx, :K.Names
        call :FindInList
        mov ecx, eax
        mov eax, $c000003a
        test ecx, ecx
        je :FindDevice.other

        mov ecx, [ecx+:Node.Object]
        cmp dword ptr [ecx+:Header.Type], :IoDeviceObjectType
        jne :FindDevice.other
        cmp dword ptr [ecx+:Dev.Mounted], 0
        jne :FindDevice.other
        cmp dword ptr [ecx+:Dev.Driver], :KernelDriver
        je :FindDevice.other

        call :DeviceVolume
        test eax, eax
        js :FindDevice.other

        add esi, ebx
        sub edi, ebx
        pop ebx
        jmp :FindDevice.whole

    FindDevice.other:
        pop ebx

    FindDevice.end:
        pop edi
        pop esi
        ret


//==============================================================================
// Links
//==============================================================================

FindLink:                                   // esi = name, ecx = length. eax = link or 0, edx = where its address is
    mov edx, :K.Links


//------------------------------------------------------------------------------
FindInList:                                 // the same with edx = address of the first. Objects with names are in such a list too
    push ebx
    push edi
    push ebp
    mov ebp, ecx
    mov ebx, edx

    FindLink.next:
        mov eax, [ebx]
        test eax, eax
        je :FindLink.end
        cmp ebp, [eax+:Link.NameLength]
        jne :FindLink.other

        lea edi, [eax+:Link.Text]
        mov ecx, ebp
        call :SameText
        test eax, eax
        mov eax, [ebx]
        je :FindLink.end

    FindLink.other:
        mov ebx, eax                        // Link.Next is at its start
        jmp :FindLink.next

    FindLink.end:
        mov edx, ebx
        pop ebp
        pop edi
        pop ebx
        ret


//------------------------------------------------------------------------------
IoCreateSymbolicLink:                       // Name, Target
    push ebx
    push esi
    push edi
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [esp+16]
    movzx edi, word ptr [ecx]
    mov esi, [ecx+4]
    call :SkipLinks
    mov ecx, edi
    call :FindLink
    mov ebx, $c0000035
    test eax, eax
    jne :IoCreateSymbolicLink.end

    mov ecx, [esp+20]
    movzx eax, word ptr [ecx]
    lea eax, [eax+edi+:Link.Text]
    push eax
    push 0
    push :ObSymbolicLinkObjectType
    call :CreateObject
    mov ebx, $c0000017
    test eax, eax
    je :IoCreateSymbolicLink.end

    mov ebx, [:K.Links]
    mov [eax+:Link.Next], ebx
    mov [:K.Links], eax
    mov [eax+:Link.NameLength], edi
    mov ecx, [esp+20]
    movzx edx, word ptr [ecx]
    mov [eax+:Link.TargetLength], edx
    mov ecx, edi
    lea edi, [eax+:Link.Text]
    rep movsb
    mov ecx, [esp+20]
    mov esi, [ecx+4]
    mov ecx, edx
    rep movsb
    xor ebx, ebx

    IoCreateSymbolicLink.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov eax, ebx
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
IoDeleteSymbolicLink:                       // Name
    push ebx
    push esi
    push edi
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [esp+16]
    movzx edi, word ptr [ecx]
    mov esi, [ecx+4]
    call :SkipLinks
    mov ecx, edi
    call :FindLink
    mov ebx, $c0000034
    test eax, eax
    je :IoDeleteSymbolicLink.end

    mov ecx, [eax+:Link.Next]
    mov [edx], ecx
    mov ecx, eax
    call :ObfDereferenceObject
    xor ebx, ebx

    IoDeleteSymbolicLink.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov eax, ebx
        pop edi
        pop esi
        pop ebx
        ret 4


//------------------------------------------------------------------------------
NtOpenSymbolicLinkObject:                   // address for the handle, Attributes
    push ebx
    push esi
    push edi
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ecx, [esp+20]
    mov ecx, [ecx+4]
    movzx edi, word ptr [ecx]
    mov esi, [ecx+4]
    call :SkipLinks
    mov ecx, edi
    call :FindLink
    mov ebx, eax
    test ebx, ebx
    je :NtOpenSymbolicLinkObject.leave

    mov ecx, ebx
    call :ObfReferenceObject

    NtOpenSymbolicLinkObject.leave:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov eax, $c0000034
        test ebx, ebx
        je :NtOpenSymbolicLinkObject.end

    push dword ptr [esp+16]
    push 0
    push 0
    push ebx
    call :ObInsertObject

    NtOpenSymbolicLinkObject.end:
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
NtQuerySymbolicLinkObject:                  // Handle, string for the target, address for its length or 0
    push ebx
    push esi
    push edi
    mov ecx, [esp+16]
    mov edx, :ObSymbolicLinkObjectType
    call :Reference
    test eax, eax
    js :NtQuerySymbolicLinkObject.end

    mov ebx, ecx
    mov ecx, [ebx+:Link.TargetLength]
    mov eax, [esp+24]
    test eax, eax
    je :NtQuerySymbolicLinkObject.room

    mov [eax], ecx

    NtQuerySymbolicLinkObject.room:
        mov edx, [esp+20]
        movzx eax, word ptr [edx+2]
        cmp eax, ecx
        mov eax, $c0000023
        jb :NtQuerySymbolicLinkObject.done

    mov [edx], cx
    mov edi, [edx+4]
    mov eax, [ebx+:Link.NameLength]
    lea esi, [ebx+eax+:Link.Text]
    rep movsb
    xor eax, eax

    NtQuerySymbolicLinkObject.done:
        push eax
        mov ecx, ebx
        call :ObfDereferenceObject
        pop eax

    NtQuerySymbolicLinkObject.end:
        pop edi
        pop esi
        pop ebx
        ret 12


memalign quad

DiscText:                                   // MICROSOFT*XBOX*MEDIA
    .byte $4d, $49, $43, $52, $4f, $53, $4f, $46, $54, $2a, $58, $42, $4f, $58, $2a, $4d, $45, $44, $49, $41

DiskText:                                   // \Device\Harddisk0\Partition
    .byte $5c, $44, $65, $76, $69, $63, $65, $5c, $48, $61, $72, $64, $64, $69, $73, $6b, $30
    .byte $5c, $50, $61, $72, $74, $69, $74, $69, $6f, $6e
