/*******************************************************************************
 Kernel - text: strings with 16 bit letters, numbers as text, formats

 A string is: length and room in bytes, address of the text. The first 256 letters with 16
 bits are those with 8; others become a question mark there.
 ******************************************************************************/

processor x86


//==============================================================================
// From one kind of letters to the other
//==============================================================================

RtlAnsiStringToUnicodeString:               // String for it, String, 1: allocate room. Gives the status
    push ebx
    push esi
    push edi
    mov edi, [esp+16]
    mov esi, [esp+20]
    movzx ebx, word ptr [esi]
    lea eax, [ebx*2+2]
    mov edx, $c00000f0                      // too long for a string
    cmp eax, $ffff
    ja :RtlAnsiStringToUnicodeString.end
    cmp byte ptr [esp+24], 0
    je :RtlAnsiStringToUnicodeString.room

    mov [edi+2], ax
    push eax
    call :ExAllocatePool
    mov edx, $c0000017
    mov [edi+4], eax
    test eax, eax
    je :RtlAnsiStringToUnicodeString.end

    lea eax, [ebx*2+2]

    RtlAnsiStringToUnicodeString.room:
        mov edx, $80000005
        cmp ax, [edi+2]
        ja :RtlAnsiStringToUnicodeString.end

        lea eax, [ebx+ebx]
        mov [edi], ax
        mov esi, [esi+4]
        mov edi, [edi+4]
        xor eax, eax
        test ebx, ebx
        je :RtlAnsiStringToUnicodeString.last

    RtlAnsiStringToUnicodeString.letter:
        lodsb
        stosw
        dec ebx
        jne :RtlAnsiStringToUnicodeString.letter

    RtlAnsiStringToUnicodeString.last:
        mov word ptr [edi], 0
        xor edx, edx

    RtlAnsiStringToUnicodeString.end:
        mov eax, edx
        pop edi
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
RtlMultiByteToUnicodeN:                     // address, room in bytes, address for the bytes or 0, Text, Size
    push esi
    push edi
    mov edi, [esp+12]
    mov ecx, [esp+16]
    shr ecx, 1
    mov esi, [esp+24]
    cmp ecx, [esp+28]
    jbe :RtlMultiByteToUnicodeN.size

    mov ecx, [esp+28]

    RtlMultiByteToUnicodeN.size:
        mov edx, [esp+20]
        test edx, edx
        je :RtlMultiByteToUnicodeN.start

        lea eax, [ecx+ecx]
        mov [edx], eax

    RtlMultiByteToUnicodeN.start:
        xor eax, eax
        test ecx, ecx
        je :RtlMultiByteToUnicodeN.end

    RtlMultiByteToUnicodeN.letter:
        lodsb
        stosw
        dec ecx
        jne :RtlMultiByteToUnicodeN.letter

    RtlMultiByteToUnicodeN.end:
        xor eax, eax
        pop edi
        pop esi
        ret 20


//------------------------------------------------------------------------------
RtlMultiByteToUnicodeSize:                  // address for the bytes, Text, Size
    mov ecx, [esp+4]
    mov eax, [esp+12]
    add eax, eax
    mov [ecx], eax
    xor eax, eax
    ret 12


//------------------------------------------------------------------------------
RtlUpcaseUnicodeToMultiByteN:               // address, room, address for the bytes or 0, Text, Size
    mov eax, 1
    jmp :NarrowText


//------------------------------------------------------------------------------
RtlUnicodeToMultiByteN:                     // address, room, address for the bytes or 0, Text, Size
    xor eax, eax


//------------------------------------------------------------------------------
NarrowText:                                 // eax = 1: large letters
    push ebx
    push esi
    push edi
    mov ebx, eax
    mov edi, [esp+16]
    mov ecx, [esp+20]
    mov esi, [esp+28]
    mov eax, [esp+32]
    shr eax, 1
    cmp ecx, eax
    jbe :NarrowText.size

    mov ecx, eax

    NarrowText.size:
        mov edx, [esp+24]
        test edx, edx
        je :NarrowText.start

        mov [edx], ecx

    NarrowText.start:
        test ecx, ecx
        je :NarrowText.end

    NarrowText.letter:
        movzx eax, word ptr [esi]
        add esi, 2
        test ebx, ebx
        je :NarrowText.fits

        push ecx
        push eax
        call :RtlUpcaseUnicodeChar
        pop ecx

    NarrowText.fits:
        cmp eax, $ff
        jbe :NarrowText.put

        mov eax, $3f                        // ?

    NarrowText.put:
        stosb
        dec ecx
        jne :NarrowText.letter

    NarrowText.end:
        xor eax, eax
        pop edi
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
RtlUnicodeToMultiByteSize:                  // address for the bytes, Text, Size
    mov ecx, [esp+4]
    mov eax, [esp+12]
    shr eax, 1
    mov [ecx], eax
    xor eax, eax
    ret 12


