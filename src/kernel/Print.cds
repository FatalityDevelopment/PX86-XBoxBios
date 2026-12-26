/*******************************************************************************
 Kernel - text and numbers on the screen, at the cursor
 ******************************************************************************/

processor x86


//==============================================================================
// Text
//==============================================================================

fnc Print(x86 esi) \eax,esi                             // text
{
    Print.next:
        movzx eax, byte ptr [esi]
        inc esi
        test eax, eax
        je :Print.end

        call PrintChar(eax)
        jmp :Print.next

    Print.end:
}


//------------------------------------------------------------------------------
fnc MoveTo(x86 eax, x86 edx)                            // x, y
{
    mov [:K.CursorX], eax
    mov [:K.CursorY], edx
    mov [:K.Left], eax
}


//==============================================================================
// Numbers
//==============================================================================

//------------------------------------------------------------------------------
// The digits are made from the last one on, in front of the 0 that ends them
//------------------------------------------------------------------------------
fnc PrintNumber(x86 eax, x86 ecx, x86 ebx) \eax,ebx,ecx,edx,esi     // value, base, digits at least
{
    mov esi, :K.Digits+32
    mov byte ptr [esi], 0

    PrintNumber.next:
        xor edx, edx
        div ecx
        cmp edx, 10
        jb :PrintNumber.digit

        add edx, 7                          // A to F

    PrintNumber.digit:
        add edx, $30
        dec esi
        mov [esi], dl
        dec ebx
        jg :PrintNumber.next

        test eax, eax
        jne :PrintNumber.next

    call Print(esi)
}
