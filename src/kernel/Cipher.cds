/*******************************************************************************
 Kernel - ciphers: DES, three times DES, and RSA with its powers of large numbers

 The table of a DES key has 16 times 8 bytes, 6 bits in each. Large numbers are words of
 4 bytes, the lowest first.
 ******************************************************************************/

processor x86

define DesTable             128
define DesTables            256             // two of them


//==============================================================================
// Keys
//==============================================================================

XcDESKeyParity:                             // Key, Size: an odd number of bits in each byte
    mov edx, [esp+4]
    mov ecx, [esp+8]

    XcDESKeyParity.next:
        dec ecx
        js :XcDESKeyParity.end

        and byte ptr [edx+ecx], $fe
        jnp :XcDESKeyParity.next            // the parity flag is set for an even number

        or byte ptr [edx+ecx], 1
        jmp :XcDESKeyParity.next

    XcDESKeyParity.end:
        ret 8


//------------------------------------------------------------------------------
XcKeyTable:                                 // 0 DES or 1 three times, address for the table, Key
    mov edx, [esp+12]
    mov ecx, [esp+8]
    call :MakeKey
    cmp dword ptr [esp+4], 0
    je :XcKeyTable.end

    mov ecx, [esp+8]
    mov edx, [esp+12]
    add ecx, :DesTable
    add edx, 8
    call :MakeKey
    mov ecx, [esp+8]
    mov edx, [esp+12]
    add ecx, :DesTables
    add edx, 16
    call :MakeKey

    XcKeyTable.end:
        ret 12


//------------------------------------------------------------------------------
MakeKey:                                    // ecx = address for the table, edx = key. Changes eax, ecx, edx
    push ebx
    push esi
    push edi
    push ebp
    sub esp, 56                             // a byte for each bit of the two halves
    mov edi, ecx
    xor esi, esi

    MakeKey.bit:
        movzx ecx, byte ptr [esi+:DesFirst]
        mov eax, ecx
        shr eax, 3
        movzx eax, byte ptr [edx+eax]
        and ecx, 7
        xor ecx, 7
        shr eax, cl
        and eax, 1
        mov [esp+esi], al
        inc esi
        cmp esi, 56
        jne :MakeKey.bit

    xor ebp, ebp                            // ebp = round

    MakeKey.round:
        call :MakeKey.turn
        bt dword ptr [:DesOnce], ebp
        jc :MakeKey.pick

        call :MakeKey.turn

    MakeKey.pick:
        xor esi, esi

    MakeKey.byte:
        xor eax, eax
        mov ebx, 6

    MakeKey.part:
        movzx ecx, byte ptr [esi+:DesSecond]
        add eax, eax
        or al, [esp+ecx]
        inc esi
        dec ebx
        jne :MakeKey.part

        stosb
        cmp esi, 48
        jne :MakeKey.byte

        inc ebp
        cmp ebp, 16
        jne :MakeKey.round

    add esp, 56
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

    MakeKey.turn:                           // both halves one bit to the left
        lea ecx, [esp+4]
        call :MakeKey.half
        lea ecx, [esp+32]

    MakeKey.half:
        mov dl, [ecx]
        xor eax, eax

    MakeKey.shift:
        mov dh, [ecx+eax+1]
        mov [ecx+eax], dh
        inc eax
        cmp eax, 27
        jne :MakeKey.shift

        mov [ecx+eax], dl
        ret


//==============================================================================
// Blocks of 8 bytes
//==============================================================================

XcBlockCrypt:                               // 0 or 1 as above, address for the block, Block, Table, 1: encrypt
    push ebx
    push esi
    push edi
    mov ecx, [esp+24]
    mov esi, [ecx]
    mov edi, [ecx+4]
    mov ebx, [esp+28]
    mov ecx, [esp+32]
    mov eax, [esp+16]
    call :CryptBlock
    mov ecx, [esp+20]
    mov [ecx], esi
    mov [ecx+4], edi
    pop edi
    pop esi
    pop ebx
    ret 20


