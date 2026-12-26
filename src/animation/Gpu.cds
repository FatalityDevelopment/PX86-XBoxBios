/*******************************************************************************
 Animation - the GPU

 Channel 0 takes the commands from memory. A picture is drawn in memory that the
 screen does not show. Its last command writes its number to Show.Fence; from the
 next vertical blank on, the screen shows it.
 ******************************************************************************/

processor x86

define Gpu.Instance         $fd700000       // the GPU's own memory for objects
define Gpu.Put              $fd800040       // end of the commands of channel 0
define Gpu.Screen           $fd600800


//==============================================================================
// Setup
//==============================================================================

fnc SetupGpu(void) \eax,ecx,esi,edi
{
    mov dword ptr [$fd000200], $01111100    // display, timer, memory, 3D engine and commands on
    mov edi, :Gpu.Instance
    xor eax, eax
    mov ecx, $4a00

    SetupGpu.clear:
        mov [edi], eax
        add edi, 4
        dec ecx
        jne :SetupGpu.clear

    mov esi, :ChannelTable

    SetupGpu.next:
        mov edi, [esi]
        mov eax, [esi+4]
        mov [edi], eax
        add esi, 8
        cmp esi, :ChannelTable.end
        jne :SetupGpu.next
}


//------------------------------------------------------------------------------
// Pairs of address and value. In the GPU's own memory: $10000 names of objects,
// $11000 and $11800 room for channels that wait, $12000 the objects.
//------------------------------------------------------------------------------
memalign quad

ChannelTable:
    .word $fd712000, $0000b03d              // object 2: all 64 MB of memory
    .word $fd712004, $03ffffff
    .word $fd712008, $00000003
    .word $fd71200c, $00000003
    .word $fd712010, $00000097              // object 1: the 3D engine
    .word $fd710008, 1                      // their names
    .word $fd71000c, $80011201
    .word $fd710010, 2
    .word $fd710014, $80011200

    .word $fd002500, 0                      // commands off
    .word $fd003200, 0
    .word $fd003250, 0
    .word $fd002210, $03000100
    .word $fd002214, $00000110
    .word $fd002218, $00000118
    .word $fd002504, 1                      // channel 0 reads memory
    .word $fd002508, 0
    .word $fd003204, $00000100
    .word $fd003210, 0
    .word $fd003270, 0
    .word $fd003224, $00086078
    .word $fd003228, 0
    .word $fd00322c, $00001200              // through object 2
    .word $fd003240, $03258000
    .word $fd003244, $03258000
    .word $fd00324c, 0
    .word $fd003280, 0

    .word $fd400720, 0                      // the 3D engine belongs to channel 0
    .word $fd400144, $00010000
    .word $fd400148, 0
    .word $fd400720, 1

    .word $fd003220, 1                      // commands on
    .word $fd003250, 1
    .word $fd003200, 1
    .word $fd002500, 1
ChannelTable.end:


//------------------------------------------------------------------------------
// Everything as it was before, for the program that comes next
//------------------------------------------------------------------------------
fnc StopGpu(void) \eax,ecx,edx
{
    mov dword ptr [:Gpu.Screen], :Kernel.Screen-$80000000
    push 0
    push 0
    push 0
    push 0
    push :K.FrameEvent
    call :KeWaitForSingleObject
    mov dword ptr [$fd003200], 0            // no more commands
    mov dword ptr [$fd003250], 0
    mov dword ptr [$fd002500], 0
    mov dword ptr [$fd400720], 0
}


//==============================================================================
// Pictures
//==============================================================================

//------------------------------------------------------------------------------
// Starts a picture, black. Returns where its commands go in edi.
//------------------------------------------------------------------------------
fnc BeginPicture(void) \eax,ecx,esi
{
    mov eax, [:Show.Turn]
    imul edi, eax, :Show.CommandsSize
    add edi, :Show.Commands
    cmp dword ptr [:Show.Number], 0
    jne :BeginPicture.target

    mov esi, :EngineTable                   // the first one also sets up the engine

    BeginPicture.engine:
        movsd
        cmp esi, :EngineTable.end
        jne :BeginPicture.engine

    BeginPicture.target:
        mov dword ptr [edi], $00040210
        imul eax, eax, :Show.PictureSize
        add eax, :Show.Pictures
        mov [edi+4], eax
        add edi, 8

    mov esi, :ClearTable
    mov ecx, 6
    rep movsd
    mov dword ptr [:Pen.Blend], 0           // not known
    mov dword ptr [:Pen.Image], 1
    mov dword ptr [:Pen.Shape], 0
}


