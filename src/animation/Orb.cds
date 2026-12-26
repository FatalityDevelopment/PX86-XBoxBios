/*******************************************************************************
 Animation - the orb: a ball of liquid with lightning in it

 Nothing here is a finished picture, and nothing repeats: random numbers drive all of it.

 - Its outline sways.
 - Liquid.cds makes the textures that wrap it: light that drifts inside, and a surface that
   mirrors two lamps.
 - Lightning.cds has the bolts that strike from the middle to the surface.

 The body is translucent: what lies behind it is drawn first and shows through. Rings.cds
 draws the metal rings around it.
 ******************************************************************************/

processor x86

define Orb.Segments         64              // of the outline; one point more, as it closes
define Outline.Way          $00             // point of the outline: direction, place
define Outline.Place        $08
define Outline.Next         $10


//==============================================================================
// Movement
//==============================================================================

//------------------------------------------------------------------------------
// Turns a frame. No two have a common period.
//------------------------------------------------------------------------------
memalign quad

Orb.Speeds:
    hexfloat 0.0021                         // 0 to 2: the outline
    hexfloat 0.0029
    hexfloat 0.0043
    hexfloat 0.0013                         // 3, 4: the light inside
    hexfloat 0.0017
    hexfloat 0.0019                         // 5 to 7: the inner ring tumbles, leans, spins
    hexfloat -0.00083
    hexfloat 0.0037
    hexfloat -0.0023                        // 8 to 10: the outer one
    hexfloat 0.00061
    hexfloat -0.0031
    hexfloat 0.0011                         // 11 to 15: lights
    hexfloat 0.0016
    hexfloat 0.0024
    hexfloat 0.0007
    hexfloat 0.0033


//------------------------------------------------------------------------------
fnc InitOrb(void) \eax,ecx,esi
{
    mov dword ptr [:Show.Random], $2f6b1d59
    movss xmm0, [:F.1]
    movss [:Show.Rest], xmm0
    movss [:Rings.Lit], xmm0
    mov esi, :Orb.Phases
    mov ecx, 16

    InitOrb.phase:
        call RandomSide()
        movss [esi], xmm0
        add esi, 4
        dec ecx
        jne :InitOrb.phase

    mov esi, :Orb.Outline                   // directions
    xor ecx, ecx

    InitOrb.point:
        cvtsi2ss xmm0, ecx
        mulss xmm0, [:F.0.015625]
        call :Direction
        movlps [esi+:Outline.Way], xmm0
        add esi, :Outline.Next
        inc ecx
        cmp ecx, :Orb.Segments
        jbe :InitOrb.point

    mov esi, :Orb.Power                     // the open circle of the power symbol
    xor ecx, ecx

    InitOrb.power:
        cvtsi2ss xmm0, ecx
        mulss xmm0, [:F.0.02517431]
        addss xmm0, [:F.-0.15276449]
        call :Direction
        mulps xmm0, [:Four.24]
        movlps [esi], xmm0
        add esi, 8
        inc ecx
        cmp ecx, 33
        jne :InitOrb.power

    call InitLiquid()
    call InitLightning()
}


//------------------------------------------------------------------------------
// One frame further; draws nothing on the screen
//------------------------------------------------------------------------------
fnc UpdateOrb(void) \eax,ecx,edx,ebx,esi,ebp
{
    xor ecx, ecx

    UpdateOrb.phase:
        movaps xmm0, [ecx+:Orb.Phases]
        addps xmm0, [ecx+:Orb.Speeds]
        movaps xmm1, xmm0                   // whole turns do not matter
        addps xmm1, [:Four.Round]
        subps xmm1, [:Four.Round]
        subps xmm0, xmm1
        movaps [ecx+:Orb.Phases], xmm0
        add ecx, 16
        cmp ecx, 64
        jne :UpdateOrb.phase

    call MoveOutline()
    call MakeLiquid()
    call UpdateRings()
    call MoveBolts()
}


//------------------------------------------------------------------------------
// Waves with 2, 3 and 5 crests run around the ball
//------------------------------------------------------------------------------
fnc MoveOutline(void) \ecx,esi
{
    movaps xmm6, [:Orb.Phases]
    mulps xmm6, [:Wave.Way]
    mov esi, :Orb.Outline
    xor ecx, ecx

    MoveOutline.point:
        cvtsi2ss xmm0, ecx
        shufps xmm0, xmm0, $00
        mulps xmm0, [:Wave.Crests]
        addps xmm0, xmm6
        call :Sine
        mulps xmm0, [:Wave.Height]
        movaps xmm1, xmm0
        shufps xmm1, xmm1, $55
        movhlps xmm2, xmm0
        addss xmm0, xmm1
        addss xmm0, xmm2
        addss xmm0, [:F.64]                 // its radius
        shufps xmm0, xmm0, $00
        movlps xmm1, [esi+:Outline.Way]
        mulps xmm1, xmm0
        movlps [esi+:Outline.Place], xmm1
        add esi, :Outline.Next
        inc ecx
        cmp ecx, :Orb.Segments
        jbe :MoveOutline.point
}

memalign quad

Wave.Crests:                                // turns from one point of the outline to the next
    hexfloat 0.03125
    hexfloat 0.046875
    hexfloat 0.078125
    hexfloat 0

Wave.Way:                                   // one runs the other way
    hexfloat 1
    hexfloat -1
    hexfloat 1
    hexfloat 0

Wave.Height:
    hexfloat 1.1
    hexfloat 0.9
    hexfloat 0.5
    hexfloat 0


//==============================================================================
// Picture
//==============================================================================

//------------------------------------------------------------------------------
// The orb and its rings, from back to front
//------------------------------------------------------------------------------
fnc DrawOrb(void) \eax,ebx,ecx,edx,esi,ebp              // xmm0: how visible
{
    movss [:Orb.Fade], xmm0
    call SetRingFade()
    call SetBlend(:Blend.Mix)
    call DrawRings(0)

    call ResetFade()
    call SetBlend(:Blend.Mix)
    call DrawBody()
    call SetBlend(:Blend.Add)
    call DrawBolts(0)
    call ResetFade()
    call DrawLiquid(0)
    call DrawBolts(1)
    call DrawCore()
    call DrawPower()
    movss xmm0, [:Orb.Fade]                 // the symbol must stay readable below the surface
    mulss xmm0, [:F.0.55]
    call SetFade()
    call DrawLiquid(1)
    call ResetFade()
    call DrawSkin()

    call SetRingFade()
    call SetBlend(:Blend.Mix)
    call DrawRings(1)
    mov dword ptr [:Pen.Fade], $10000
}


//------------------------------------------------------------------------------
// As visible as the orb, but not less than Rings.Least
//------------------------------------------------------------------------------
fnc SetRingFade(void)
{
    movss xmm0, [:Orb.Fade]
    maxss xmm0, [:Rings.Least]
    call SetFade()
}


//------------------------------------------------------------------------------
fnc ResetFade(void)
{
    movss xmm0, [:Orb.Fade]
    call SetFade()
}


//------------------------------------------------------------------------------
// The hot middle, where all bolts start.
//------------------------------------------------------------------------------
fnc DrawCore(void) \eax
{
    call SetBlend(:Blend.Add)
    call Swing(3)                           // it breathes with the light inside
    mulss xmm0, [:F.8]
    movss xmm1, [:F.96]
    addss xmm1, xmm0
    xorps xmm0, xmm0
    call DrawGlow($6040ff75)
    call Swing(3)
    mulss xmm0, [:F.8]
    movss xmm1, [:F.44]
    addss xmm1, xmm0
    xorps xmm0, xmm0
    call DrawGlow($60c0ffd6)
}