//------------------------------------------------------------------------------
XcBlockCryptCBC:                            // 0 or 1, Size, address for the data, Data, Table, 1: encrypt, address of 8 bytes to mix in
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 8                              // the block before it is decrypted

    XcBlockCryptCBC.next:
        cmp dword ptr [ebp+12], 8
        jb :XcBlockCryptCBC.end

        mov ecx, [ebp+20]
        mov esi, [ecx]
        mov edi, [ecx+4]
        mov ebx, [ebp+24]
        mov edx, [ebp+32]
        mov ecx, [ebp+28]
        test ecx, ecx
        je :XcBlockCryptCBC.decrypt

        xor esi, [edx]
        xor edi, [edx+4]
        mov eax, [ebp+8]
        call :CryptBlock
        mov edx, [ebp+32]
        mov [edx], esi
        mov [edx+4], edi
        jmp :XcBlockCryptCBC.put

    XcBlockCryptCBC.decrypt:
        mov [ebp-20], esi
        mov [ebp-16], edi
        mov eax, [ebp+8]
        call :CryptBlock
        mov edx, [ebp+32]
        xor esi, [edx]
        xor edi, [edx+4]
        mov eax, [ebp-20]
        mov [edx], eax
        mov eax, [ebp-16]
        mov [edx+4], eax

    XcBlockCryptCBC.put:
        mov ecx, [ebp+16]
        mov [ecx], esi
        mov [ecx+4], edi
        add dword ptr [ebp+16], 8
        add dword ptr [ebp+20], 8
        sub dword ptr [ebp+12], 8
        jmp :XcBlockCryptCBC.next

    XcBlockCryptCBC.end:
        add esp, 8
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 28


//------------------------------------------------------------------------------
CryptBlock:                                 // eax = 0 or 1, ebx = table, ecx = 1: encrypt, esi and edi = block. Changes all but ebp
    test eax, eax
    je :DesBlock
    test ecx, ecx
    je :CryptBlock.back

    call :DesBlock                          // with the first key, back with the second, with the third
    add ebx, :DesTable
    xor ecx, ecx
    call :DesBlock
    add ebx, :DesTable
    mov ecx, 1
    jmp :DesBlock

    CryptBlock.back:
        add ebx, :DesTables
        call :DesBlock
        sub ebx, :DesTable
        mov ecx, 1
        call :DesBlock
        sub ebx, :DesTable
        xor ecx, ecx


//------------------------------------------------------------------------------
DesBlock:                                   // ebx = table, ecx = 1: encrypt, esi and edi = block. Changes eax, ecx, edx
    push ebx
    push ebp
    mov eax, 8                              // from one round to the next
    test ecx, ecx
    jne :DesBlock.start

    add ebx, 120
    mov eax, -8

    DesBlock.start:
        push eax
        bswap esi
        bswap edi
        mov ecx, 4
        mov ebp, $0f0f0f0f
        call :SwapDown
        mov ecx, 16
        mov ebp, $0000ffff
        call :SwapDown
        mov ecx, 2
        mov ebp, $33333333
        call :SwapUp
        mov ecx, 8
        mov ebp, $00ff00ff
        call :SwapUp
        mov ecx, 1
        mov ebp, $55555555
        call :SwapDown
        push 16

    DesBlock.round:                         // esi = left half, edi = right half
        mov ebp, edi
        mov edx, edi
        rol edx, 5
        xor ecx, ecx

    DesBlock.box:
        mov eax, edx
        rol edx, 4
        and eax, $3f
        xor al, [ebx+ecx]
        shl ecx, 6
        add eax, ecx
        shr ecx, 6
        xor esi, [eax*4+:DesBoxes]
        inc ecx
        cmp ecx, 8
        jne :DesBlock.box

        mov edi, esi
        mov esi, ebp
        add ebx, [esp+4]
        dec dword ptr [esp]
        jne :DesBlock.round

    pop ecx
    pop ecx
    xchg esi, edi
    mov ecx, 1
    mov ebp, $55555555
    call :SwapDown
    mov ecx, 8
    mov ebp, $00ff00ff
    call :SwapUp
    mov ecx, 2
    mov ebp, $33333333
    call :SwapUp
    mov ecx, 16
    mov ebp, $0000ffff
    call :SwapDown
    mov ecx, 4
    mov ebp, $0f0f0f0f
    call :SwapDown
    bswap esi
    bswap edi
    pop ebp
    pop ebx
    ret


