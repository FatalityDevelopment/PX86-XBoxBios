/*******************************************************************************
 Kernel - small functions: counters, lists, memory, strings, numbers
 ******************************************************************************/

processor x86


//==============================================================================
// In one step, for threads and interrupts that share a value
//==============================================================================

InterlockedCompareExchange:                 // ecx = address, edx = new value, value that must be there. Gives the old one
    mov eax, [esp+4]
    cmpxchg [ecx], edx
    ret 4


//------------------------------------------------------------------------------
InterlockedDecrement:                       // ecx = address. Gives the new value
    or eax, $ffffffff
    xadd [ecx], eax
    dec eax
    ret


//------------------------------------------------------------------------------
InterlockedIncrement:                       // ecx = address. Gives the new value
    xor eax, eax
    inc eax
    xadd [ecx], eax
    inc eax
    ret


//------------------------------------------------------------------------------
InterlockedExchange:                        // ecx = address, edx = new value. Gives the old one
    mov eax, edx
    xchg [ecx], eax
    ret


//------------------------------------------------------------------------------
InterlockedExchangeAdd:                     // ecx = address, edx = summand. Gives the old value
    mov eax, edx
    xadd [ecx], eax
    ret


//------------------------------------------------------------------------------
ExInterlockedCompareExchange64:             // ecx = address, edx = address of the new value, address of the one that must be there
    push ebx
    push esi
    mov esi, ecx
    mov ebx, [edx]
    mov ecx, [edx+4]
    mov eax, [esp+12]
    mov edx, [eax+4]
    mov eax, [eax]
    cmpxchg8b qword ptr [esi]
    pop esi
    pop ebx
    ret 4


//------------------------------------------------------------------------------
ExInterlockedAddLargeInteger:               // Address, Summand (8), Lock. Gives the old value in edx:eax
    push ebx
    pushfd
    cli
    mov ebx, [esp+12]
    mov eax, [ebx]
    mov edx, [ebx+4]
    mov ecx, [esp+16]
    add [ebx], ecx
    mov ecx, [esp+20]
    adc [ebx+4], ecx
    popfd
    pop ebx
    ret 16


//------------------------------------------------------------------------------
ExInterlockedAddLargeStatistic:             // ecx = address, edx = summand
    pushfd
    cli
    add [ecx], edx
    adc dword ptr [ecx+4], 0
    popfd
    ret


//==============================================================================
// Lists
//==============================================================================

ExfInterlockedInsertHeadList:               // ecx = list, edx = entry. Gives the entry that was first or 0
    pushfd
    cli
    push dword ptr [ecx]
    call :InsertHead
    jmp :ListResult


//------------------------------------------------------------------------------
ExfInterlockedInsertTailList:               // ecx = list, edx = entry. Gives the entry that was last or 0
    pushfd
    cli
    push dword ptr [ecx+4]
    call :InsertTail

ListResult:
    pop eax
    popfd
    cmp eax, ecx
    jne :ListResult.end

    xor eax, eax

    ListResult.end:
        ret


//------------------------------------------------------------------------------
ExfInterlockedRemoveHeadList:               // ecx = list. Gives the entry or 0
    pushfd
    cli
    mov eax, [ecx]
    cmp eax, ecx
    je :ExfInterlockedRemoveHeadList.none

    mov edx, [eax]
    mov [ecx], edx
    mov [edx+4], ecx
    popfd
    ret

    ExfInterlockedRemoveHeadList.none:
        xor eax, eax
        popfd
        ret


//------------------------------------------------------------------------------
// Lists with one pointer: first entry, number of entries, changes
//------------------------------------------------------------------------------
InterlockedPushEntrySList:                  // ecx = list, edx = entry. Gives the entry that was first
    pushfd
    cli
    mov eax, [ecx]
    mov [edx], eax
    mov [ecx], edx
    add dword ptr [ecx+4], $00010001
    popfd
    ret


//------------------------------------------------------------------------------
InterlockedPopEntrySList:                   // ecx = list. Gives the entry or 0
    pushfd
    cli
    mov eax, [ecx]
    test eax, eax
    je :InterlockedPopEntrySList.end

    mov edx, [eax]
    mov [ecx], edx
    dec word ptr [ecx+4]
    inc word ptr [ecx+6]

    InterlockedPopEntrySList.end:
        popfd
        ret


//------------------------------------------------------------------------------
InterlockedFlushSList:                      // ecx = list. Gives the first of all its entries or 0
    pushfd
    cli
    xor eax, eax
    mov [ecx+4], ax
    xchg eax, [ecx]
    popfd
    ret


//==============================================================================
// Memory
//==============================================================================

RtlZeroMemory:                              // Address, Size
    push edi
    mov edi, [esp+8]
    mov ecx, [esp+12]
    xor eax, eax
    mov edx, ecx
    shr ecx, 2
    rep stosd
    mov ecx, edx
    and ecx, 3
    rep stosb
    pop edi
    ret 8


