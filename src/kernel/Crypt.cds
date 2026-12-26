/*******************************************************************************
 Kernel - SHA-1, HMAC and RC4
 ******************************************************************************/

processor x86

define Sha.State            $00             // context: five words of the sum
define Sha.Length           $14             // bytes so far, low and high
define Sha.Buffer           $1c             // the part of a block that is not summed yet
define Sha.Size             $5c

define Rc4.I                $100            // behind the table of 256 bytes
define Rc4.J                $101


//==============================================================================
// SHA-1
//==============================================================================

XcSHAInit:                                  // Context
    mov ecx, [esp+4]
    mov dword ptr [ecx], $67452301
    mov dword ptr [ecx+4], $efcdab89
    mov dword ptr [ecx+8], $98badcfe
    mov dword ptr [ecx+12], $10325476
    mov dword ptr [ecx+16], $c3d2e1f0
    mov dword ptr [ecx+:Sha.Length], 0
    mov dword ptr [ecx+:Sha.Length+4], 0
    ret 4


//------------------------------------------------------------------------------
XcSHAUpdate:                                // Context, Data, Size
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, [esp+20]
    mov esi, [esp+24]
    mov ebp, [esp+28]

    XcSHAUpdate.next:
        test ebp, ebp
        je :XcSHAUpdate.end

        mov edi, [ebx+:Sha.Length]          // edi = place in the buffer
        and edi, 63
        mov ecx, 64
        sub ecx, edi
        cmp ecx, ebp
        jbe :XcSHAUpdate.copy

        mov ecx, ebp

    XcSHAUpdate.copy:
        sub ebp, ecx
        add [ebx+:Sha.Length], ecx
        adc dword ptr [ebx+:Sha.Length+4], 0
        lea edi, [ebx+edi+:Sha.Buffer]
        rep movsb
        test dword ptr [ebx+:Sha.Length], 63
        jne :XcSHAUpdate.next

        call :ShaBlock
        jmp :XcSHAUpdate.next

    XcSHAUpdate.end:
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
XcSHAFinal:                                 // Context, address for the sum
    push ebx
    push esi
    push edi
    mov ebx, [esp+16]
    mov ecx, [ebx+:Sha.Length]
    and ecx, 63
    lea edi, [ebx+ecx+:Sha.Buffer]
    mov byte ptr [edi], $80
    inc edi
    xor eax, eax
    neg ecx
    add ecx, 55                             // zeros up to the length at the end of a block
    jns :XcSHAFinal.fill

    add ecx, 8                              // no room for it in this one
    rep stosb
    call :ShaBlock
    lea edi, [ebx+:Sha.Buffer]
    xor eax, eax
    mov ecx, 56

    XcSHAFinal.fill:
        rep stosb

    mov eax, [ebx+:Sha.Length]              // in bits
    mov edx, [ebx+:Sha.Length+4]
    mov ecx, eax
    shr ecx, 29
    shl edx, 3
    or edx, ecx
    shl eax, 3
    bswap edx
    bswap eax
    mov [ebx+:Sha.Buffer+56], edx
    mov [ebx+:Sha.Buffer+60], eax
    call :ShaBlock

    mov edi, [esp+20]
    mov esi, ebx
    mov ecx, 5

    XcSHAFinal.word:
        lodsd
        bswap eax
        stosd
        dec ecx
        jne :XcSHAFinal.word

    pop edi
    pop esi
    pop ebx
    ret 8