//------------------------------------------------------------------------------
SwapDown:                                   // Changes places of bits: those of esi, shifted by cl, and those of edi in the mask ebp
    mov eax, esi
    shr eax, cl
    xor eax, edi
    and eax, ebp
    xor edi, eax
    shl eax, cl
    xor esi, eax
    ret


//------------------------------------------------------------------------------
SwapUp:                                     // the same with esi and edi exchanged
    mov eax, edi
    shr eax, cl
    xor eax, esi
    and eax, ebp
    xor esi, eax
    shl eax, cl
    xor edi, eax
    ret


//==============================================================================
// Powers
//==============================================================================

//------------------------------------------------------------------------------
// Result = Base ^ Exponent, the rest of a division by Modulus, which must be odd. Numbers
// are multiplied as Montgomery did it: the result is divided by 2 ^ (32 * Words) on the way.
//------------------------------------------------------------------------------
define Power.Unit           $00             // 1 in that form, then room for the square of it, the base and a product
define Power.Words          -$10
define Power.Inverse        -$14            // -1 / modulus for one word
define Power.Memory         -$18
define Power.Base           -$1c
define Power.Product        -$20
define Power.Bytes          -$24

XcModExp:                                   // Result, Base, Exponent, Modulus, Words. Gives 1, or 0 if it cannot be done
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 24
    mov ebx, [ebp+24]
    test ebx, ebx
    je :XcModExp.failed

    mov eax, [ebp+20]
    test byte ptr [eax], 1
    je :XcModExp.failed

    mov [ebp+:Power.Words], ebx
    lea eax, [ebx*4]
    mov [ebp+:Power.Bytes], eax
    lea eax, [ebx*8+ebx+2]                  // result, base, product of twice the words and 2 more; of 4 bytes
    shl eax, 2
    push eax
    call :ExAllocatePool
    mov [ebp+:Power.Memory], eax
    test eax, eax
    je :XcModExp.failed

    mov ecx, [ebp+:Power.Bytes]
    add eax, ecx
    mov [ebp+:Power.Base], eax
    add eax, ecx
    mov [ebp+:Power.Product], eax

    mov eax, [ebp+20]                       // each step doubles the number of correct bits
    mov ecx, [eax]
    mov eax, ecx
    mov edx, 5

    XcModExp.inverse:
        mov ebx, eax
        imul ebx, ecx
        neg ebx
        add ebx, 2
        imul eax, ebx
        dec edx
        jne :XcModExp.inverse

    neg eax
    mov [ebp+:Power.Inverse], eax

    mov edi, [ebp+:Power.Memory]            // 1, doubled 32 * Words times: 1 in that form
    mov ecx, [ebp+:Power.Words]
    xor eax, eax
    rep stosd
    mov edi, [ebp+:Power.Memory]
    mov dword ptr [edi], 1
    mov ebx, [ebp+:Power.Words]
    shl ebx, 5
    mov esi, ebx
    call :DoubleNumber
    push ecx                                // keep it, and as often again: its square
    mov esi, [ebp+:Power.Memory]
    mov edi, [ebp+:Power.Base]
    mov ecx, [ebp+:Power.Words]
    rep movsd
    pop ecx
    mov edi, [ebp+:Power.Base]
    mov esi, ebx
    call :DoubleNumber

    mov esi, [ebp+12]                       // the base in that form
    mov edx, [ebp+:Power.Base]
    mov edi, [ebp+:Power.Base]
    call :Multiply

    mov ebx, [ebp+:Power.Words]             // ebx = bit of the exponent
    shl ebx, 5

    XcModExp.bit:
        dec ebx
        js :XcModExp.last

        mov esi, [ebp+:Power.Memory]
        mov edx, esi
        mov edi, esi
        call :Multiply
        mov eax, [ebp+16]
        bt dword ptr [eax], ebx             // it reaches all words
        jnc :XcModExp.bit

        mov esi, [ebp+:Power.Memory]
        mov edx, [ebp+:Power.Base]
        mov edi, esi
        call :Multiply
        jmp :XcModExp.bit

    XcModExp.last:                          // back from that form: times 1
        mov edi, [ebp+:Power.Base]
        mov ecx, [ebp+:Power.Words]
        xor eax, eax
        rep stosd
        mov edx, [ebp+:Power.Base]
        mov dword ptr [edx], 1
        mov esi, [ebp+:Power.Memory]
        mov edi, [ebp+8]
        call :Multiply
        push dword ptr [ebp+:Power.Memory]
        call :ExFreePool
        mov eax, 1
        jmp :XcModExp.end

    XcModExp.failed:
        xor eax, eax

    XcModExp.end:
        lea esp, [ebp-12]
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 20


//------------------------------------------------------------------------------
DoubleNumber:                               // edi = number below the modulus, esi = how often. With the frame of XcModExp. Changes all but ebx, edi
    push ebx

    DoubleNumber.next:
        mov ecx, [ebp+:Power.Words]
        xor edx, edx
        xor ebx, ebx                        // ebx = bit that goes on

    DoubleNumber.word:
        mov eax, [edi+edx*4]
        push eax
        add eax, eax
        or eax, ebx
        mov [edi+edx*4], eax
        pop ebx
        shr ebx, 31
        inc edx
        dec ecx
        jne :DoubleNumber.word

        call :Reduce
        dec esi
        jne :DoubleNumber.next

    pop ebx
    ret


//------------------------------------------------------------------------------
Reduce:                                     // edi = number, ebx = its word above. Subtracts the modulus if it is not larger. Changes eax, ebx, ecx, edx
    push esi
    mov esi, [ebp+20]
    test ebx, ebx
    jne :Reduce.subtract

    mov ecx, [ebp+:Power.Words]

    Reduce.compare:
        dec ecx
        js :Reduce.subtract

        mov eax, [edi+ecx*4]
        cmp eax, [esi+ecx*4]
        ja :Reduce.subtract
        je :Reduce.compare

    pop esi
    ret

    Reduce.subtract:
        mov ecx, [ebp+:Power.Words]
        xor edx, edx                        // and no carry

    Reduce.word:
        mov eax, [edi+edx*4]
        sbb eax, [esi+edx*4]
        mov [edi+edx*4], eax
        inc edx                             // these two keep it
        dec ecx
        jne :Reduce.word

        pop esi
        ret


//------------------------------------------------------------------------------
Multiply:                                   // esi, edx = factors, edi = address for the result. With the frame of XcModExp. Keeps ebx
    push ebx
    push edi
    push edx                                // [esp+4] = second factor, [esp] = word of the first
    push 0
    mov edi, [ebp+:Power.Product]
    mov ecx, [ebp+:Power.Words]
    add ecx, 2
    xor eax, eax
    push edi
    rep stosd
    pop edi

    Multiply.next:                          // edi = where the product is now: one word further each time
        mov eax, [esp]
        mov ecx, [esi+eax*4]
        mov edx, [esp+4]
        call :AddProduct
        mov ecx, [edi]
        imul ecx, [ebp+:Power.Inverse]
        mov edx, [ebp+20]
        call :AddProduct
        add edi, 4                          // its lowest word is 0 now
        mov eax, [ebp+:Power.Words]
        mov dword ptr [edi+eax*4+4], 0
        inc dword ptr [esp]
        cmp [esp], eax
        jne :Multiply.next

    mov ebx, [edi+eax*4]
    call :Reduce
    mov ecx, [ebp+:Power.Words]
    mov esi, edi
    pop eax
    pop eax
    pop edi
    push edi
    rep movsd
    pop edi
    pop ebx
    ret