//------------------------------------------------------------------------------
RtlFillMemory:                              // Address, Size, Byte
    push edi
    mov edx, [esp+12]
    movzx eax, byte ptr [esp+16]
    mov edi, [esp+8]
    imul eax, eax, $01010101
    mov ecx, edx
    shr ecx, 2
    rep stosd
    mov ecx, edx
    and ecx, 3
    rep stosb
    pop edi
    ret 12


//------------------------------------------------------------------------------
RtlFillMemoryUlong:                         // Address, Size, Word
    mov ecx, [esp+8]
    mov edx, edi                            // edx keeps edi
    mov eax, [esp+12]
    shr ecx, 2
    mov edi, [esp+4]
    rep stosd
    mov edi, edx
    ret 12


//------------------------------------------------------------------------------
RtlMoveMemory:                              // To, From, Size: the two may overlap
    push edi
    push esi
    mov ecx, [esp+20]
    mov esi, [esp+16]
    mov edi, [esp+12]
    mov eax, edi
    sub eax, esi
    cmp eax, ecx
    jb :RtlMoveMemory.down

    mov edx, ecx
    shr ecx, 2
    rep movsd
    mov ecx, edx
    and ecx, 3
    rep movsb
    pop esi
    pop edi
    ret 12

    RtlMoveMemory.down:                     // from the end
        lea esi, [esi+ecx-1]
        lea edi, [edi+ecx-1]
        std
        rep movsb
        cld
        pop esi
        pop edi
        ret 12


//------------------------------------------------------------------------------
RtlCompareMemory:                           // Address, Address, Size. Gives the number of bytes that are the same
    push edi
    push esi
    mov eax, [esp+20]
    mov edi, [esp+16]
    mov esi, [esp+12]
    mov ecx, eax
    cmp eax, eax
    repe cmpsb
    je :RtlCompareMemory.end

    sub eax, ecx
    dec eax

    RtlCompareMemory.end:
        pop esi
        pop edi
        ret 12


//------------------------------------------------------------------------------
RtlCompareMemoryUlong:                      // Address, Size, Word. Gives the number of bytes that have it
    mov ecx, [esp+8]
    mov edx, edi                            // edx keeps edi
    mov eax, [esp+12]
    shr ecx, 2
    mov edi, [esp+4]
    cmp eax, eax
    repe scasd
    je :RtlCompareMemoryUlong.end

    sub edi, 4

    RtlCompareMemoryUlong.end:
        mov eax, edi
        mov edi, edx
        sub eax, [esp+4]
        ret 12


//==============================================================================
// Strings: length and room in bytes (halfwords), address
//==============================================================================

RtlInitAnsiString:                          // String, Text or 0
    mov edx, [esp+8]
    xor eax, eax                            // eax = size with the 0 at the end
    test edx, edx
    je :RtlInitAnsiString.store

    RtlInitAnsiString.next:
        inc eax
        cmp byte ptr [edx+eax-1], 0
        jne :RtlInitAnsiString.next

    RtlInitAnsiString.store:
        mov ecx, [esp+4]
        mov [ecx+4], edx
        mov [ecx+2], ax
        sub eax, 1
        adc eax, 0                          // without a text both sizes are 0
        mov [ecx], ax
        ret 8


//------------------------------------------------------------------------------
RtlInitUnicodeString:                       // String, Text or 0
    mov edx, [esp+8]
    xor eax, eax                            // eax = characters with the 0 at the end
    xor ecx, ecx                            // ecx = characters
    test edx, edx
    je :RtlInitUnicodeString.store

    RtlInitUnicodeString.next:
        mov ecx, eax
        inc eax
        cmp word ptr [edx+ecx*2], 0
        jne :RtlInitUnicodeString.next

    RtlInitUnicodeString.store:
        push ebx
        mov ebx, [esp+8]
        add eax, eax
        add ecx, ecx
        mov [ebx], cx
        mov [ebx+2], ax
        mov [ebx+4], edx
        pop ebx
        ret 8


//------------------------------------------------------------------------------
RtlEqualString:                             // String, String, 1: small and large letters are the same
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    call :RtlCompareString
    cmp eax, 1
    sbb eax, eax
    neg eax
    ret 12


//------------------------------------------------------------------------------
RtlCompareString:                           // String, String, 1: small and large letters are the same. Gives the difference
    push ebx
    push edi
    push esi
    push ebp
    mov eax, [esp+20]
    mov ecx, [esp+24]
    mov esi, [eax+4]
    mov edi, [ecx+4]
    movzx ebx, word ptr [eax]
    movzx ebp, word ptr [ecx]
    push ebx
    sub [esp], ebp                          // the longer one is larger if all else is the same
    cmp ebx, ebp
    jbe :RtlCompareString.next

    mov ebx, ebp

    RtlCompareString.next:
        dec ebx
        js :RtlCompareString.end

        movzx eax, byte ptr [esi]
        movzx ecx, byte ptr [edi]
        inc esi
        inc edi
        cmp eax, ecx
        je :RtlCompareString.next
        cmp byte ptr [esp+32], 0
        je :RtlCompareString.differ

        push ecx
        push eax
        call :RtlUpperChar
        mov ebp, eax
        call :RtlUpperChar
        mov ecx, eax
        mov eax, ebp
        movzx eax, al
        movzx ecx, cl
        cmp eax, ecx
        je :RtlCompareString.next

    RtlCompareString.differ:
        sub eax, ecx
        mov [esp], eax

    RtlCompareString.end:
        pop eax
        pop ebp
        pop esi
        pop edi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
RtlUpperChar:                               // Character
    mov eax, [esp+4]
    cmp al, $61
    jb :RtlUpperChar.end
    cmp al, $7a
    jbe :RtlUpperChar.change
    cmp al, $e0                             // letters with accents, but not the division sign and ss
    jb :RtlUpperChar.end
    cmp al, $f7
    je :RtlUpperChar.end
    cmp al, $ff
    je :RtlUpperChar.end

    RtlUpperChar.change:
        sub al, $20

    RtlUpperChar.end:
        ret 4


//------------------------------------------------------------------------------
RtlLowerChar:                               // Character
    mov eax, [esp+4]
    cmp al, $41
    jb :RtlLowerChar.end
    cmp al, $5a
    jbe :RtlLowerChar.change
    cmp al, $c0
    jb :RtlLowerChar.end
    cmp al, $de
    ja :RtlLowerChar.end
    cmp al, $d7
    je :RtlLowerChar.end

    RtlLowerChar.change:
        add al, $20

    RtlLowerChar.end:
        ret 4


//==============================================================================
// Numbers
//==============================================================================

RtlUlongByteSwap:                           // ecx
    mov eax, ecx
    bswap eax
    ret


//------------------------------------------------------------------------------
RtlUshortByteSwap:                          // cx
    movzx eax, cx
    xchg al, ah
    ret


//------------------------------------------------------------------------------
RtlExtendedIntegerMultiply:                 // Number (8), factor with a sign. Gives edx:eax
    push ebx
    mov ecx, [esp+16]
    mov eax, [esp+12]
    imul eax, ecx
    mov ebx, eax
    mov eax, ecx
    cdq
    imul edx, [esp+8]
    add ebx, edx
    mov eax, [esp+8]
    mul ecx
    add edx, ebx
    pop ebx
    ret 12


//------------------------------------------------------------------------------
RtlExtendedLargeIntegerDivide:              // Number (8), divisor, address for the rest or 0. Gives edx:eax
    push ebx
    mov ecx, [esp+16]
    mov eax, [esp+12]
    xor edx, edx
    div ecx
    mov ebx, eax
    mov eax, [esp+8]
    div ecx
    mov ecx, [esp+20]
    test ecx, ecx
    je :RtlExtendedLargeIntegerDivide.end

    mov [ecx], edx

    RtlExtendedLargeIntegerDivide.end:
        mov edx, ebx
        pop ebx
        ret 16


//==============================================================================
// Errors: the kernel's codes, and the numbers that programs get for them
//==============================================================================

RtlNtStatusToDosError:                      // Status
    mov eax, [esp+4]
    mov ecx, :StatusTable

    RtlNtStatusToDosError.next:
        cmp eax, [ecx]
        je :RtlNtStatusToDosError.found

        add ecx, 8
        cmp ecx, :StatusTable.end
        jne :RtlNtStatusToDosError.next

    mov ecx, eax
    shr ecx, 16
    cmp ecx, $8007                          // such a number already
    je :RtlNtStatusToDosError.low
    cmp ecx, $c007
    je :RtlNtStatusToDosError.low

    mov eax, 317                            // no text for it
    ret 4

    RtlNtStatusToDosError.low:
        movzx eax, ax
        ret 4

    RtlNtStatusToDosError.found:
        mov eax, [ecx+4]
        ret 4


memalign quad

StatusTable:
    .word $00000000, 0
    .word $00000102, 258                    // time is over
    .word $00000103, 997                    // pending
    .word $00000080, 128                    // abandoned
    .word $80000005, 234                    // more data
    .word $80000006, 18                     // no more files
    .word $c0000001, 31
    .word $c0000002, 1
    .word $c0000005, 998
    .word $c0000008, 6                      // handle
    .word $c000000d, 87                     // parameter
    .word $c000000e, 2
    .word $c000000f, 2
    .word $c0000010, 1
    .word $c0000011, 38                     // end of file
    .word $c0000013, 21
    .word $c0000017, 8                      // memory
    .word $c0000018, 487                    // address
    .word $c000001a, 487
    .word $c0000022, 5
    .word $c0000023, 122
    .word $c0000024, 6
    .word $c000002d, 487
    .word $c0000033, 123
    .word $c0000034, 2
    .word $c0000035, 183
    .word $c000003a, 3
    .word $c0000043, 32
    .word $c0000045, 87
    .word $c0000046, 288                    // not the owner
    .word $c0000047, 298                    // too many releases
    .word $c000004a, 156
    .word $c000004b, 5
    .word $c000007f, 112
    .word $c000009a, 1450
    .word $c000009f, 487
    .word $c00000a0, 487
    .word $c00000ba, 5
    .word $c00000bb, 50
    .word $c0000101, 145
    .word $c0000120, 995
StatusTable.end:
