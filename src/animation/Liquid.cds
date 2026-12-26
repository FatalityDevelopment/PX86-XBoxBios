/*******************************************************************************
 Animation - the liquid of the orb, a texture of 64 x 128

 The upper half is light that drifts inside, the lower one a surface that mirrors two lamps.
 Both come from grids of points: each one swings at a speed of its own, and smooth curves
 connect them.
 ******************************************************************************/

processor x86

define Node.Count           652             // points of all grids

define Grid.Values          $00             // row of Orb.Grids
define Grid.Width           $04             // points in a row of the grid
define Grid.Shift           $08             // 1 << shift texels lie between two points
define Grid.Across          $0c             // weights for them, 4 texels at a time
define Grid.Groups          $10             // how many times 4
define Grid.Out             $14             // row of texels to add to
define Grid.Gain            $18
define Grid.Next            $1c


//==============================================================================
// Setup
//==============================================================================

fnc InitLiquid(void) \eax,ecx,edi
{
    xor ecx, ecx

    InitLiquid.node:
        call RandomSide()
        movss [ecx*4+:Node.Phases], xmm0
        call NewSpeed(ecx)
        inc ecx
        cmp ecx, :Node.Count
        jne :InitLiquid.node

    mov dword ptr [:Orb.Half], 1            // the first frame makes the light inside,
    mov edi, :Show.Liquid                   // until the second one the surface mirrors nothing
    mov eax, $ff000000
    mov ecx, $2000
    rep stosd
    call InitWeights()
    call InitLamps()
}


//------------------------------------------------------------------------------
fnc NewSpeed(x86 ecx)                                   // point
{
    call RandomSide()
    mulss xmm0, [:F.0.0085]
    movss [ecx*4+:Node.Speeds], xmm0
}


//------------------------------------------------------------------------------
// How much four neighbors in a grid count for 16 places between the middle two: cubic
// curves, so the surfaces have no edges
//------------------------------------------------------------------------------
fnc InitWeights(void) \eax,ecx,edx,esi,edi
{
    xor ecx, ecx
    mov edi, :Orb.Weights

    InitWeights.place:
        cvtsi2ss xmm1, ecx
        mulss xmm1, [:F.0.0625]
        shufps xmm1, xmm1, $00
        movaps xmm0, [:Curve.Three]
        mulps xmm0, xmm1
        addps xmm0, [:Curve.Two]
        mulps xmm0, xmm1
        addps xmm0, [:Curve.One]
        mulps xmm0, xmm1
        addps xmm0, [:Curve.Zero]
        movaps [edi], xmm0
        add edi, 16
        inc ecx
        cmp ecx, 16
        jne :InitWeights.place

    mov edi, :Orb.Across
    mov ecx, 16                             // from one texel to the next: every place, then
                                            // every second and fourth one
    InitWeights.table:
        mov esi, :Orb.Weights

    InitWeights.group:
        xor edx, edx

        InitWeights.texel:
            mov eax, [esi]
            mov [edi+edx], eax
            mov eax, [esi+4]
            mov [edi+edx+16], eax
            mov eax, [esi+8]
            mov [edi+edx+32], eax
            mov eax, [esi+12]
            mov [edi+edx+48], eax
            add esi, ecx
            add edx, 4
            cmp edx, 16
            jne :InitWeights.texel

        add edi, 64
        cmp esi, :Orb.Weights+$100
        jb :InitWeights.group

    add ecx, ecx
    cmp ecx, 128
    jne :InitWeights.table
}


//------------------------------------------------------------------------------
// What the surface mirrors. For a direction of -1 to 1 in 256 steps, across and down, the
// tables have the brightness of two lamps, 0 to 255: a window above, a light below.
//------------------------------------------------------------------------------
fnc InitLamps(void) \eax,ecx,esi,edi
{
    mov edi, :Orb.Lamps
    mov esi, :Orb.LampShapes

    InitLamps.lamp:
        mov ecx, -128

        InitLamps.step:
            cvtsi2ss xmm0, ecx
            mulss xmm0, [:F.0.0078125]
            subss xmm0, [esi]
            andps xmm0, [:Four.Absolute]
            movss xmm1, [esi+4]
            subss xmm1, xmm0
            mulss xmm1, [esi+8]
            addss xmm1, [:F.1]
            minss xmm1, [:F.1]
            maxss xmm1, [:F.0]
            movss xmm0, xmm1
            call Smooth()
            mulss xmm0, [:F.255]
            cvttss2si eax, xmm0
            stosd
            inc ecx
            cmp ecx, 128
            jne :InitLamps.step

        add esi, 12
        cmp esi, :Orb.LampShapes.end
        jne :InitLamps.lamp
}

Orb.LampShapes:                             // middle, half the size, 1 / width of its soft edge
    hexfloat -0.36                          // the window, across
    hexfloat 0.2
    hexfloat 9
    hexfloat -0.52                          // down
    hexfloat 0.1
    hexfloat 9
    hexfloat 0.22                           // the light below
    hexfloat 0.34
    hexfloat 4
    hexfloat 0.68
    hexfloat 0.05
    hexfloat 8
Orb.LampShapes.end:


//==============================================================================
// Movement
//==============================================================================

//------------------------------------------------------------------------------
// One frame further. Makes a half of the texture, in turns.
//------------------------------------------------------------------------------
fnc MakeLiquid(void) \eax,ebx,ecx,edx,esi,edi,ebp
{
    xor ecx, ecx

    MakeLiquid.node:
        movaps xmm0, [ecx+:Node.Phases]
        addps xmm0, [ecx+:Node.Speeds]
        movaps xmm1, xmm0                   // whole turns do not matter
        addps xmm1, [:Four.Round]
        subps xmm1, [:Four.Round]
        subps xmm0, xmm1
        movaps [ecx+:Node.Phases], xmm0
        call :Sine
        movaps [ecx+:Node.Values], xmm0
        add ecx, 16
        cmp ecx, 2608                       // Node.Count * 4
        jne :MakeLiquid.node

    mov ebx, 4

    MakeLiquid.speed:                       // some points swing at another speed from now on
        call Random()
        shr eax, 8
        xor edx, edx
        mov ecx, :Node.Count
        div ecx
        mov ecx, edx
        call NewSpeed(ecx)
        dec ebx
        jne :MakeLiquid.speed

    xor dword ptr [:Orb.Half], 1
    xor ebp, ebp                            // ebp = row of texels

    MakeLiquid.row:
        mov ebx, :Orb.Grids
        cmp dword ptr [:Orb.Half], 0
        je :MakeLiquid.grids

        add ebx, 56                         // 2 * Grid.Next

    MakeLiquid.grids:
        mov edi, [ebx+:Grid.Out]
        xor eax, eax
        mov ecx, 64
        rep stosd
        call AddGridRow()
        add ebx, :Grid.Next
        call AddGridRow()
        mov edi, ebp
        shl edi, 8
        add edi, :Show.Liquid
        cmp dword ptr [:Orb.Half], 0
        jne :MakeLiquid.mirror

        call MakeGlowRow()
        jmp :MakeLiquid.next

    MakeLiquid.mirror:
        add edi, $4000
        call MakeMirrorRow()

    MakeLiquid.next:
        inc ebp
        cmp ebp, 64
        jne :MakeLiquid.row
}

Orb.Grids:                                  // as Grid.Values and those after it
    .word :Node.Values, 7, 4, :Orb.Across, 4, :Orb.RowIn
    hexfloat 1.1
    .word :Node.Values+196, 11, 3, :Orb.Across+256, 2, :Orb.RowIn
    hexfloat 0.9
    .word :Node.Values+680, 11, 3, :Orb.Across+256, 2, :Orb.RowWave
    hexfloat 1
    .word :Node.Values+1164, 19, 2, :Orb.Across+384, 1, :Orb.RowWave
    hexfloat 0.28


//------------------------------------------------------------------------------
// Adds a grid's surface at one row of texels. Takes the grid in ebx, the row in ebp.
//------------------------------------------------------------------------------
fnc AddGridRow(void) \eax,ecx,edx,esi,edi,ebp
{
    mov ecx, [ebx+:Grid.Shift]
    mov eax, ebp                            // place below the point above, in sixteenths
    shl eax, 4
    shr eax, cl
    and eax, 15
    shl eax, 4
    movaps xmm4, [eax+:Orb.Weights]
    movss xmm0, [ebx+:Grid.Gain]
    shufps xmm0, xmm0, $00
    mulps xmm4, xmm0
    movaps xmm5, xmm4
    movaps xmm6, xmm4
    movaps xmm7, xmm4
    shufps xmm4, xmm4, $00
    shufps xmm5, xmm5, $55
    shufps xmm6, xmm6, $aa
    shufps xmm7, xmm7, $ff

    mov eax, [ebx+:Grid.Width]              // four rows of points
    shr ebp, cl
    imul ebp, eax
    mov esi, [ebx+:Grid.Values]
    lea esi, [esi+ebp*4]
    lea ecx, [eax+3]
    shr ecx, 2
    shl eax, 2
    lea edx, [eax+eax*2]
    mov edi, :Orb.Columns

    AddGridRow.column:                      // first down, for 4 columns of points at a time
        movups xmm0, [esi]
        movups xmm1, [esi+eax]
        movups xmm2, [esi+eax*2]
        movups xmm3, [esi+edx]
        mulps xmm0, xmm4
        mulps xmm1, xmm5
        mulps xmm2, xmm6
        mulps xmm3, xmm7
        addps xmm0, xmm1
        addps xmm2, xmm3
        addps xmm0, xmm2
        movaps [edi], xmm0
        add esi, 16
        add edi, 16
        dec ecx
        jne :AddGridRow.column

    mov esi, :Orb.Columns
    mov edi, [ebx+:Grid.Out]
    lea ebp, [edi+256]

    AddGridRow.cell:                        // then across
        movss xmm4, [esi]
        movss xmm5, [esi+4]
        movss xmm6, [esi+8]
        movss xmm7, [esi+12]
        shufps xmm4, xmm4, $00
        shufps xmm5, xmm5, $00
        shufps xmm6, xmm6, $00
        shufps xmm7, xmm7, $00
        add esi, 4
        mov edx, [ebx+:Grid.Across]
        mov ecx, [ebx+:Grid.Groups]

        AddGridRow.texels:
            movaps xmm0, [edx]
            movaps xmm1, [edx+16]
            movaps xmm2, [edx+32]
            movaps xmm3, [edx+48]
            mulps xmm0, xmm4
            mulps xmm1, xmm5
            mulps xmm2, xmm6
            mulps xmm3, xmm7
            addps xmm0, xmm1
            addps xmm2, xmm3
            addps xmm0, [edi]
            addps xmm0, xmm2
            movaps [edi], xmm0
            add edx, 64
            add edi, 16
            dec ecx
            jne :AddGridRow.texels

        cmp edi, ebp
        jne :AddGridRow.cell
}


//------------------------------------------------------------------------------
// Light inside the liquid: dark where the field is low, bright and yellowish at its tops. Both
// ends are smooth. Takes the place for the texels in edi.
//------------------------------------------------------------------------------
fnc MakeGlowRow(void) \eax,ecx,edx,esi,edi
{
    mov esi, :Orb.RowIn

    MakeGlowRow.next:
        movaps xmm0, [esi]
        addps xmm0, [:Glow.Low]
        mulps xmm0, [:Four.Half]
        maxps xmm0, [:Four.0]
        minps xmm0, [:Four.1]               // t, 0 to 1
        movaps xmm1, [:Four.3]
        subps xmm1, xmm0
        subps xmm1, xmm0
        mulps xmm1, xmm0
        mulps xmm1, xmm0                    // s = t * t * (3 - 2 t)
        movaps xmm2, xmm1
        mulps xmm2, xmm2                    // s to the power of 2
        movaps xmm3, xmm2
        mulps xmm3, xmm3                    // and of 4
        mulps xmm1, [:Glow.Green]
        mulps xmm2, [:Glow.Red]
        mulps xmm3, [:Glow.Blue]
        addps xmm1, [:Four.Round]           // the low byte of each one is its number now
        addps xmm2, [:Four.Round]
        addps xmm3, [:Four.Round]
        movaps [:Orb.Colors], xmm1
        movaps [:Orb.Colors+16], xmm2
        movaps [:Orb.Colors+32], xmm3
        xor ecx, ecx

        MakeGlowRow.texel:
            movzx eax, byte ptr [ecx+:Orb.Colors+16]
            shl eax, 8
            mov al, [ecx+:Orb.Colors]
            shl eax, 8
            mov al, [ecx+:Orb.Colors+32]
            or eax, $ff000000
            mov [edi+ecx], eax
            add ecx, 4
            cmp ecx, 16
            jne :MakeGlowRow.texel

        add edi, 16
        add esi, 16
        cmp esi, :Orb.RowIn+256
        jne :MakeGlowRow.next
}


//------------------------------------------------------------------------------
// What the surface mirrors: the slope of the ripples is added to the direction in which the
// ball itself looks at this texel, and the lamps are looked up there. Takes the place for
// the texels in edi, the row in ebp.
//------------------------------------------------------------------------------
fnc MakeMirrorRow(void) \eax,ebx,ecx,edx,esi,edi
{
    mov eax, [:Orb.RowWave+252]             // there is no texel on the right of the last one
    mov [:Orb.RowWave+256], eax
    cvtsi2ss xmm5, ebp                      // xmm5 = down, in steps of the tables
    mulss xmm5, [:F.4]
    shufps xmm5, xmm5, $00
    movaps xmm6, [:Mirror.First]            // xmm6 = across
    xor esi, esi

    MakeMirrorRow.next:
        movaps xmm0, [esi+:Orb.RowWave]
        movups xmm1, [esi+:Orb.RowWave+4]
        subps xmm1, xmm0
        movaps xmm2, xmm0
        subps xmm2, [esi+:Orb.RowBefore]
        movaps [esi+:Orb.RowBefore], xmm0
        mulps xmm1, [:Mirror.Bend]
        mulps xmm2, [:Mirror.Bend]
        addps xmm1, xmm6
        addps xmm2, xmm5
        addps xmm6, [:Four.16]
        maxps xmm1, [:Four.0]
        maxps xmm2, [:Four.0]
        minps xmm1, [:Four.255]
        minps xmm2, [:Four.255]
        addps xmm1, [:Four.Round]
        addps xmm2, [:Four.Round]
        movaps [:Orb.Colors], xmm1
        movaps [:Orb.Colors+16], xmm2
        xor ecx, ecx

        MakeMirrorRow.texel:
            movzx eax, byte ptr [ecx+:Orb.Colors]
            movzx edx, byte ptr [ecx+:Orb.Colors+16]
            mov ebx, [eax*4+:Orb.Lamps]
            imul ebx, [edx*4+:Orb.Lamps+$400]
            shr ebx, 8                      // ebx = window, 0 to 254
            mov eax, [eax*4+:Orb.Lamps+$800]
            imul eax, [edx*4+:Orb.Lamps+$c00]
            shr eax, 9                      // eax = light below, 0 to 127
            push ecx                        // offset of the texel
            mov edx, ebx                    // blue: 3/4 of the window
            shr edx, 2
            neg edx
            add edx, ebx
            mov ecx, ebx                    // red: the window, half the light
            shr ecx, 3
            neg ecx
            add ecx, ebx
            push eax
            shr eax, 1
            add ecx, eax
            pop eax
            add eax, ebx                    // green: both
            cmp eax, 255
            jbe :MakeMirrorRow.green

            mov eax, 255

            MakeMirrorRow.green:
                cmp ecx, 255
                jbe :MakeMirrorRow.red

                mov ecx, 255

            MakeMirrorRow.red:
                shl eax, 8
                shl ecx, 16
                or eax, ecx
                or eax, edx
                or eax, $ff000000
                pop ecx
                mov [edi+ecx], eax
                add ecx, 4
                cmp ecx, 16
                jne :MakeMirrorRow.texel

        add edi, 16
        add esi, 16
        cmp esi, 256
        jne :MakeMirrorRow.next
}


//==============================================================================
// Constants
//==============================================================================

memalign quad

Curve.Three:                                // the weights of four neighbors for f, 0 to 1:
    hexfloat -0.16666667                    // ((Three * f + Two) * f + One) * f + Zero
    hexfloat 0.5
    hexfloat -0.5
    hexfloat 0.16666667

Curve.Two:
    hexfloat 0.5
    hexfloat -1
    hexfloat 0.5
    hexfloat 0

Curve.One:
    hexfloat -0.5
    hexfloat 0
    hexfloat 0.5
    hexfloat 0

Curve.Zero:
    hexfloat 0.16666667
    hexfloat 0.6666667
    hexfloat 0.16666667
    hexfloat 0

Mirror.First:
    hexfloat 0
    hexfloat 4
    hexfloat 8
    hexfloat 12

Glow.Low:
    hexfloat 0.35
    hexfloat 0.35
    hexfloat 0.35
    hexfloat 0.35

Glow.Green:
    hexfloat 165
    hexfloat 165
    hexfloat 165
    hexfloat 165

Glow.Red:
    hexfloat 85
    hexfloat 85
    hexfloat 85
    hexfloat 85

Glow.Blue:
    hexfloat 30
    hexfloat 30
    hexfloat 30
    hexfloat 30

Mirror.Bend:
    hexfloat 560
    hexfloat 560
    hexfloat 560
    hexfloat 560

Four.0:
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0

Four.3:
    hexfloat 3
    hexfloat 3
    hexfloat 3
    hexfloat 3

Four.255:
    hexfloat 255
    hexfloat 255
    hexfloat 255
    hexfloat 255