//------------------------------------------------------------------------------
AddProduct:                                 // Adds ecx * number at edx to the one at edi, which has 2 more words. Changes eax, ebx, ecx, edx
    push esi
    push edi
    push ebp
    push dword ptr [ebp+:Power.Words]
    mov esi, edx
    xor ebp, ebp                            // ebp = what goes on

    AddProduct.next:
        mov eax, [esi]
        mul ecx
        add eax, ebp
        adc edx, 0
        add [edi], eax
        adc edx, 0
        mov ebp, edx
        add esi, 4
        add edi, 4
        dec dword ptr [esp]
        jne :AddProduct.next

    add [edi], ebp
    adc dword ptr [edi+4], 0
    pop eax
    pop ebp
    pop edi
    pop esi
    ret


//==============================================================================
// RSA. A key: RSA1 or RSA2, bytes of a number with 8 more, bits, bytes of data, exponent,
// modulus, in RSA2 five numbers of half that size and the secret exponent
//==============================================================================

define Rsa.Bytes            $04
define Rsa.Exponent         $10
define Rsa.Modulus          $14


XcPKGetKeyLen:                              // Key. Gives the bytes of a number
    mov ecx, [esp+4]
    mov eax, [ecx+:Rsa.Bytes]
    ret 4


//------------------------------------------------------------------------------
XcPKDecPrivate:                             // Key, Number, address for the result. Gives 1 or 0
    mov ecx, $32415352                      // RSA2
    mov eax, [esp+4]
    cmp ecx, [eax]
    jne :XcPKDecPrivate.wrong

    mov ecx, [eax+:Rsa.Bytes]
    mov edx, ecx
    shr edx, 1
    lea edx, [edx+edx*4]
    add edx, ecx
    lea edx, [eax+edx+:Rsa.Modulus]
    jmp :KeyPower

    XcPKDecPrivate.wrong:
        xor eax, eax
        ret 12


//------------------------------------------------------------------------------
XcPKEncPublic:                              // Key, Number, address for the result. Gives 1 or 0
    mov eax, [esp+4]
    xor edx, edx


//------------------------------------------------------------------------------
KeyPower:                                   // eax = key, edx = exponent or 0: the one with one word
    push ebx
    push esi
    push edi
    mov ebx, eax
    mov esi, edx
    mov edi, [ebx+:Rsa.Bytes]
    sub edi, 8                              // without the 8 bytes of 0
    jbe :KeyPower.failed
    test esi, esi
    jne :KeyPower.go

    lea eax, [edi]
    call :NewNode                           // the exponent with as many words
    mov esi, eax
    test esi, esi
    je :KeyPower.failed

    mov eax, [ebx+:Rsa.Exponent]
    mov [esi], eax
    push esi
    call :KeyPower.power
    pop esi
    push eax
    push esi
    call :ExFreePool
    pop eax
    jmp :KeyPower.end

    KeyPower.go:
        push esi
        call :KeyPower.power
        pop ecx
        jmp :KeyPower.end

    KeyPower.failed:
        xor eax, eax

    KeyPower.end:
        pop edi
        pop esi
        pop ebx
        ret 12

    KeyPower.power:                         // esi = exponent, one more word is on the stack
        mov eax, edi
        shr eax, 2
        push eax
        lea eax, [ebx+:Rsa.Modulus]
        push eax
        push esi
        push dword ptr [esp+40]
        push dword ptr [esp+48]
        call :XcModExp
        mov ecx, [esp+32]
        mov dword ptr [ecx+edi], 0
        mov dword ptr [ecx+edi+4], 0
        ret


//==============================================================================
// The rest
//==============================================================================

XcCryptService:                             // Kind, address of what it needs: nothing that a program needs
    xor eax, eax
    ret 8


//------------------------------------------------------------------------------
XcUpdateCrypto:                             // address of other functions, address for the kernel's own or 0. It keeps its own
    push edi
    mov edi, [esp+12]
    test edi, edi
    je :XcUpdateCrypto.end

    push esi
    mov esi, :CryptFunctions
    mov ecx, 16
    rep movsd
    pop esi

    XcUpdateCrypto.end:
        pop edi
        ret 8


