/*******************************************************************************
 Kernel - screen: 640 x 480, 32 bit pixels, 59.94 pictures a second
 ******************************************************************************/

processor x86


//==============================================================================
// Setup
//==============================================================================

fnc SetupVideo(void) \eax,ebx,ecx,edi,esi
{
    call FillRectangle(0, 0, 640, 480, 0)
    push 0
    push 1
    push :K.FrameEvent
    call :KeInitializeEvent
    push :K.FrameEvent
    push :SignalContext
    push :K.FrameDpc
    call :KeInitializeDpc

    mov esi, :EncoderTable                  // TV encoder: the pixel clock comes from it

    SetupVideo.encoder:
        movzx ecx, byte ptr [esi]
        movzx ebx, byte ptr [esi+1]
        call EncoderWrite(ecx, ebx)
        add esi, 2
        cmp esi, :EncoderTable.end
        jne :SetupVideo.encoder

    mov esi, :GpuTable

    SetupVideo.gpu:
        mov edi, [esi]
        mov eax, [esi+4]
        mov [edi], eax
        add esi, 8
        cmp esi, :GpuTable.end
        jne :SetupVideo.gpu

    mov esi, :CrtcTable

    SetupVideo.crtc:
        mov ax, [esi]                       // number and value in one go
        mov [$fd6013d4], ax
        add esi, 2
        cmp esi, :CrtcTable.end
        jne :SetupVideo.crtc

    mov dword ptr [:K.Irq+12], :VerticalBlank   // line 3
    mov dword ptr [$fd600100], 1
    mov dword ptr [$fd600140], 1
    mov dword ptr [$fd000140], 1
    call EnableIrq(3)
}


//------------------------------------------------------------------------------
fnc VerticalBlank(void)                                 // interrupt handler
{
    inc dword ptr [:K.Frames]
    mov dword ptr [$fd600100], 1
    push 0
    push 0
    push :K.FrameDpc
    call :KeInsertQueueDpc
}


//------------------------------------------------------------------------------
// The interrupt belongs to the program from now on, with or without an animation before it
//------------------------------------------------------------------------------
fnc ReleaseVideo(void) \eax,ecx,edx
{
    pushfd
    cli
    xor eax, eax
    mov [$fd600140], eax
    mov [$fd000140], eax
    mov ecx, 3
    call :DisableLine
    mov dword ptr [:K.Irq+12], 0
    popfd
}


//------------------------------------------------------------------------------
SignalContext:                              // Dpc, Context: an event, 2 arguments
    push 0
    push 1
    push dword ptr [esp+16]
    call :KeSetEvent
    ret 16


//------------------------------------------------------------------------------
// The clock is 13.5 MHz * $ae8ba / $10000 / 6 = 24.545 MHz, for 780 x 525 pixels
//------------------------------------------------------------------------------
EncoderTable:
    .byte $3a, $00
    .byte $9c, $ba
    .byte $9e, $e8
    .byte $a0, $0a
    .byte $c4, $01                          // clock output on
EncoderTable.end:

memalign quad

GpuTable:
    .word $fd000200, $01010000              // display and timer on
    .word $fd680800, 479                    // lines: shown, all, blank, sync
    .word $fd680804, 524
    .word $fd680808, 479
    .word $fd68080c, 489
    .word $fd680810, 491
    .word $fd680814, 0
    .word $fd680818, 479
    .word $fd680820, 639                    // pixels of a line: the same
    .word $fd680824, 779
    .word $fd680828, 639
    .word $fd68082c, 655
    .word $fd680830, 751
    .word $fd680834, 0
    .word $fd680838, 639
    .word $fd600800, $03eb4000              // Kernel.Screen, as the GPU sees it
GpuTable.end:

CrtcTable:
    .byte $1f, $57                          // unlock
    .byte $13, $40                          // bytes of a line / 8: 320, low byte
    .byte $19, $20                          //   and the bits above
    .byte $25, $00
    .byte $28, $03                          // 32 bit pixels
CrtcTable.end:


//==============================================================================
// Drawing
//==============================================================================

fnc FillRectangle(x86 eax, x86 edx, x86 ecx, x86 ebx, x86 esi) \edi,ebx,edx,ebp     // x, y, width, height, color
{
    imul edx, edx, 2560
    lea edi, [edx+eax*4+:Kernel.Screen]
    mov eax, esi
    mov edx, ecx

    FillRectangle.line:
        mov ebp, edi
        mov ecx, edx
        rep stosd
        lea edi, [ebp+2560]
        dec ebx
        jne :FillRectangle.line
}


//------------------------------------------------------------------------------
// A letter has 5 columns of 7 pixels, with the top one in bit 0. The cell has
// one column more, and its background is drawn too, so text can be replaced.
//------------------------------------------------------------------------------
fnc PrintChar(x86 eax) \eax,ebx,ecx,edx,esi,edi,ebp     // character
{
    cmp eax, $0a
    je :PrintChar.newline

    sub eax, $20
    cmp eax, $5e
    jbe :PrintChar.known

    mov eax, $1f                            // ?

    PrintChar.known:
        lea ebp, [eax+eax*4]
        add ebp, :Font
        xor edi, edi                        // column

    PrintChar.column:
        xor ebx, ebx
        cmp edi, 5
        je :PrintChar.bits

        mov bl, [ebp+edi]

    PrintChar.bits:
        xor ecx, ecx                        // line

    PrintChar.pixel:
        push ebx
        push ecx
        push edi
        mov esi, :Color.Back
        shr ebx, cl
        test bl, 1
        je :PrintChar.draw

        mov esi, [:K.Color]

    PrintChar.draw:
        mov ebx, [:K.Scale]
        mov edx, ecx
        imul edx, ebx
        add edx, [:K.CursorY]
        mov eax, edi
        imul eax, ebx
        add eax, [:K.CursorX]
        mov ecx, ebx
        call :FillRectangle
        pop edi
        pop ecx
        pop ebx
        inc ecx
        cmp ecx, 7
        jne :PrintChar.pixel

    inc edi
    cmp edi, 6
    jne :PrintChar.column

    mov eax, [:K.Scale]
    imul eax, eax, 6
    add [:K.CursorX], eax
    jmp :PrintChar.end

    PrintChar.newline:
        mov eax, [:K.Left]
        mov [:K.CursorX], eax
        mov eax, [:K.Scale]
        imul eax, eax, 11
        add [:K.CursorY], eax

    PrintChar.end:
}