//==============================================================================
// Copies
//==============================================================================

RtlCopyUnicodeString:                       // String for it, String or 0
    push 2
    jmp :CopyText


//------------------------------------------------------------------------------
RtlCopyString:                              // String for it, String or 0
    push 0


//------------------------------------------------------------------------------
CopyText:                                   // On the stack, in front of the return address: room that the end needs
    pop edx
    push esi
    push edi
    mov edi, [esp+12]
    mov esi, [esp+16]
    mov word ptr [edi], 0
    test esi, esi
    je :CopyText.end

    movzx ecx, word ptr [esi]
    movzx eax, word ptr [edi+2]
    cmp ecx, eax
    jbe :CopyText.copy

    mov ecx, eax

    CopyText.copy:
        mov [edi], cx
        mov esi, [esi+4]
        mov edi, [edi+4]
        add edx, ecx
        rep movsb
        mov ecx, [esp+12]
        movzx ecx, word ptr [ecx]
        cmp edx, ecx                        // only 16 bit letters get an end, if there is room
        je :CopyText.end
        cmp edx, eax
        ja :CopyText.end

        mov word ptr [edi], 0

    CopyText.end:
        pop edi
        pop esi
        ret 8


//------------------------------------------------------------------------------
RtlAppendUnicodeToString:                   // String, Text or 0. Gives the status
    sub esp, 8
    mov eax, esp
    push dword ptr [esp+16]
    push eax
    call :RtlInitUnicodeString
    mov eax, esp
    push eax
    push dword ptr [esp+16]
    call :RtlAppendUnicodeStringToString
    add esp, 8
    ret 8


//------------------------------------------------------------------------------
RtlAppendUnicodeStringToString:             // String, String behind it. Gives the status
    mov edx, 2
    jmp :AppendText


//------------------------------------------------------------------------------
RtlAppendStringToString:                    // String, String behind it. Gives the status
    xor edx, edx


//------------------------------------------------------------------------------
AppendText:                                 // edx = room for an end
    push ebx
    push esi
    push edi
    mov ebx, [esp+16]
    mov esi, [esp+20]
    movzx ecx, word ptr [esi]
    movzx edi, word ptr [ebx]
    lea eax, [edi+ecx]
    add edx, eax                            // edx = with its end
    movzx ebx, word ptr [ebx+2]             // ebx = room
    cmp eax, ebx
    mov eax, $c0000023
    ja :AppendText.end

    push ecx
    mov eax, [esp+20]
    mov esi, [esi+4]
    add edi, [eax+4]
    rep movsb
    pop ecx
    add [eax], cx
    movzx ecx, word ptr [eax]
    xor eax, eax
    cmp edx, ecx
    je :AppendText.end
    cmp edx, ebx
    ja :AppendText.end

    mov [edi], ax

    AppendText.end:
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
RtlCreateUnicodeString:                     // String for it, Text. Gives 1, or 0 without memory
    push ebx
    push esi
    push edi
    mov ebx, [esp+16]
    push dword ptr [esp+20]
    push ebx
    call :RtlInitUnicodeString
    mov esi, [ebx+4]
    movzx edi, word ptr [ebx+2]
    push edi
    call :ExAllocatePool
    test eax, eax
    je :RtlCreateUnicodeString.end

    mov [ebx+4], eax
    mov ecx, edi
    mov edi, eax
    rep movsb
    mov eax, 1

    RtlCreateUnicodeString.end:
        pop edi
        pop esi
        pop ebx
        ret 8


//==============================================================================
// Small and large letters
//==============================================================================

RtlDowncaseUnicodeChar:                     // Letter
    movzx eax, word ptr [esp+4]
    cmp eax, $0178
    je :RtlDowncaseUnicodeChar.wide
    cmp eax, $ff
    ja :RtlDowncaseUnicodeChar.end

    push eax
    call :RtlLowerChar
    movzx eax, al

    RtlDowncaseUnicodeChar.end:
        ret 4

    RtlDowncaseUnicodeChar.wide:
        mov eax, $ff
        ret 4


//------------------------------------------------------------------------------
RtlDowncaseUnicodeString:                   // String for it, String, 1: allocate room. Gives the status
    mov eax, :RtlDowncaseUnicodeChar
    jmp :ChangeLetters


//------------------------------------------------------------------------------
RtlUpcaseUnicodeString:                     // String for it, String, 1: allocate room. Gives the status
    mov eax, :RtlUpcaseUnicodeChar