//------------------------------------------------------------------------------
// Ends a picture and lets the GPU draw it
//------------------------------------------------------------------------------
fnc EndPicture(x86 edi) \eax,edx,edi
{
    call EndShape()
    inc dword ptr [:Show.Number]
    mov dword ptr [edi], $00040110          // wait until all is drawn
    mov dword ptr [edi+4], 0
    mov dword ptr [edi+8], $00041d6c        // then write the number
    mov dword ptr [edi+12], :Show.Fence-$80000000
    mov dword ptr [edi+16], $00041d70
    mov eax, [:Show.Number]
    mov [edi+20], eax

    mov eax, [:Show.Turn]                   // on to the commands of the other picture
    xor eax, 1
    mov [:Show.Turn], eax
    imul eax, eax, :Show.CommandsSize
    add eax, :Show.Commands-$80000000
    lea edx, [eax+1]
    mov [edi+24], edx
    wbinvd                                  // the GPU does not see the processor's cache
    mov [:Gpu.Put], eax
}


//------------------------------------------------------------------------------
// Waits for the vertical blank after the picture is finished, and shows it. Returns
// how many vertical blanks have passed since the last one.
//------------------------------------------------------------------------------
fnc ShowPicture(void) \ecx,edx
{
    ShowPicture.wait:
        push 0
        push 0
        push 0
        push 0
        push :K.FrameEvent
        call :KeWaitForSingleObject
        mov eax, [:Show.Fence+$70000000]    // past the cache
        cmp eax, [:Show.Number]
        jne :ShowPicture.wait

    mov eax, [:Show.Turn]
    xor eax, 1
    imul eax, eax, :Show.PictureSize
    add eax, :Show.Pictures
    mov [:Gpu.Screen], eax
    mov eax, [:K.Frames]
    mov ecx, eax
    sub eax, [:Show.Blanks]
    mov [:Show.Blanks], ecx
}


//==============================================================================
// Commands: each with its method and the size of its values in bytes in front
//==============================================================================

memalign quad

EngineTable:
    .half $0000, 4
    .word 1                                 // the 3D engine
    .half $0184, 8                          // all of its data is in memory: textures
    .word 2, 2
    .half $0194, 24                         // picture, depth, points, numbers
    .word 2, 2, 2, 2, 2, 2
    .half $0200, 16                         // 640 x 480 pixels of 32 bits, 2560 bytes a line
    .word $02800000, $01e00000, $00000128, $0a000a00
    .half $02b4, 4                          // the whole picture
    .word 0
    .half $02c0, 4
    .word $027f0000
    .half $02e0, 4
    .word $01df0000
    .half $1d98, 8
    .word $027f0000, $01df0000
    .half $0290, 4
    .word 0
    .half $0294, 4
    .word 0
    .half $02a4, 4                          // no fog
    .word 0
    .half $0300, 4                          // no alpha test
    .word 0
    .half $0304, 4                          // blending
    .word 1
    .half $0308, 20                         // back sides, depth, dither, lights, point size
    .word 0, 0, 0, 0, 0
    .half $0328, 4
    .word 0
    .half $032c, 4                          // no stencil
    .word 0
    .half $0330, 12
    .word 0, 0, 0
    .half $0344, 4                          // as visible as alpha says
    .word $0302
    .half $0350, 4
    .word $8006
    .half $0354, 4
    .word $0207
    .half $0358, 4                          // all colors are written, no depth
    .word $01010101
    .half $035c, 4
    .word 0
    .half $037c, 4                          // smooth colors, filled shapes
    .word $1d01
    .half $038c, 8
    .word $1b02, $1b02
    .half $0394, 8
    .word 0, $4b7fffff
    .half $039c, 4                          // which sides are back sides
    .word $0405
    .half $0420, 16
    .word 0, 0, 0, 0
    .half $03c0, 16
    .word 0, 0, 0, 0
    .half $0680, 64                         // places are pixels already
    .word $3f800000, 0, 0, 0
    .word 0, $3f800000, 0, 0
    .word 0, 0, $3f800000, 0
    .word 0, 0, 0, $3f800000
    .half $0a20, 16                         // from the corner of a pixel to its middle
    .word $3f080000, $3f080000, 0, 0
    .half $0288, 8                          // the color is what the first stage makes
    .word $0000000c, $00001c00
    .half $1760, 64                         // no values for the points but those of a shape
    .word 2, 2, 2, 2, 2, 2, 2, 2
    .word 2, 2, 2, 2, 2, 2, 2, 2
    .half $1b4c, 4                          // one texture
    .word 0
    .half $1b8c, 4
    .word 0
    .half $1bcc, 4
    .word 0
    .half $1d7c, 4
    .word $ffff0000
    .half $17bc, 4
    .word 0
    .half $1e60, 4
    .word 1
    .half $1e94, 4
    .word 0
EngineTable.end:

ClearTable:                                 // black
    .half $1d90, 4
    .word $ff000000
    .half $1d94, 4
    .word $000000f0
    .half $0308, 4
    .word 0