//------------------------------------------------------------------------------
// The body: clear in the middle, darker where one looks through more of the edge
//------------------------------------------------------------------------------
fnc DrawBody(void) \eax,ebx,ecx,edx,esi
{
    mov ebx, :Orb.Shades

    DrawBody.ring:
        call BeginShape(0)
        mov esi, :Orb.Outline

        DrawBody.point:
            movlps xmm1, [esi+:Outline.Place]
            movss xmm0, [ebx]
            shufps xmm0, xmm0, $00
            mulps xmm0, xmm1
            mov eax, [ebx+4]
            call :PutPlace
            movss xmm0, [ebx+8]
            shufps xmm0, xmm0, $00
            mulps xmm0, xmm1
            mov eax, [ebx+12]
            call :PutPlace
            add esi, :Outline.Next
            cmp esi, :Orb.OutlineEnd
            jb :DrawBody.point

        add ebx, 8
        cmp ebx, :Orb.Shades.end-8
        jne :DrawBody.ring
}

Orb.Shades:                                 // from the middle (0) to the outline (1)
    hexfloat 0
    .word $48049c1c
    hexfloat 0.45
    .word $50047013
    hexfloat 0.75
    .word $6002480b
    hexfloat 0.92
    .word $6c02380a
    hexfloat 0.985
    .word $70048018
    hexfloat 1.01                           // smooth, without steps
    .word $00048018
Orb.Shades.end:


//------------------------------------------------------------------------------
// A half of the texture around the ball. The light inside floats to and fro, the surface
// stays and is not as bright.
//------------------------------------------------------------------------------
fnc DrawLiquid(x86 eax) \eax,ebx,ecx,edx,esi            // 0 = inside, 1 = surface
{
    movaps xmm7, [:Liquid.Surface]          // xmm7: the texel in the middle
    test eax, eax
    jne :DrawLiquid.rings

    movlps xmm0, [:Orb.Phases+12]           // swings 3 and 4
    call :Sine
    mulps xmm0, [:Four.4]
    movaps xmm7, [:Liquid.Inside]
    addps xmm7, xmm0

    DrawLiquid.rings:
        mov ebx, :Orb.Wraps

    DrawLiquid.ring:
        call BeginShape(:Image.Liquid)
        mov esi, :Orb.Outline

        DrawLiquid.point:
            call :PutWrap
            add ebx, 12
            call :PutWrap
            sub ebx, 12
            add esi, :Outline.Next
            cmp esi, :Orb.OutlineEnd
            jb :DrawLiquid.point

        add ebx, 12
        cmp ebx, :Orb.Wraps.end-12
        jne :DrawLiquid.ring
}


//------------------------------------------------------------------------------
PutWrap:                                    // ebx: row of Orb.Wraps, esi: point of the outline
    movlps xmm0, [esi+:Outline.Place]
    movss xmm2, [ebx]
    shufps xmm2, xmm2, $00
    mulps xmm0, xmm2
    movlps xmm1, [esi+:Outline.Way]
    movss xmm2, [ebx+4]
    shufps xmm2, xmm2, $00
    mulps xmm1, xmm2
    addps xmm1, xmm7
    mov eax, [ebx+8]
    jmp :PutTexel

Orb.Wraps:                                  // place, texels from the middle, color: near the
    hexfloat 0                              // outline a ball shows more of itself
    hexfloat 0
    .word $80808080

    hexfloat 0.3
    hexfloat 5.3
    .word $80808080

    hexfloat 0.55
    hexfloat 10.1
    .word $80808080

    hexfloat 0.75
    hexfloat 14.7
    .word $80808080

    hexfloat 0.88
    hexfloat 18.7
    .word $80707872

    hexfloat 0.96
    hexfloat 22.4
    .word $8058685c

    hexfloat 1
    hexfloat 27
    .word $80000000
Orb.Wraps.end:


//------------------------------------------------------------------------------
// The edge, where a liquid mirrors the most, and the light around the ball
//------------------------------------------------------------------------------
fnc DrawSkin(void) \eax,ebx,ecx,edx,esi
{
    mov ebx, :Bands.Skin

    DrawSkin.band:
        call BeginShape(0)
        mov esi, :Orb.Outline

        DrawSkin.point:
            movlps xmm6, [esi+:Outline.Place]
            movlps xmm7, [esi+:Outline.Way]
            call :PutBand
            add ebx, 8
            call :PutBand
            sub ebx, 8
            add esi, :Outline.Next
            cmp esi, :Orb.OutlineEnd
            jb :DrawSkin.point

        add ebx, 16
        cmp ebx, :Bands.Skin.end
        jne :DrawSkin.band
}