memalign quad

CryptFunctions:
    .word :XcSHAInit, :XcSHAUpdate, :XcSHAFinal, :XcRC4Key, :XcRC4Crypt, :XcHMAC, :XcPKEncPublic, :XcPKDecPrivate
    .word :XcPKGetKeyLen, :XcVerifyPKCS1Signature, :XcModExp, :XcDESKeyParity, :XcKeyTable, :XcBlockCrypt, :XcBlockCryptCBC, :XcCryptService

DesOnce:                                    // rounds whose halves turn by one bit only: 0, 1, 8 and 15
    .word $00008103

DesBoxes:                                   // 8 tables of 64: substitution and permutation in one
    .word $00808200, $00000000, $00008000, $00808202, $00808002, $00008202, $00000002, $00008000
    .word $00000200, $00808200, $00808202, $00000200, $00800202, $00808002, $00800000, $00000002
    .word $00000202, $00800200, $00800200, $00008200, $00008200, $00808000, $00808000, $00800202
    .word $00008002, $00800002, $00800002, $00008002, $00000000, $00000202, $00008202, $00800000
    .word $00008000, $00808202, $00000002, $00808000, $00808200, $00800000, $00800000, $00000200
    .word $00808002, $00008000, $00008200, $00800002, $00000200, $00000002, $00800202, $00008202
    .word $00808202, $00008002, $00808000, $00800202, $00800002, $00000202, $00008202, $00808200
    .word $00000202, $00800200, $00800200, $00000000, $00008002, $00008200, $00000000, $00808002
    .word $40084010, $40004000, $00004000, $00084010, $00080000, $00000010, $40080010, $40004010
    .word $40000010, $40084010, $40084000, $40000000, $40004000, $00080000, $00000010, $40080010
    .word $00084000, $00080010, $40004010, $00000000, $40000000, $00004000, $00084010, $40080000
    .word $00080010, $40000010, $00000000, $00084000, $00004010, $40084000, $40080000, $00004010
    .word $00000000, $00084010, $40080010, $00080000, $40004010, $40080000, $40084000, $00004000
    .word $40080000, $40004000, $00000010, $40084010, $00084010, $00000010, $00004000, $40000000
    .word $00004010, $40084000, $00080000, $40000010, $00080010, $40004010, $40000010, $00080010
    .word $00084000, $00000000, $40004000, $00004010, $40000000, $40080010, $40084010, $00084000
    .word $00000104, $04010100, $00000000, $04010004, $04000100, $00000000, $00010104, $04000100
    .word $00010004, $04000004, $04000004, $00010000, $04010104, $00010004, $04010000, $00000104
    .word $04000000, $00000004, $04010100, $00000100, $00010100, $04010000, $04010004, $00010104
    .word $04000104, $00010100, $00010000, $04000104, $00000004, $04010104, $00000100, $04000000
    .word $04010100, $04000000, $00010004, $00000104, $00010000, $04010100, $04000100, $00000000
    .word $00000100, $00010004, $04010104, $04000100, $04000004, $00000100, $00000000, $04010004
    .word $04000104, $00010000, $04000000, $04010104, $00000004, $00010104, $00010100, $04000004
    .word $04010000, $04000104, $00000104, $04010000, $00010104, $00000004, $04010004, $00010100
    .word $80401000, $80001040, $80001040, $00000040, $00401040, $80400040, $80400000, $80001000
    .word $00000000, $00401000, $00401000, $80401040, $80000040, $00000000, $00400040, $80400000
    .word $80000000, $00001000, $00400000, $80401000, $00000040, $00400000, $80001000, $00001040
    .word $80400040, $80000000, $00001040, $00400040, $00001000, $00401040, $80401040, $80000040
    .word $00400040, $80400000, $00401000, $80401040, $80000040, $00000000, $00000000, $00401000
    .word $00001040, $00400040, $80400040, $80000000, $80401000, $80001040, $80001040, $00000040
    .word $80401040, $80000040, $80000000, $00001000, $80400000, $80001000, $00401040, $80400040
    .word $80001000, $00001040, $00400000, $80401000, $00000040, $00400000, $00001000, $00401040
    .word $00000080, $01040080, $01040000, $21000080, $00040000, $00000080, $20000000, $01040000
    .word $20040080, $00040000, $01000080, $20040080, $21000080, $21040000, $00040080, $20000000
    .word $01000000, $20040000, $20040000, $00000000, $20000080, $21040080, $21040080, $01000080
    .word $21040000, $20000080, $00000000, $21000000, $01040080, $01000000, $21000000, $00040080
    .word $00040000, $21000080, $00000080, $01000000, $20000000, $01040000, $21000080, $20040080
    .word $01000080, $20000000, $21040000, $01040080, $20040080, $00000080, $01000000, $21040000
    .word $21040080, $00040080, $21000000, $21040080, $01040000, $00000000, $20040000, $21000000
    .word $00040080, $01000080, $20000080, $00040000, $00000000, $20040000, $01040080, $20000080
    .word $10000008, $10200000, $00002000, $10202008, $10200000, $00000008, $10202008, $00200000
    .word $10002000, $00202008, $00200000, $10000008, $00200008, $10002000, $10000000, $00002008
    .word $00000000, $00200008, $10002008, $00002000, $00202000, $10002008, $00000008, $10200008
    .word $10200008, $00000000, $00202008, $10202000, $00002008, $00202000, $10202000, $10000000
    .word $10002000, $00000008, $10200008, $00202000, $10202008, $00200000, $00002008, $10000008
    .word $00200000, $10002000, $10000000, $00002008, $10000008, $10202008, $00202000, $10200000
    .word $00202008, $10202000, $00000000, $10200008, $00000008, $00002000, $10200000, $00202008
    .word $00002000, $00200008, $10002008, $00000000, $10202000, $10000000, $00200008, $10002008
    .word $00100000, $02100001, $02000401, $00000000, $00000400, $02000401, $00100401, $02100400
    .word $02100401, $00100000, $00000000, $02000001, $00000001, $02000000, $02100001, $00000401
    .word $02000400, $00100401, $00100001, $02000400, $02000001, $02100000, $02100400, $00100001
    .word $02100000, $00000400, $00000401, $02100401, $00100400, $00000001, $02000000, $00100400
    .word $02000000, $00100400, $00100000, $02000401, $02000401, $02100001, $02100001, $00000001
    .word $00100001, $02000000, $02000400, $00100000, $02100400, $00000401, $00100401, $02100400
    .word $00000401, $02000001, $02100401, $02100000, $00100400, $00000000, $00000001, $02100401
    .word $00000000, $00100401, $02100000, $00000400, $02000001, $02000400, $00000400, $00100001
    .word $08000820, $00000800, $00020000, $08020820, $08000000, $08000820, $00000020, $08000000
    .word $00020020, $08020000, $08020820, $00020800, $08020800, $00020820, $00000800, $00000020
    .word $08020000, $08000020, $08000800, $00000820, $00020800, $00020020, $08020020, $08020800
    .word $00000820, $00000000, $00000000, $08020020, $08000020, $08000800, $00020820, $00020000
    .word $00020820, $00020000, $08020800, $00000800, $00000020, $08020020, $00000800, $00020820
    .word $08000800, $00000020, $08000020, $08020000, $08020020, $08000000, $00020000, $08000820
    .word $00000000, $08020820, $00020020, $08000020, $08020000, $08000800, $08000820, $00000000
    .word $08020820, $00020800, $00020800, $00000820, $00000820, $00020020, $08000000, $08020800

DesFirst:                                   // bits of the key, in the order of the two halves
    .byte 56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17
    .byte 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35
    .byte 62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21
    .byte 13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3

DesSecond:                                  // bits of the halves for the key of a round
    .byte 13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9
    .byte 22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1
    .byte 40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47
    .byte 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31