//------------------------------------------------------------------------------
ChangeLetters:                              // eax = function for a letter
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, eax
    mov edi, [esp+20]
    mov esi, [esp+24]
    movzx ebx, word ptr [esi]
    cmp byte ptr [esp+28], 0
    je :ChangeLetters.room

    mov [edi+2], bx
    push ebx
    call :ExAllocatePool
    mov [edi+4], eax
    test eax, eax
    mov eax, $c0000017
    je :ChangeLetters.end

    ChangeLetters.room:
        mov eax, $80000005
        cmp bx, [edi+2]
        ja :ChangeLetters.end

        mov [edi], bx
        mov esi, [esi+4]
        mov edi, [edi+4]
        shr ebx, 1
        je :ChangeLetters.good

    ChangeLetters.letter:
        movzx eax, word ptr [esi]
        add esi, 2
        push eax
        call ebp
        stosw
        dec ebx
        jne :ChangeLetters.letter

    ChangeLetters.good:
        xor eax, eax

    ChangeLetters.end:
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
RtlUpperString:                             // String for it, String: as much as there is room for
    push ebx
    push esi
    push edi
    mov edi, [esp+16]
    mov esi, [esp+20]
    movzx ebx, word ptr [esi]
    cmp bx, [edi+2]
    jbe :RtlUpperString.size

    movzx ebx, word ptr [edi+2]

    RtlUpperString.size:
        mov [edi], bx
        mov esi, [esi+4]
        mov edi, [edi+4]

    RtlUpperString.next:
        dec ebx
        js :RtlUpperString.end

        lodsb
        push eax
        call :RtlUpperChar
        stosb
        jmp :RtlUpperString.next

    RtlUpperString.end:
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
RtlEqualUnicodeString:                      // String, String, 1: small and large letters are the same
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    call :RtlCompareUnicodeString
    cmp eax, 1
    sbb eax, eax
    neg eax
    ret 12


//------------------------------------------------------------------------------
RtlCompareUnicodeString:                    // String, String, 1: small and large letters are the same. Gives the difference
    push ebx
    push esi
    push edi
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
    jbe :RtlCompareUnicodeString.start

    mov ebx, ebp

    RtlCompareUnicodeString.start:
        shr ebx, 1

    RtlCompareUnicodeString.next:
        dec ebx
        js :RtlCompareUnicodeString.end

        movzx eax, word ptr [esi]
        movzx ecx, word ptr [edi]
        add esi, 2
        add edi, 2
        cmp eax, ecx
        je :RtlCompareUnicodeString.next
        cmp byte ptr [esp+32], 0
        je :RtlCompareUnicodeString.differ

        push ecx
        push eax
        call :RtlUpcaseUnicodeChar
        mov ebp, eax
        call :RtlUpcaseUnicodeChar
        mov ecx, eax
        mov eax, ebp
        cmp eax, ecx
        je :RtlCompareUnicodeString.next

    RtlCompareUnicodeString.differ:
        sub eax, ecx
        mov [esp], eax

    RtlCompareUnicodeString.end:
        pop eax
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 12


//==============================================================================
// Numbers
//==============================================================================

//------------------------------------------------------------------------------
GoodBase:                                   // eax = base. Gives 10 for 0, and the carry flag if it is not one
    test eax, eax
    jne :GoodBase.given

    mov eax, 10

    GoodBase.given:
        cmp eax, 2
        je :GoodBase.end
        cmp eax, 8
        je :GoodBase.end
        cmp eax, 10
        je :GoodBase.end
        cmp eax, 16
        je :GoodBase.end

        stc
        ret

    GoodBase.end:
        clc
        ret


//------------------------------------------------------------------------------
// Digits of a number from the end of a buffer to its start, at least one
//------------------------------------------------------------------------------
PutDigits:                                  // edx:eax = number, ecx = base, edi = end. Gives edi = first digit. Changes eax, edx
    push ebx
    push esi
    mov ebx, edx

    PutDigits.next:
        mov esi, eax
        mov eax, ebx
        xor edx, edx
        div ecx
        mov ebx, eax
        mov eax, esi
        div ecx
        add dl, $30
        cmp dl, $39
        jbe :PutDigits.put

        add dl, 7                           // A to F

    PutDigits.put:
        dec edi
        mov [edi], dl
        mov edx, eax
        or edx, ebx
        jne :PutDigits.next

    pop esi
    pop ebx
    ret


//------------------------------------------------------------------------------
RtlIntegerToChar:                           // Number, Base, room (below 0: exactly so many digits), address. Gives the status
    push ebx
    push esi
    push edi
    sub esp, 36
    mov eax, [esp+56]
    call :GoodBase
    mov ebx, $c000000d
    jc :RtlIntegerToChar.end

    mov ecx, eax
    lea edi, [esp+36]
    mov eax, [esp+52]
    xor edx, edx
    call :PutDigits
    mov esi, edi
    lea ecx, [esp+36]
    sub ecx, esi                            // ecx = digits
    mov edx, [esp+60]
    mov edi, [esp+64]
    mov ebx, $80000005
    test edx, edx
    jns :RtlIntegerToChar.room

    neg edx
    cmp ecx, edx
    ja :RtlIntegerToChar.end

    mov al, $30
    sub edx, ecx
    xchg ecx, edx
    rep stosb
    mov ecx, edx
    rep movsb
    xor ebx, ebx
    jmp :RtlIntegerToChar.end

    RtlIntegerToChar.room:
        cmp ecx, edx
        ja :RtlIntegerToChar.end

        xor ebx, ebx
        cmp ecx, edx
        rep movsb                           // it keeps the flags
        je :RtlIntegerToChar.end

        mov byte ptr [edi], 0

    RtlIntegerToChar.end:
        mov eax, ebx
        add esp, 36
        pop edi
        pop esi
        pop ebx
        ret 16


//------------------------------------------------------------------------------
RtlIntegerToUnicodeString:                  // Number, Base, String for it. Gives the status
    sub esp, 44                             // string, digits (36)
    lea eax, [esp+8]
    push eax
    push 36
    push dword ptr [esp+60]
    push dword ptr [esp+60]
    call :RtlIntegerToChar
    test eax, eax
    js :RtlIntegerToUnicodeString.end

    lea eax, [esp+8]
    mov ecx, esp
    push eax
    push ecx
    call :RtlInitAnsiString
    mov ecx, esp
    push 0
    push ecx
    push dword ptr [esp+64]
    call :RtlAnsiStringToUnicodeString

    RtlIntegerToUnicodeString.end:
        add esp, 44
        ret 12


//------------------------------------------------------------------------------
RtlCharToInteger:                           // Text up to a 0, Base, address for the number. Gives the status
    mov edx, 1
    or ecx, $ffffffff
    mov eax, [esp+4]
    jmp :ReadNumber


//------------------------------------------------------------------------------
RtlUnicodeStringToInteger:                  // String, Base, address for the number. Gives the status
    mov eax, [esp+4]
    movzx ecx, word ptr [eax]
    shr ecx, 1
    mov eax, [eax+4]
    mov edx, 2


//------------------------------------------------------------------------------
// Spaces, a sign, 0x 0o or 0b if the base is 0, then digits
//------------------------------------------------------------------------------
ReadNumber:                                 // eax = text, ecx = letters, edx = bytes of each
    push ebx
    push esi
    push edi
    push ebp
    push edx                                // [esp+4] = bytes of a letter, [esp] = 1: below 0
    push 0
    mov esi, eax
    mov edi, ecx

    ReadNumber.space:
        call :ReadNumber.letter
        je :ReadNumber.kind
        cmp eax, $20
        jbe :ReadNumber.space

        cmp eax, $2b
        je :ReadNumber.sign
        cmp eax, $2d
        jne :ReadNumber.kind

        mov dword ptr [esp], 1

    ReadNumber.sign:
        call :ReadNumber.letter

    ReadNumber.kind:
        mov ebp, [esp+32]                   // ebp = base
        test ebp, ebp
        jne :ReadNumber.check

        mov ebp, 10
        cmp eax, $30
        jne :ReadNumber.check

        call :ReadNumber.letter
        mov ebp, 16
        cmp eax, $78
        je :ReadNumber.first

        mov ebp, 8
        cmp eax, $6f
        je :ReadNumber.first

        mov ebp, 2
        cmp eax, $62
        je :ReadNumber.first

        mov ebp, 10
        jmp :ReadNumber.check

    ReadNumber.first:
        call :ReadNumber.letter

    ReadNumber.check:
        mov ecx, eax                        // ecx = letter
        mov eax, ebp
        call :GoodBase
        mov ebx, 0                          // ebx = number
        mov eax, $c000000d
        jc :ReadNumber.end

    ReadNumber.digit:
        lea eax, [ecx-$30]
        cmp eax, 9
        jbe :ReadNumber.value

        mov eax, ecx
        call :LargeLetter
        sub eax, $37
        cmp eax, 10
        jb :ReadNumber.done

    ReadNumber.value:
        cmp eax, ebp
        jae :ReadNumber.done

        imul ebx, ebp
        add ebx, eax
        call :ReadNumber.letter
        mov ecx, eax
        jmp :ReadNumber.digit

    ReadNumber.done:
        cmp dword ptr [esp], 0
        je :ReadNumber.store

        neg ebx

    ReadNumber.store:
        mov ecx, [esp+36]
        mov [ecx], ebx
        xor eax, eax

    ReadNumber.end:
        add esp, 8
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 12

    ReadNumber.letter:                      // eax = the next one. At the end 0 with the zero flag
        xor eax, eax
        test edi, edi
        je :ReadNumber.last

        dec edi
        mov al, [esi]
        cmp dword ptr [esp+8], 1
        je :ReadNumber.byte

        mov ax, [esi]

    ReadNumber.byte:
        add esi, [esp+8]
        test eax, eax

    ReadNumber.last:
        ret


//------------------------------------------------------------------------------
RtlExtendedMagicDivide:                     // Number (8), factor (8), shift. Gives edx:eax = number * factor >> 64 >> shift
    push ebx
    push esi
    push edi
    push ebp
    mov esi, [esp+20]
    mov edi, [esp+24]
    mov ebp, edi                            // the sign
    test edi, edi
    jns :RtlExtendedMagicDivide.positive

    neg esi
    adc edi, 0
    neg edi

    RtlExtendedMagicDivide.positive:
        mov eax, esi
        mul dword ptr [esp+28]
        mov ebx, edx
        mov eax, edi
        mul dword ptr [esp+28]
        xor ecx, ecx
        add ebx, eax
        adc ecx, edx                        // ecx:ebx = middle
        mov eax, esi
        mul dword ptr [esp+32]
        add ebx, eax
        adc ecx, edx
        mov ebx, 0
        adc ebx, 0
        mov eax, edi
        mul dword ptr [esp+32]
        add eax, ecx
        adc edx, ebx
        mov cl, [esp+36]
        test cl, 32
        je :RtlExtendedMagicDivide.shift

        mov eax, edx
        xor edx, edx

    RtlExtendedMagicDivide.shift:
        shrd eax, edx, cl
        shr edx, cl
        test ebp, ebp
        jns :RtlExtendedMagicDivide.end

        neg eax
        adc edx, 0
        neg edx

    RtlExtendedMagicDivide.end:
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
RtlMapGenericMask:                          // address of the access, address of what read, write, execute and all stand for
    push ebx
    mov ecx, [esp+8]
    mov edx, [esp+12]
    mov eax, [ecx]
    push eax
    and eax, $0fffffff
    xor ebx, ebx

    RtlMapGenericMask.next:                 // from the highest bit on
        shl dword ptr [esp], 1
        jnc :RtlMapGenericMask.other

        or eax, [edx+ebx*4]

    RtlMapGenericMask.other:
        inc ebx
        cmp ebx, 4
        jne :RtlMapGenericMask.next

    mov [ecx], eax
    pop eax
    pop ebx
    ret 8


//==============================================================================
// Formats, as in C: %[flags][width][.precision][size]kind. Without numbers with a point.
//==============================================================================

define Form.Left             1               // flags
define Form.Plus             2
define Form.Space            4
define Form.Mark             8
define Form.Zeros            $10
define Form.Wide             $20             // sizes: 16 bit letters
define Form.Long             $40             //   8 bytes
define Form.Short            $80             //   2 bytes

define Print.Width          -$04            // from ebp
define Print.Most           -$08            // precision or -1
define Print.Room           -$0c            // letters that still fit
define Print.Count          -$10            // letters in all
define Print.Values         -$14
define Print.Sign           -$18            // up to three letters in front, and their number
define Print.SignLength     -$1c
define Print.Zeros          -$20
define Print.End            -$40            // end of 32 bytes for digits
define Print.Bytes          $60


//------------------------------------------------------------------------------
RtlSprintf:                                 // address, Format, values. Gives the length
    lea eax, [esp+12]
    push eax
    push dword ptr [esp+12]
    push $7fffffff
    push dword ptr [esp+16]
    call :RtlVsnprintf
    add esp, 16
    ret


//------------------------------------------------------------------------------
RtlSnprintf:                                // address, room, Format, values. Gives the length, or -1 if that is more
    lea eax, [esp+16]
    push eax
    push dword ptr [esp+16]
    push dword ptr [esp+16]
    push dword ptr [esp+16]
    call :RtlVsnprintf
    add esp, 16
    ret


//------------------------------------------------------------------------------
RtlVsprintf:                                // address, Format, address of the values. Gives the length
    push dword ptr [esp+12]
    push dword ptr [esp+12]
    push $7fffffff
    push dword ptr [esp+16]
    call :RtlVsnprintf
    add esp, 16
    ret


