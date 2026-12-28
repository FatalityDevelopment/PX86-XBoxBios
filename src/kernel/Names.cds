/*******************************************************************************
 Kernel - names of objects

 A list has the whole path of each object that has a name, such as \Device\MU_0. What a name
 is in must be a directory. The links in \??\ have a list of their own, in Path.cds.

 A name goes with the last handle of its object, unless it is permanent.
 ******************************************************************************/

processor x86

define Node.Next            $00             // the same places as in a link object
define Node.Length          $04
define Node.Object          $08
define Node.Text            $0c

define NameMost             220             // letters of a path
define NameRoom             224

define Flag.Named           1               // Header.Flags
define Flag.Permanent       2


//==============================================================================
// Setup
//==============================================================================

SetupNames:
    push esi
    push edi
    mov eax, 16                             // the first one has no name
    call :NewNode
    mov dword ptr [eax+:Node.Length], 0
    mov [:K.Names], eax
    call :NewDirectory
    mov ecx, [:K.Names]
    mov [ecx+:Node.Object], eax
    mov [eax], ecx
    mov esi, :DirectoryNames

    SetupNames.next:
        movzx ecx, byte ptr [esi]
        test ecx, ecx
        je :SetupNames.end

        inc esi
        lea edi, [esi+ecx]
        push ecx
        call :NewDirectory
        pop ecx
        push ebx
        mov ebx, eax
        call :InsertName
        pop ebx
        mov esi, edi
        jmp :SetupNames.next

    SetupNames.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
NewNode:                                    // eax = size. Gives a cleared block
    push edi
    push eax
    push eax
    call :ExAllocatePool
    pop ecx
    test eax, eax
    je :NewNode.end

    push eax
    mov edi, eax
    xor eax, eax
    rep stosb
    pop eax

    NewNode.end:
        pop edi
        ret


//------------------------------------------------------------------------------
NewDirectory:                               // Gives a permanent directory object, or 0
    push 4
    push 0
    push :ObDirectoryObjectType
    call :CreateObject
    test eax, eax
    je :NewDirectory.end

    mov dword ptr [eax+:Header.Flags], :Flag.Permanent

    NewDirectory.end:
        ret


//==============================================================================
// The list
//==============================================================================

//------------------------------------------------------------------------------
// The whole path that attributes stand for: directory or 0, name
//------------------------------------------------------------------------------
FullName:                                   // ecx = attributes, edx = room for it. Gives the status, ecx = length. Changes edx
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov edi, edx
    push edi
    mov ecx, [ebx]
    test ecx, ecx
    je :FullName.name

    mov esi, :DirectoryNames+1              // \??
    mov eax, 3
    cmp ecx, $fffffffd
    je :FullName.directory

    mov esi, :Win32Name+1
    mov eax, 18
    cmp ecx, $fffffffc
    je :FullName.directory

    mov edx, :ObDirectoryObjectType
    call :Reference
    test eax, eax
    js :FullName.end

    mov esi, [ecx]
    call :ObfDereferenceObject
    mov eax, $c0000033
    test esi, esi                           // it has no name itself
    je :FullName.end

    mov eax, [esi+:Node.Length]
    add esi, :Node.Text

    FullName.directory:
        mov ecx, eax
        rep movsb
        mov al, $5c
        stosb

    FullName.name:
        mov eax, $c0000033
        mov edx, [ebx+4]
        test edx, edx
        je :FullName.end

        movzx ecx, word ptr [edx]
        mov esi, [edx+4]
        lea edx, [edi+ecx]
        sub edx, [esp]
        cmp edx, :NameMost
        ja :FullName.end

        rep movsb
        mov ecx, edi
        mov edx, [esp]
        sub ecx, edx

    FullName.strip:                         // without backslashes at the end
        test ecx, ecx
        je :FullName.good
        cmp byte ptr [edx+ecx-1], $5c
        jne :FullName.first

        dec ecx
        jmp :FullName.strip

    FullName.first:
        mov eax, $c000003b
        cmp byte ptr [edx], $5c
        jne :FullName.end

    FullName.good:
        xor eax, eax

    FullName.end:
        pop edi
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
LookupName:                                 // esi = path, ecx = length. Gives the object with a new reference, or 0. Changes ecx, edx
    push esi
    push edi
    pushfd
    cli
    mov edi, ecx
    mov edx, :K.Names
    call :FindInList
    test eax, eax
    je :LookupName.link

    mov ecx, [eax+:Node.Object]
    jmp :LookupName.found

    LookupName.link:
        call :SkipLinks
        mov eax, 0
        jne :LookupName.end

        mov ecx, edi
        call :FindLink
        test eax, eax
        je :LookupName.end

        mov ecx, eax

    LookupName.found:
        call :ObfReferenceObject
        mov eax, ecx

    LookupName.end:
        popfd
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
InsertName:                                 // ebx = object, esi = path, ecx = length. Gives the status. Changes ecx, edx
    push edi
    push ebp
    mov edi, ecx

    InsertName.parent:
        dec ecx
        mov eax, $c0000033
        js :InsertName.end
        cmp byte ptr [esi+ecx], $5c
        jne :InsertName.parent

    mov edx, :K.Names
    call :FindInList
    mov ecx, eax
    mov eax, $c000003a
    test ecx, ecx
    je :InsertName.end

    mov ecx, [ecx+:Node.Object]
    cmp dword ptr [ecx+:Header.Type], :ObDirectoryObjectType
    jne :InsertName.end

    lea eax, [edi+:Node.Text]
    call :NewNode
    mov ebp, eax
    mov eax, $c0000017
    test ebp, ebp
    je :InsertName.end

    mov [ebp+:Node.Object], ebx
    mov [ebp+:Node.Length], edi
    push esi
    push edi
    mov ecx, edi
    lea edi, [ebp+:Node.Text]
    rep movsb
    pop edi
    pop esi

    pushfd
    cli
    mov ecx, edi
    mov edx, :K.Names
    call :FindInList
    test eax, eax
    jne :InsertName.there

    mov [edx], ebp                          // at the end of the list
    popfd
    or dword ptr [ebx+:Header.Flags], :Flag.Named
    cmp dword ptr [ebx+:Header.Type], :ObDirectoryObjectType
    jne :InsertName.end

    mov [ebx], ebp                          // a directory knows its path
    jmp :InsertName.end

    InsertName.there:
        popfd
        push ebp
        call :ExFreePool
        mov eax, $c0000035

    InsertName.end:
        pop ebp
        pop edi
        ret