//------------------------------------------------------------------------------
ShaBlock:                                   // ebx = context. Adds its buffer to the sum. Changes eax, ecx, edx
    push ebx
    push esi
    push edi
    push ebp
    sub esp, 320                            // 80 words
    lea esi, [ebx+:Sha.Buffer]
    xor ecx, ecx

    ShaBlock.load:
        mov eax, [esi+ecx*4]
        bswap eax
        mov [esp+ecx*4], eax
        inc ecx
        cmp ecx, 16
        jne :ShaBlock.load

    ShaBlock.expand:
        mov eax, [esp+ecx*4-12]
        xor eax, [esp+ecx*4-32]
        xor eax, [esp+ecx*4-56]
        xor eax, [esp+ecx*4-64]
        rol eax, 1
        mov [esp+ecx*4], eax
        inc ecx
        cmp ecx, 80
        jne :ShaBlock.expand

    push ebx                                // the words are at esp+4 now
    mov eax, [ebx]
    mov ecx, [ebx+8]
    mov edx, [ebx+12]
    mov esi, [ebx+16]
    mov ebx, [ebx+4]
    xor ebp, ebp

    ShaBlock.round:
        mov edi, ebx
        cmp ebp, 20
        jb :ShaBlock.choose
        cmp ebp, 40
        jb :ShaBlock.second
        cmp ebp, 60
        jb :ShaBlock.most

        xor edi, ecx
        xor edi, edx
        add esi, $ca62c1d6
        jmp :ShaBlock.mix

    ShaBlock.choose:
        mov edi, ecx
        xor edi, edx
        and edi, ebx
        xor edi, edx
        add esi, $5a827999
        jmp :ShaBlock.mix

    ShaBlock.second:
        xor edi, ecx
        xor edi, edx
        add esi, $6ed9eba1
        jmp :ShaBlock.mix

    ShaBlock.most:
        and edi, ecx
        add esi, edi
        mov edi, ebx
        xor edi, ecx
        and edi, edx
        add esi, $8f1bbcdc

    ShaBlock.mix:
        add esi, edi
        add esi, [esp+ebp*4+4]
        mov edi, eax
        rol edi, 5
        add edi, esi
        mov esi, edx
        mov edx, ecx
        mov ecx, ebx
        rol ecx, 30
        mov ebx, eax
        mov eax, edi
        inc ebp
        cmp ebp, 80
        jne :ShaBlock.round

    pop edi
    add [edi], eax
    add [edi+4], ebx
    add [edi+8], ecx
    add [edi+12], edx
    add [edi+16], esi
    add esp, 320
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret


//==============================================================================
// HMAC with SHA-1
//==============================================================================

XcHMAC:                                     // Key, its size, Data, Size, more Data, Size, address for the sum
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 156                            // ebp-104: context, ebp-168: key for a block
    mov edx, $36363636
    call :HmacStart
    push dword ptr [ebp+20]
    push dword ptr [ebp+16]
    lea eax, [ebp-104]
    push eax
    call :XcSHAUpdate
    push dword ptr [ebp+28]
    push dword ptr [ebp+24]
    lea eax, [ebp-104]
    push eax
    call :XcSHAUpdate
    push dword ptr [ebp+32]
    lea eax, [ebp-104]
    push eax
    call :XcSHAFinal

    mov edx, $5c5c5c5c
    call :HmacStart
    push 20
    push dword ptr [ebp+32]
    lea eax, [ebp-104]
    push eax
    call :XcSHAUpdate
    push dword ptr [ebp+32]
    lea eax, [ebp-104]
    push eax
    call :XcSHAFinal
    add esp, 156
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 28


//------------------------------------------------------------------------------
HmacStart:                                  // edx = word to mix with the key. With the frame of XcHMAC
    lea edi, [ebp-168]
    xor eax, eax
    mov ecx, 16
    rep stosd
    lea edi, [ebp-168]
    mov esi, [ebp+8]
    mov ecx, [ebp+12]
    cmp ecx, 64
    jbe :HmacStart.key

    mov ecx, 64

    HmacStart.key:
        rep movsb
        mov ecx, 16

    HmacStart.word:
        xor [ebp+ecx*4-172], edx
        dec ecx
        jne :HmacStart.word

    lea eax, [ebp-104]
    push eax
    call :XcSHAInit
    push 64
    lea eax, [ebp-168]
    push eax
    lea eax, [ebp-104]
    push eax
    call :XcSHAUpdate
    ret


//------------------------------------------------------------------------------
// HMAC with a key of which only the sums after its first block are known
//------------------------------------------------------------------------------
HmacFromSums:                               // Sums: inner and outer, Data, Size, address for the sum
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, :Sha.Size
    mov ebx, esp
    mov esi, [ebp+8]
    call :SumStart
    push dword ptr [ebp+16]
    push dword ptr [ebp+12]
    push ebx
    call :XcSHAUpdate
    push dword ptr [ebp+20]
    push ebx
    call :XcSHAFinal
    mov esi, [ebp+8]
    add esi, 20
    call :SumStart
    push 20
    push dword ptr [ebp+20]
    push ebx
    call :XcSHAUpdate
    push dword ptr [ebp+20]
    push ebx
    call :XcSHAFinal
    add esp, :Sha.Size
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 16


//------------------------------------------------------------------------------
SumStart:                                   // ebx = context, esi = sum of its first block
    mov edi, ebx
    mov ecx, 5
    rep movsd
    mov dword ptr [ebx+:Sha.Length], 64
    mov dword ptr [ebx+:Sha.Length+4], 0
    ret


//==============================================================================
// RC4
//==============================================================================

