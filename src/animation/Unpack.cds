/*******************************************************************************
 Animation - unpacks the pictures

 A picture starts with its width, height and count of colors, 16 bytes with one more word.
 With colors, a palette of 256 words and a byte for each pixel follow; without, a word for
 each pixel, less the one on its left. The pixels are an LZ4 block.
 ******************************************************************************/

processor x86


//------------------------------------------------------------------------------
fnc UnpackImages(void) \eax,ebx,ecx,edx,esi,edi,ebp
{
    call UnpackColors(:File.Light, :Show.Glow)
    call UnpackColors(:File.Halo, :Show.Halo)
    call UnpackColors(:File.Message, :Show.Message)
    call UnpackPixels(:File.Logo, :Show.Logo)
}


//------------------------------------------------------------------------------
fnc UnpackColors(x86 esi, x86 edi) \ebx,ebp             // picture, where its pixels go
{
    mov ecx, [esi]
    imul ecx, [esi+4]                       // pixels
    push esi
    push edi
    lea eax, [ecx+ecx*2]                    // the bytes go to the end of the same place
    add edi, eax
    push edi
    lea ebp, [edi+ecx]
    add esi, $410
    call Unpack()
    pop edx                                 // edx = bytes
    pop edi
    pop ebx
    add ebx, 16                             // ebx = palette

    UnpackColors.next:
        movzx eax, byte ptr [edx]
        mov eax, [ebx+eax*4]
        stosd
        inc edx
        cmp edx, ebp
        jne :UnpackColors.next
}


//------------------------------------------------------------------------------
fnc UnpackPixels(x86 esi, x86 edi) \ebx,ebp             // picture, where its pixels go
{
    mov ebx, [esi]                          // ebx = pixels of a line
    mov ebp, ebx
    imul ebp, [esi+4]
    lea ebp, [edi+ebp*4]
    push edi
    add esi, 16
    call Unpack()
    pop edi

    UnpackPixels.line:
        mov ecx, ebx
        xor eax, eax                        // eax = the pixel on the left

        UnpackPixels.next:                  // adds four bytes at once
            mov edx, [edi]
            mov esi, eax
            xor esi, edx
            and esi, $80808080
            and eax, $7f7f7f7f
            and edx, $7f7f7f7f
            add eax, edx
            xor eax, esi
            stosd
            dec ecx
            jne :UnpackPixels.next

        cmp edi, ebp
        jne :UnpackPixels.line
}


//------------------------------------------------------------------------------
// Unpacks an LZ4 block from esi to edi, up to ebp. Each piece has bytes to copy, then how
// far back and how long the next bytes are there already.
//------------------------------------------------------------------------------
fnc Unpack(void)
{
    push ebx

    Unpack.next:
        movzx ebx, byte ptr [esi]
        inc esi
        mov ecx, ebx
        shr ecx, 4
        call :UnpackLength
        rep movsb
        cmp edi, ebp
        jae :Unpack.end

        movzx edx, word ptr [esi]
        add esi, 2
        mov ecx, ebx
        and ecx, 15
        call :UnpackLength
        add ecx, 4
        push esi
        mov esi, edi
        sub esi, edx
        rep movsb
        pop esi
        jmp :Unpack.next

    Unpack.end:
        pop ebx
}


//------------------------------------------------------------------------------
UnpackLength:                               // ecx = length: 15 and more goes on in bytes
    cmp ecx, 15
    jne :UnpackLength.end

    UnpackLength.next:
        movzx eax, byte ptr [esi]
        inc esi
        add ecx, eax
        cmp eax, 255
        je :UnpackLength.next

    UnpackLength.end:
        ret