//------------------------------------------------------------------------------
RemoveName:                                 // ecx = object. Changes eax, ecx, edx
    test dword ptr [ecx+:Header.Flags], :Flag.Named
    je :RemoveName.end

    and dword ptr [ecx+:Header.Flags], $fffffffe
    pushfd
    cli
    mov edx, :K.Names

    RemoveName.next:
        mov eax, [edx]
        test eax, eax
        je :RemoveName.leave
        cmp ecx, [eax+:Node.Object]
        je :RemoveName.found

        mov edx, eax
        jmp :RemoveName.next

    RemoveName.found:
        mov ecx, [eax+:Node.Next]
        mov [edx], ecx
        push eax
        call :ExFreePool

    RemoveName.leave:
        popfd

    RemoveName.end:
        ret


//==============================================================================
// Handles for objects with names
//==============================================================================

//------------------------------------------------------------------------------
// The arguments of ObInsertObject. Attributes: directory, name, options: $10 permanent,
// $80 opens the one that has the name already
//------------------------------------------------------------------------------
InsertNamed:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, :NameRoom
    mov ebx, [ebp+8]
    mov ecx, [ebp+12]
    mov edx, esp
    call :FullName
    test eax, eax
    jne :InsertNamed.failed

    mov esi, esp
    mov edi, ecx
    call :LookupName
    test eax, eax
    jne :InsertNamed.there

    mov ecx, edi
    call :InsertName
    test eax, eax
    jne :InsertNamed.failed

    mov ecx, [ebp+12]
    test dword ptr [ecx+8], $10
    je :InsertNamed.handle

    or dword ptr [ebx+:Header.Flags], :Flag.Permanent
    inc dword ptr [ebx+:Header.Pointers]

    InsertNamed.handle:
        push dword ptr [ebp+20]
        push dword ptr [ebp+16]
        push 0
        push ebx
        call :InsertPlain
        jmp :InsertNamed.end

    InsertNamed.there:
        mov esi, eax
        mov eax, $c0000035
        mov ecx, [ebp+12]
        test dword ptr [ecx+8], $80
        je :InsertNamed.other

        mov eax, $c0000024
        mov ecx, [ebx+:Header.Type]
        cmp ecx, [esi+:Header.Type]
        jne :InsertNamed.other

        push dword ptr [ebp+20]
        push dword ptr [ebp+16]
        push 0
        push esi
        call :InsertPlain
        test eax, eax
        js :InsertNamed.failed

        mov eax, $40000000                  // it was there
        jmp :InsertNamed.release

    InsertNamed.other:
        push eax
        mov ecx, esi
        call :ObfDereferenceObject
        pop eax

    InsertNamed.failed:
        mov ecx, [ebp+20]
        mov dword ptr [ecx], 0

    InsertNamed.release:                    // the new object is not needed
        push eax
        mov ecx, ebx
        call :ObfDereferenceObject
        pop eax

    InsertNamed.end:
        add esp, :NameRoom
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 16