Bands.Skin:
    hexfloat -15
    .word $0010ff3c
    hexfloat -3.5
    .word $3020ff55
    hexfloat -3.5
    .word $3020ff55
    hexfloat -0.8
    .word $7880ffac
    hexfloat -0.8
    .word $7880ffac
    hexfloat 0.7
    .word $2820ff55
    hexfloat 0.7
    .word $2820ff55
    hexfloat 13
    .word $0008ff30
Bands.Skin.end:


//==============================================================================
// Power symbol, in the middle of the liquid
//==============================================================================

fnc DrawPower(void) \eax,ebx,ecx,esi,ebp
{
    call SetBlend(:Blend.Add)
    call DrawBands(:Orb.Power, 33, :Bands.PowerGlow, 2)
    call DrawBands(:Power.Stem, 2, :Bands.PowerGlow, 2)
    call DrawCaps()
    call SetBlend(:Blend.Mix)
    call DrawBands(:Orb.Power, 33, :Bands.Power, 3)
    call DrawBands(:Power.Stem, 2, :Bands.Power, 3)
    call SetBlend(:Blend.Add)
}


//------------------------------------------------------------------------------
// Half a disc of glow at each end of the two lines
//------------------------------------------------------------------------------
fnc DrawCaps(void) \eax,ecx,edx,esi,ebp
{
    mov esi, :Power.Caps

    DrawCaps.next:
        call BeginShape(0)
        movss xmm7, [esi+8]
        mov ebp, 9

        DrawCaps.point:
            movlps xmm0, [esi]
            mov eax, $4830ff6e
            call :PutPlace
            movaps xmm0, xmm7
            call :Direction
            mulps xmm0, [:Four.10]
            movlps xmm1, [esi]
            addps xmm0, xmm1
            mov eax, $0010ff45
            call :PutPlace
            addss xmm7, [:F.0.0625]         // half a turn in 8 steps
            dec ebp
            jne :DrawCaps.point

        add esi, 12
        cmp esi, :Power.Caps.end
        jne :DrawCaps.next
}

Power.Caps:                                 // x, y, first direction
    hexfloat 0                              // stem: top, bottom
    hexfloat -33
    hexfloat 0.5
    hexfloat 0
    hexfloat -7
    hexfloat 0
    hexfloat 13.7658                        // circle: right, left
    hexfloat -19.6596
    hexfloat 0.3598090
    hexfloat -13.7658
    hexfloat -19.6596
    hexfloat 0.6401910
Power.Caps.end:

Power.Stem:
    hexfloat 0
    hexfloat -33
    hexfloat 0
    hexfloat -7

Bands.PowerGlow:
    hexfloat -10
    .word $0010ff45
    hexfloat 0
    .word $4830ff6e
    hexfloat 0
    .word $4830ff6e
    hexfloat 10
    .word $0010ff45

Bands.Power:
    hexfloat -3.6
    .word $0090ffb8
    hexfloat -2.3
    .word $7ce8fff3
    hexfloat -2.3
    .word $7ce8fff3
    hexfloat 2.3
    .word $7ce8fff3
    hexfloat 2.3
    .word $7ce8fff3
    hexfloat 3.6
    .word $0090ffb8

memalign quad

Four.4:
    hexfloat 4
    hexfloat 4
    hexfloat 4
    hexfloat 4

Four.10:
    hexfloat 10
    hexfloat 10
    hexfloat 10
    hexfloat 10

Four.24:                                    // radius of the power symbol
    hexfloat 24
    hexfloat 24
    hexfloat 24
    hexfloat 24

Liquid.Inside:
    hexfloat 32
    hexfloat 32
    hexfloat 0
    hexfloat 0

Liquid.Surface:
    hexfloat 32
    hexfloat 96
    hexfloat 0
    hexfloat 0