XcRC4Key:                                   // Table, size of the key, Key
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, [esp+20]
    xor ecx, ecx

    XcRC4Key.fill:
        mov [ebx+ecx], cl
        inc ecx
        cmp ecx, 256
        jne :XcRC4Key.fill

    mov word ptr [ebx+:Rc4.I], 0
    xor ecx, ecx
    xor edx, edx
    xor esi, esi                            // esi = place in the key
    mov edi, [esp+28]

    XcRC4Key.mix:
        movzx eax, byte ptr [edi+esi]
        add edx, eax
        movzx eax, byte ptr [ebx+ecx]
        add edx, eax
        and edx, $ff
        movzx ebp, byte ptr [ebx+edx]
        mov [ebx+edx], al
        mov eax, ebp
        mov [ebx+ecx], al
        inc esi
        cmp esi, [esp+24]
        jb :XcRC4Key.same

        xor esi, esi

    XcRC4Key.same:
        inc ecx
        cmp ecx, 256
        jne :XcRC4Key.mix

    pop ebp
    pop edi
    pop esi
    pop ebx
    ret 12


//------------------------------------------------------------------------------
XcRC4Crypt:                                 // Table, Size, Data
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, [esp+20]
    mov edi, [esp+28]
    movzx ecx, byte ptr [ebx+:Rc4.I]
    movzx edx, byte ptr [ebx+:Rc4.J]

    XcRC4Crypt.next:
        dec dword ptr [esp+24]
        js :XcRC4Crypt.end

        inc ecx
        and ecx, $ff
        movzx eax, byte ptr [ebx+ecx]
        add edx, eax
        and edx, $ff
        movzx esi, byte ptr [ebx+edx]
        mov [ebx+edx], al
        add eax, esi
        and eax, $ff
        xchg eax, esi
        mov [ebx+ecx], al
        mov al, [ebx+esi]
        xor [edi], al
        inc edi
        jmp :XcRC4Crypt.next

    XcRC4Crypt.end:
        mov [ebx+:Rc4.I], cl
        mov [ebx+:Rc4.J], dl
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 12


//==============================================================================
// Key of the hard disk, from the EEPROM
//==============================================================================

//------------------------------------------------------------------------------
// The EEPROM begins with a sum of 20 bytes, then 28 encrypted ones: 8 random bytes, the
// 16 of the key, the region. The two revisions of the console sum with different keys.
//------------------------------------------------------------------------------
ReadDiskKey:                                // Puts it in K.DiskKey. Gives 0, or 1 if the sum is wrong
    push ebx
    push esi
    push edi
    push ebp
    sub esp, $118                           // table for RC4, sum
    xor edi, edi

    ReadDiskKey.byte:
        call EepromRead(edi)
        mov [edi+:K.Eeprom], al
        inc edi
        cmp edi, 256
        jne :ReadDiskKey.byte

    mov ebx, :Sums.First

    ReadDiskKey.revision:
        lea ebp, [esp+$104]
        push ebp
        push 20
        push :K.Eeprom
        push ebx
        call :HmacFromSums
        mov esi, esp
        push ebp
        push 20
        push esi
        call :XcRC4Key
        mov esi, :K.Eeprom+20
        mov edi, :K.DiskSecret
        mov ecx, 7
        rep movsd
        mov esi, esp
        push :K.DiskSecret
        push 28
        push esi
        call :XcRC4Crypt
        push ebp
        push 28
        push :K.DiskSecret
        push ebx
        call :HmacFromSums
        mov esi, ebp
        mov edi, :K.Eeprom
        mov ecx, 5
        repe cmpsd
        mov eax, 0
        je :ReadDiskKey.end

        add ebx, 40
        cmp ebx, :Sums.End
        jne :ReadDiskKey.revision

    inc eax

    ReadDiskKey.end:
        add esp, $118
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret


memalign quad

//------------------------------------------------------------------------------
// Our own keys: the sums after the first block of an HMAC with the texts
// "PX86-XBoxBios EEPROM 1.0" and "PX86-XBoxBios EEPROM 1.1". PX86 encrypts the EEPROM with
// them for this BIOS. The EEPROM of a retail console needs the original values here, which
// are not included: a retail hard disk stays locked.
//------------------------------------------------------------------------------
Sums.First:                                 // each: inner, outer
    .word $e7280839, $db255294, $272699a5, $d9dbd60f, $26c904e3
    .word $1c14b99b, $2f410512, $559679b3, $f65fe842, $a40ab3aa
    .word $3ed8cf51, $d01bdd65, $6c77300d, $22e6cf29, $807eb659
    .word $f3bf7ebb, $67a3f77e, $7c696230, $519fb405, $38238f46
Sums.End:
