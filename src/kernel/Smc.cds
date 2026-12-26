/*******************************************************************************
 Kernel - SMBus, and the system controller (SMC) on it
 ******************************************************************************/

processor x86


//==============================================================================
// SMBus
//==============================================================================

//------------------------------------------------------------------------------
// One byte to or from a register of a device. The device's address is even to
// write and odd to read. Gives the byte, or -1 if the device does not answer.
//------------------------------------------------------------------------------
fnc SmbTransfer(x86 eax, x86 ecx, x86 ebx) \edx         // device, register, byte to write
{
    mov dx, :Port.SmbAddress
    out dx, al
    mov dx, :Port.SmbCommand
    mov al, cl
    out dx, al
    mov dx, :Port.SmbData
    mov al, bl
    out dx, al
    mov dx, :Port.SmbStatus
    mov al, $ff                             // forget what was before
    out dx, al
    mov dx, :Port.SmbControl
    mov al, $0a                             // start, one byte
    out dx, al
    mov dx, :Port.SmbStatus

    SmbTransfer.wait:
        in al, dx
        test al, $08
        jne :SmbTransfer.wait

    test al, $27                            // errors
    jne :SmbTransfer.failed

    mov dx, :Port.SmbData
    in al, dx
    movzx eax, al
    jmp :SmbTransfer.end

    SmbTransfer.failed:
        inc dword ptr [:K.BusErrors]
        mov eax, $ffffffff

    SmbTransfer.end:
}


//------------------------------------------------------------------------------
fnc SmcRead(x86 ecx) \ebx                               // register
{
    call SmbTransfer($21, ecx, 0)
}


//------------------------------------------------------------------------------
fnc SmcWrite(x86 ecx, x86 ebx)                          // register, byte
{
    call SmbTransfer($20, ecx, ebx)
}


//------------------------------------------------------------------------------
fnc EepromRead(x86 ecx) \ebx                            // offset
{
    call SmbTransfer($a9, ecx, 0)
}


//------------------------------------------------------------------------------
fnc EncoderWrite(x86 ecx, x86 ebx)                      // register, byte
{
    call SmbTransfer($8a, ecx, ebx)
}


//==============================================================================
// The question that the SMC asks at power on
//==============================================================================

//------------------------------------------------------------------------------
// Four bytes a b c d are in its registers $1c to $1f. The answer is x and y:
//   s = (a << 2) ^ (b + $39) ^ (c >> 2) ^ (d + $63)
//   t = (a + $0b) ^ (b >> 2) ^ (c + $1b)
//   x = $33, y = $ed, then four times: x += y ^ s, y += x ^ t
//------------------------------------------------------------------------------
fnc AnswerSmc(void) \eax,ebx,ecx,edx,esi,edi
{
    call SmcRead($1c)
    mov esi, eax
    shl esi, 2
    lea edi, [eax+$0b]

    call SmcRead($1d)
    lea edx, [eax+$39]
    xor esi, edx
    shr eax, 2
    xor edi, eax

    call SmcRead($1e)
    lea edx, [eax+$1b]
    xor edi, edx
    shr eax, 2
    xor esi, eax

    call SmcRead($1f)
    add eax, $63
    xor esi, eax                            // s and t, whose low bytes count

    mov ebx, $33
    mov edx, $ed
    mov ecx, 4

    AnswerSmc.round:
        mov eax, edx
        xor eax, esi
        add ebx, eax
        mov eax, ebx
        xor eax, edi
        add edx, eax
        dec ecx
        jne :AnswerSmc.round

    call SmcWrite($20, ebx)
    mov ebx, edx
    call SmcWrite($21, ebx)
}