//------------------------------------------------------------------------------
RtlVsnprintf:                               // address, room, Format, address of the values. Gives the length, or -1
    push ebp
    mov ebp, esp
    sub esp, :Print.Bytes
    push ebx
    push esi
    push edi
    mov edi, [ebp+8]
    mov eax, [ebp+12]
    mov [ebp+:Print.Room], eax
    mov dword ptr [ebp+:Print.Count], 0
    mov esi, [ebp+16]
    mov eax, [ebp+20]
    mov [ebp+:Print.Values], eax

    RtlVsnprintf.next:
        movzx eax, byte ptr [esi]
        inc esi
        test eax, eax
        je :RtlVsnprintf.finish
        cmp eax, $25
        je :RtlVsnprintf.format

    RtlVsnprintf.plain:
        call :PrintLetter
        jmp :RtlVsnprintf.next

    RtlVsnprintf.format:
        xor ebx, ebx                        // ebx = flags
        mov [ebp+:Print.Width], ebx
        mov [ebp+:Print.SignLength], ebx
        mov [ebp+:Print.Zeros], ebx
        mov dword ptr [ebp+:Print.Most], $ffffffff

    RtlVsnprintf.flag:
        movzx eax, byte ptr [esi]
        inc esi
        mov ecx, :Form.Left
        cmp al, $2d
        je :RtlVsnprintf.flagged

        mov ecx, :Form.Plus
        cmp al, $2b
        je :RtlVsnprintf.flagged

        mov ecx, :Form.Space
        cmp al, $20
        je :RtlVsnprintf.flagged

        mov ecx, :Form.Mark
        cmp al, $23
        je :RtlVsnprintf.flagged

        mov ecx, :Form.Zeros
        cmp al, $30
        jne :RtlVsnprintf.width

    RtlVsnprintf.flagged:
        or ebx, ecx
        jmp :RtlVsnprintf.flag

    RtlVsnprintf.width:
        call :PrintAmount
        test ecx, ecx
        jns :RtlVsnprintf.wide

        or ebx, :Form.Left                   // from a value below 0
        neg ecx

    RtlVsnprintf.wide:
        mov [ebp+:Print.Width], ecx
        cmp al, $2e
        jne :RtlVsnprintf.size

        movzx eax, byte ptr [esi]
        inc esi
        call :PrintAmount
        mov [ebp+:Print.Most], ecx

    RtlVsnprintf.size:
        cmp al, $68                         // h
        je :RtlVsnprintf.short
        cmp al, $6c                         // l
        je :RtlVsnprintf.long
        cmp al, $77                         // w
        je :RtlVsnprintf.letters
        cmp al, $4c                         // L
        je :RtlVsnprintf.eight
        cmp al, $49                         // I64
        jne :RtlVsnprintf.kind
        cmp word ptr [esi], $3436
        jne :RtlVsnprintf.kind

        add esi, 2

    RtlVsnprintf.eight:
        or ebx, :Form.Long
        jmp :RtlVsnprintf.sized

    RtlVsnprintf.long:
        cmp byte ptr [esi], $6c             // ll
        jne :RtlVsnprintf.letters

        inc esi
        jmp :RtlVsnprintf.eight

    RtlVsnprintf.short:
        or ebx, :Form.Short
        jmp :RtlVsnprintf.sized

    RtlVsnprintf.letters:
        or ebx, :Form.Wide

    RtlVsnprintf.sized:
        movzx eax, byte ptr [esi]
        inc esi
        jmp :RtlVsnprintf.size

    RtlVsnprintf.kind:
        mov edx, :PrintKinds

    RtlVsnprintf.look:
        movzx ecx, byte ptr [edx]
        test ecx, ecx
        je :RtlVsnprintf.other
        cmp ecx, eax
        je :RtlVsnprintf.known

        add edx, 8
        jmp :RtlVsnprintf.look

    RtlVsnprintf.other:                     // %% and what is not known: the letter itself
        test eax, eax
        jne :RtlVsnprintf.plain

    RtlVsnprintf.finish:
        mov eax, [ebp+:Print.Count]
        mov ecx, [ebp+12]
        cmp eax, ecx
        jae :RtlVsnprintf.full

        mov byte ptr [edi], 0
        jmp :RtlVsnprintf.end

    RtlVsnprintf.full:
        je :RtlVsnprintf.end

        or eax, $ffffffff

    RtlVsnprintf.end:
        pop edi
        pop esi
        pop ebx
        mov esp, ebp
        pop ebp
        ret

    RtlVsnprintf.known:
        push esi
        call dword ptr [edx+4]
        pop esi
        jmp :RtlVsnprintf.next


//------------------------------------------------------------------------------
PrintLetter:                                // al = letter. Changes eax
    inc dword ptr [ebp+:Print.Count]
    cmp dword ptr [ebp+:Print.Room], 0
    je :PrintLetter.end

    dec dword ptr [ebp+:Print.Room]
    mov [edi], al
    inc edi

    PrintLetter.end:
        ret


//------------------------------------------------------------------------------
PrintAmount:                                // al = letter, esi = the next. Gives ecx = number or that of a value, al = letter behind it
    xor ecx, ecx
    cmp al, $2a
    jne :PrintAmount.next

    call :PrintValue
    mov ecx, eax
    movzx eax, byte ptr [esi]
    inc esi
    ret

    PrintAmount.next:
        cmp al, $30
        jb :PrintAmount.end
        cmp al, $39
        ja :PrintAmount.end

        lea ecx, [ecx+ecx*4]
        lea ecx, [eax+ecx*2-$30]
        movzx eax, byte ptr [esi]
        inc esi
        jmp :PrintAmount.next

    PrintAmount.end:
        ret


//------------------------------------------------------------------------------
PrintValue:                                 // Gives the next value. Changes edx
    mov edx, [ebp+:Print.Values]
    add dword ptr [ebp+:Print.Values], 4
    mov eax, [edx]
    ret


//------------------------------------------------------------------------------
// Writes the letters in front, zeros, and the text, with spaces before or after them
//------------------------------------------------------------------------------
PrintField:                                 // esi = text, ecx = its length, edx = bytes of a letter. Changes all but edi and ebp
    push edx
    push ecx
    mov edx, [ebp+:Print.Width]
    sub edx, ecx
    sub edx, [ebp+:Print.SignLength]
    sub edx, [ebp+:Print.Zeros]
    jns :PrintField.pad

    xor edx, edx

    PrintField.pad:                         // edx = what is missing
        test ebx, :Form.Left
        jne :PrintField.sign
        test ebx, :Form.Zeros
        jne :PrintField.fill

        mov ecx, edx
        mov al, $20
        call :PrintField.repeat
        xor edx, edx
        jmp :PrintField.sign

    PrintField.fill:
        add [ebp+:Print.Zeros], edx
        xor edx, edx

    PrintField.sign:
        xor ecx, ecx

    PrintField.mark:
        cmp ecx, [ebp+:Print.SignLength]
        je :PrintField.zeros

        mov al, [ebp+ecx+:Print.Sign]
        call :PrintLetter
        inc ecx
        jmp :PrintField.mark

    PrintField.zeros:
        mov ecx, [ebp+:Print.Zeros]
        mov al, $30
        call :PrintField.repeat
        pop ecx

    PrintField.text:
        dec ecx
        js :PrintField.last

        movzx eax, byte ptr [esi]
        cmp dword ptr [esp], 1
        je :PrintField.put

        movzx eax, word ptr [esi]
        cmp eax, $ff
        jbe :PrintField.put

        mov al, $3f

    PrintField.put:
        call :PrintLetter
        add esi, [esp]
        jmp :PrintField.text

    PrintField.last:
        mov ecx, edx
        mov al, $20
        call :PrintField.repeat
        pop edx
        ret

    PrintField.repeat:                      // al = letter, ecx = how often
        push ebx
        mov bl, al

    PrintField.again:
        dec ecx
        js :PrintField.done

        mov al, bl
        call :PrintLetter
        jmp :PrintField.again

    PrintField.done:
        pop ebx
        ret


//------------------------------------------------------------------------------
// The kinds. eax = letter, ebx = flags
//------------------------------------------------------------------------------
PrintOne:                                  // c, C with 16 bits
    call :PrintValue
    movzx eax, al
    mov [ebp+:Print.End], eax
    lea esi, [ebp+:Print.End]
    mov ecx, 1
    mov edx, 1
    and ebx, $ffffffef
    jmp :PrintField


//------------------------------------------------------------------------------
PrintString:                                // s, S the other kind of letters
    cmp al, $53
    jne :PrintString.kind
    test ebx, :Form.Short
    jne :PrintString.kind

    or ebx, :Form.Wide

    PrintString.kind:
        call :PrintValue
        mov edx, 1
        test ebx, :Form.Wide
        je :PrintString.text

        inc edx

    PrintString.text:
        mov esi, eax
        test esi, esi
        jne :PrintString.length

        mov esi, :PrintNull
        mov edx, 1

    PrintString.length:
        xor ecx, ecx
        mov eax, esi

    PrintString.next:
        cmp ecx, [ebp+:Print.Most]
        je :PrintString.done
        cmp byte ptr [eax], 0
        jne :PrintString.more
        cmp edx, 1
        je :PrintString.done
        cmp byte ptr [eax+1], 0
        je :PrintString.done

    PrintString.more:
        inc ecx
        add eax, edx
        jmp :PrintString.next

    PrintString.done:
        and ebx, $ffffffef
        jmp :PrintField


//------------------------------------------------------------------------------
PrintCounted:                               // Z: address of a string
    call :PrintValue
    mov edx, 1
    test ebx, :Form.Wide
    je :PrintCounted.given

    inc edx

    PrintCounted.given:
        and ebx, $ffffffef
        test eax, eax
        je :PrintCounted.none

        mov esi, [eax+4]
        movzx ecx, word ptr [eax]
        cmp edx, 1
        je :PrintField

        shr ecx, 1
        jmp :PrintField

    PrintCounted.none:
        mov esi, :PrintNull
        mov ecx, 6
        mov edx, 1
        jmp :PrintField


//------------------------------------------------------------------------------
PrintLength:                                // n: address for the letters so far
    call :PrintValue
    mov ecx, [ebp+:Print.Count]
    mov [eax], ecx
    ret


//------------------------------------------------------------------------------
PrintSigned:                                // d, i
    call :PrintWord
    test ebx, :Form.Long
    jne :PrintSigned.sign
    test ebx, :Form.Short
    je :PrintSigned.word

    movsx eax, ax

    PrintSigned.word:
        cdq

    PrintSigned.sign:
        mov cl, $2d
        test edx, edx
        js :PrintSigned.minus

        mov cl, $2b
        test ebx, :Form.Plus
        jne :PrintSigned.put

        mov cl, $20
        test ebx, :Form.Space
        jne :PrintSigned.put

        mov ecx, 10
        jmp :PrintDigits

    PrintSigned.minus:
        neg eax
        adc edx, 0
        neg edx

    PrintSigned.put:
        mov [ebp+:Print.Sign], cl
        mov dword ptr [ebp+:Print.SignLength], 1
        mov ecx, 10
        jmp :PrintDigits


//------------------------------------------------------------------------------
PrintWord:                                // Gives edx:eax = the next value without a sign
    call :PrintValue
    xor edx, edx
    test ebx, :Form.Long
    je :PrintWord.end

    push eax
    call :PrintValue
    mov edx, eax
    pop eax
    ret

    PrintWord.end:
        ret


//------------------------------------------------------------------------------
PrintUnsigned:                              // u
    mov ecx, 10
    jmp :PrintUnsigned.given

    PrintUnsigned.octal:                    // o
        mov ecx, 8
        jmp :PrintUnsigned.given

    PrintUnsigned.pointer:                  // p: 8 digits
        mov dword ptr [ebp+:Print.Most], 8
        mov eax, $58

    PrintUnsigned.hex:                      // x, X
        mov [ebp+:Print.Sign+1], al
        mov ecx, 16

    PrintUnsigned.given:
        call :PrintWord
        test ebx, :Form.Short
        je :PrintUnsigned.mark

        movzx eax, ax

    PrintUnsigned.mark:
        test ebx, :Form.Mark
        je :PrintDigits
        cmp ecx, 16
        jne :PrintDigits

        push eax
        or eax, edx
        pop eax
        je :PrintDigits

        mov byte ptr [ebp+:Print.Sign], $30
        mov dword ptr [ebp+:Print.SignLength], 2


//------------------------------------------------------------------------------
PrintDigits:                                // edx:eax = number, ecx = base, [Print.Sign+1] = x: small letters
    push edi
    lea edi, [ebp+:Print.End]
    cmp dword ptr [ebp+:Print.Most], 0
    jne :PrintDigits.digits

    mov esi, eax                            // .0: nothing for 0
    or esi, edx
    je :PrintDigits.made

    PrintDigits.digits:
        call :PutDigits

    PrintDigits.made:
        mov esi, edi
        lea edx, [ebp+:Print.End]
        sub edx, esi
        cmp ecx, 16
        jne :PrintDigits.octal
        cmp byte ptr [ebp+:Print.Sign+1], $78
        jne :PrintDigits.zeros

        push edx

    PrintDigits.small:
        dec edx
        js :PrintDigits.smaller

        or byte ptr [esi+edx], $20          // digits have that bit already
        jmp :PrintDigits.small

    PrintDigits.smaller:
        pop edx
        jmp :PrintDigits.zeros

    PrintDigits.octal:
        cmp ecx, 8
        jne :PrintDigits.zeros
        test ebx, :Form.Mark
        je :PrintDigits.zeros

        dec esi
        mov byte ptr [esi], $30
        inc edx

    PrintDigits.zeros:
        pop edi
        mov ecx, [ebp+:Print.Most]
        test ecx, ecx
        js :PrintDigits.field

        and ebx, $ffffffef                  // a precision: no zeros for the width
        sub ecx, edx
        jbe :PrintDigits.field

        mov [ebp+:Print.Zeros], ecx

    PrintDigits.field:
        mov ecx, edx
        mov edx, 1
        jmp :PrintField


memalign quad

PrintKinds:
    .word $64, :PrintSigned                 // d
    .word $69, :PrintSigned                 // i
    .word $75, :PrintUnsigned               // u
    .word $78, :PrintUnsigned.hex           // x
    .word $58, :PrintUnsigned.hex           // X
    .word $6f, :PrintUnsigned.octal         // o
    .word $70, :PrintUnsigned.pointer       // p
    .word $63, :PrintOne                   // c
    .word $43, :PrintOne                   // C
    .word $73, :PrintString                 // s
    .word $53, :PrintString                 // S
    .word $5a, :PrintCounted                // Z
    .word $6e, :PrintLength                 // n
    .word 0, 0

string PrintNull "(null)"