//------------------------------------------------------------------------------
OpenNamed:                                  // ecx = attributes, edx = type or 0. Gives the status, ecx = object with a new reference
    push esi
    push edi
    sub esp, :NameRoom
    mov edi, edx
    mov edx, esp
    call :FullName
    test eax, eax
    jne :OpenNamed.none

    mov esi, esp
    call :LookupName
    mov ecx, eax
    mov eax, $c0000034
    test ecx, ecx
    je :OpenNamed.none

    xor eax, eax
    test edi, edi
    je :OpenNamed.end
    cmp edi, [ecx+:Header.Type]
    je :OpenNamed.end

    call :ObfDereferenceObject
    mov eax, $c0000024

    OpenNamed.none:
        xor ecx, ecx

    OpenNamed.end:
        add esp, :NameRoom
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
ObOpenObjectByName:                         // Attributes, Type, more for its type, address for the handle
    mov ecx, [esp+4]
    mov edx, [esp+8]
    call :OpenNamed
    mov edx, [esp+16]
    mov dword ptr [edx], 0
    test eax, eax
    js :ObOpenObjectByName.end

    push edx
    push 0
    push 0
    push ecx
    call :InsertPlain

    ObOpenObjectByName.end:
        ret 16


//------------------------------------------------------------------------------
ObReferenceObjectByName:                    // Name, options, Type, more for its type, address for the object
    push 0
    push dword ptr [esp+8]
    push 0
    mov ecx, esp
    mov edx, [esp+24]
    call :OpenNamed
    add esp, 12
    mov edx, [esp+20]
    mov [edx], ecx
    ret 20


//------------------------------------------------------------------------------
ObMakeTemporaryObject:                      // Object: it goes when nobody needs it any more
    mov ecx, [esp+4]
    test dword ptr [ecx+:Header.Flags], :Flag.Permanent
    je :ObMakeTemporaryObject.end

    and dword ptr [ecx+:Header.Flags], $fffffffd
    cmp dword ptr [ecx+:Header.Handles], 0
    jne :ObMakeTemporaryObject.release

    call :RemoveName
    mov ecx, [esp+4]

    ObMakeTemporaryObject.release:
        call :ObfDereferenceObject

    ObMakeTemporaryObject.end:
        ret 4


//==============================================================================
// Directories
//==============================================================================

NtCreateDirectoryObject:                    // address for the handle, Attributes
    push 4
    push 0
    push :ObDirectoryObjectType
    call :CreateObject
    test eax, eax
    je :NtCreateDirectoryObject.full

    push dword ptr [esp+4]
    push 0
    push dword ptr [esp+16]
    push eax
    call :ObInsertObject
    ret 8

    NtCreateDirectoryObject.full:
        mov eax, $c0000017
        ret 8


//------------------------------------------------------------------------------
NtOpenDirectoryObject:                      // address for the handle, Attributes
    mov eax, [esp+4]
    mov edx, [esp+8]
    push eax
    push 0
    push :ObDirectoryObjectType
    push edx
    call :ObOpenObjectByName
    ret 8


//------------------------------------------------------------------------------
// Gives one entry: name as a string, four letters for its type, then the name's text
//------------------------------------------------------------------------------
NtQueryDirectoryObject:                     // Handle, address, Size, Restart, address of the entry's number, address for the length or 0
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    push 0                                  // ebp-16: 1 in the list of links
    mov ecx, [ebp+8]
    mov edx, :ObDirectoryObjectType
    call :Reference
    test eax, eax
    js :NtQueryDirectoryObject.end

    mov esi, [ecx]                          // esi = its own node
    call :ObfDereferenceObject
    mov eax, $c0000008
    test esi, esi
    je :NtQueryDirectoryObject.end

    mov ecx, [ebp+24]
    cmp byte ptr [ebp+20], 0
    je :NtQueryDirectoryObject.start

    mov dword ptr [ecx], 0

    NtQueryDirectoryObject.start:
        mov edi, [ecx]                      // edi = entries to skip
        pushfd
        cli
        mov ebx, [:K.Names]

    NtQueryDirectoryObject.next:
        test ebx, ebx
        je :NtQueryDirectoryObject.links
        cmp dword ptr [ebp-16], 0
        jne :NtQueryDirectoryObject.link

        call :InDirectory
        jne :NtQueryDirectoryObject.skip

        mov eax, [ebx+:Node.Object]
        mov eax, [eax+:Header.Type]
        mov eax, [eax+$18]
        lea edx, [ebx+ecx+:Node.Text+1]     // edx = name, ecx = its length
        neg ecx
        add ecx, [ebx+:Node.Length]
        dec ecx
        jmp :NtQueryDirectoryObject.entry

    NtQueryDirectoryObject.link:
        mov eax, $626d7953
        lea edx, [ebx+:Link.Text]
        mov ecx, [ebx+:Link.NameLength]

    NtQueryDirectoryObject.entry:
        dec edi
        js :NtQueryDirectoryObject.found

    NtQueryDirectoryObject.skip:
        mov ebx, [ebx]
        jmp :NtQueryDirectoryObject.next

    NtQueryDirectoryObject.links:
        mov eax, $8000001a                  // no more
        cmp dword ptr [ebp-16], 0
        jne :NtQueryDirectoryObject.leave
        cmp dword ptr [esi+:Node.Length], 3
        jne :NtQueryDirectoryObject.leave
        cmp dword ptr [esi+:Node.Text], $003f3f5c
        jne :NtQueryDirectoryObject.leave

        mov dword ptr [ebp-16], 1
        mov ebx, [:K.Links]
        jmp :NtQueryDirectoryObject.next

    NtQueryDirectoryObject.found:
        push eax
        lea eax, [ecx+13]
        mov edi, [ebp+28]
        test edi, edi
        je :NtQueryDirectoryObject.room

        mov [edi], eax

    NtQueryDirectoryObject.room:
        cmp eax, [ebp+16]
        pop eax
        mov edi, [ebp+12]
        mov esi, edx
        ja :NtQueryDirectoryObject.small

        mov [edi+8], eax
        mov [edi], cx
        lea eax, [ecx+1]
        mov [edi+2], ax
        lea eax, [edi+12]
        mov [edi+4], eax
        mov edi, eax
        rep movsb
        mov byte ptr [edi], 0
        mov ecx, [ebp+24]
        inc dword ptr [ecx]
        xor eax, eax
        jmp :NtQueryDirectoryObject.leave

    NtQueryDirectoryObject.small:
        mov eax, $c0000023

    NtQueryDirectoryObject.leave:
        popfd

    NtQueryDirectoryObject.end:
        pop ecx
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 24


//------------------------------------------------------------------------------
// The zero flag is set if a node is in a directory, but not in another one inside it
//------------------------------------------------------------------------------
InDirectory:                                // ebx = node, esi = that of the directory. Gives ecx = length of its path. Changes eax, edx
    mov ecx, [esi+:Node.Length]
    lea eax, [ecx+1]
    cmp eax, [ebx+:Node.Length]
    jae :InDirectory.no
    cmp byte ptr [ebx+ecx+:Node.Text], $5c
    jne :InDirectory.no

    push esi
    push edi
    push ecx
    add esi, :Node.Text
    lea edi, [ebx+:Node.Text]
    call :SameText
    pop ecx
    pop edi
    pop esi
    test eax, eax
    jne :InDirectory.no

    lea edx, [ecx+1]

    InDirectory.next:
        cmp byte ptr [ebx+edx+:Node.Text], $5c
        je :InDirectory.no

        inc edx
        cmp edx, [ebx+:Node.Length]
        jne :InDirectory.next

    cmp eax, eax
    ret

    InDirectory.no:
        or eax, 1
        ret


memalign quad

ObDirectoryObjectType:                      // as in Object.cds
    .word :ExAllocatePoolWithTag, :ExFreePool, 0, 0, 0, 0, $65726944

DirectoryNames:                             // each: length, text
    .byte 3, $5c, $3f, $3f                                                          // \??
    .byte 7, $5c, $44, $65, $76, $69, $63, $65                                      // \Device
    .byte 17, $5c, $44, $65, $76, $69, $63, $65, $5c, $48, $61, $72, $64, $64, $69, $73, $6b, $30   // \Device\Harddisk0
Win32Name:                                  // \Win32NamedObjects
    .byte 18, $5c, $57, $69, $6e, $33, $32, $4e, $61, $6d, $65, $64, $4f, $62, $6a, $65, $63, $74, $73
    .byte 0
