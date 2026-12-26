/*******************************************************************************
 Animation - drawing

 SetBlend, SetFade, SetCamera and SetSides stay in effect. A shape is a strip of
 triangles: BeginShape, then PutPlace for each point. Colors are $aabbggrr, with $80 for a
 solid one.
 ******************************************************************************/

processor x86

define Blend.Mix            $0303           // what is behind shows as far as alpha says
define Blend.Add            $0001           // light: both are added
define Sides.Both           0
define Sides.Front          $0900


//==============================================================================
// Settings
//==============================================================================

fnc SetBlend(x86 eax) \eax                              // Blend.Mix or Blend.Add
{
    cmp eax, [:Pen.Blend]
    je :SetBlend.end

    mov [:Pen.Blend], eax
    push eax
    call EndShape()
    mov dword ptr [edi], $00040348
    pop dword ptr [edi+4]
    add edi, 8

    SetBlend.end:
}


//------------------------------------------------------------------------------
fnc SetFade(void) \eax                                  // xmm0: how visible, 0 to 1. Keeps xmm0
{
    movss xmm1, xmm0
    mulss xmm1, [:F.65536]
    cvttss2si eax, xmm1
    mov [:Pen.Fade], eax
}


//------------------------------------------------------------------------------
fnc SetSides(x86 eax) \eax                              // Sides.Both, or .Front: only sides whose
{                                                       // points turn to the right
    push eax
    call EndShape()
    pop eax
    test eax, eax
    je :SetSides.both

    mov dword ptr [edi], $000403a0
    mov [edi+4], eax
    mov dword ptr [edi+8], $00040308
    mov dword ptr [edi+12], 1
    add edi, 16
    jmp :SetSides.end

    SetSides.both:
        mov dword ptr [edi], $00040308
        mov dword ptr [edi+4], 0
        add edi, 8

    SetSides.end:
}


//------------------------------------------------------------------------------
// Where the middle of the orb is on the screen, and how large everything is
//------------------------------------------------------------------------------
fnc SetCamera(void)                                     // xmm0: x and y, xmm1: size
{
    shufps xmm1, xmm1, $00
    movaps [:Pen.Scale], xmm1
    movaps [:Pen.Shift], xmm0
}


//==============================================================================
// Shapes
//==============================================================================

fnc BeginShape(x86 ecx) \eax,ecx,esi                    // image, or 0 for colors alone
{
    call EndShape()
    cmp ecx, [:Pen.Image]
    je :BeginShape.begin

    mov [:Pen.Image], ecx
    mov esi, :ShapeTable
    test ecx, ecx
    je :BeginShape.kind

    mov esi, ecx                            // the image has its own commands
    mov ecx, 9
    rep movsd
    mov esi, :ImageTable

    BeginShape.kind:
        mov ecx, 16
        rep movsd

    BeginShape.begin:
        mov dword ptr [edi], $000417fc      // strip of triangles
        mov dword ptr [edi+4], 6
        mov [:Pen.Shape], edi               // the points follow, EndShape knows how many
        add edi, 12
}


//------------------------------------------------------------------------------
fnc EndShape(void) \eax,edx
{
    mov eax, [:Pen.Shape]
    test eax, eax
    je :EndShape.end

    mov edx, edi
    sub edx, eax
    sub edx, 12                             // bytes of the points
    shl edx, 16
    or edx, $40001818
    mov [eax+8], edx
    mov dword ptr [edi], $000417fc
    mov dword ptr [edi+4], 0
    add edi, 8
    mov dword ptr [:Pen.Shape], 0

    EndShape.end:
}


//------------------------------------------------------------------------------
// A point of a shape. Takes the place in xmm0 and the color in eax. Changes only these
// and edx.
//------------------------------------------------------------------------------
PutPlace:
    mulps xmm0, [:Pen.Scale]
    addps xmm0, [:Pen.Shift]
    cmp dword ptr [:Pen.Vacuum], 0
    jne :PutPlace.pull

    PutPlace.put:
    movlps [edi], xmm0
    mov edx, eax
    shr edx, 24
    imul edx, [:Pen.Fade]
    and edx, $00ff0000
    shl edx, 8
    and eax, $00ffffff
    or eax, edx
    mov [edi+8], eax
    add edi, 12
    ret


    PutPlace.pull:                          // to the orb: what is near it goes first
        movaps [:Pen.Keep], xmm1
        movaps [:Pen.Keep+16], xmm2
        subps xmm0, [:Far.Middle]
        movaps xmm1, xmm0
        mulps xmm1, xmm1
        movaps xmm2, xmm1
        shufps xmm2, xmm2, $e1
        addss xmm1, xmm2
        sqrtss xmm1, xmm1
        mulss xmm1, [:F.0.05]               // later by a frame for each 20 pixels
        movss xmm2, [:Pen.Vacuum]
        subss xmm2, xmm1
        subss xmm2, [:F.3]                  // lightning holds it before it goes
        mulss xmm2, [:F.0.07]
        maxss xmm2, [:F.0]
        minss xmm2, [:F.1]
        mulss xmm2, xmm2
        movss xmm1, [:F.1]
        subss xmm1, xmm2
        shufps xmm1, xmm1, $00
        mulps xmm0, xmm1
        addps xmm0, [:Far.Middle]
        movaps xmm1, [:Pen.Keep]
        movaps xmm2, [:Pen.Keep+16]
        jmp :PutPlace.put


//------------------------------------------------------------------------------
// The same with an image. Takes the place in the image in xmm1.
//------------------------------------------------------------------------------
PutTexel:
    call :PutPlace
    movlps [edi], xmm1
    add edi, 8
    ret


//==============================================================================
// Bands
//==============================================================================

//------------------------------------------------------------------------------
// Bands along a path, each from one distance and color to another. Four words a band:
// distance to the left of the path as seen in its direction, color, and both again.
//------------------------------------------------------------------------------
fnc DrawBands(x86 esi, x86 ecx, x86 ebx, x86 ebp) \eax,ebx,ecx,edx,esi,ebp
{                                                       // points, count, bands, their count
    mov [:Path.First], esi
    lea eax, [esi+ecx*8-8]
    mov [:Path.Last], eax

    DrawBands.band:
        call BeginShape(0)
        mov esi, [:Path.First]

        DrawBands.point:                    // the direction is that from the point before
            mov eax, esi                    // to the point after
            cmp esi, [:Path.First]
            je :DrawBands.first

            sub eax, 8

        DrawBands.first:
            mov edx, esi
            cmp esi, [:Path.Last]
            je :DrawBands.last

            add edx, 8

        DrawBands.last:
            movlps xmm7, [edx]
            movlps xmm1, [eax]
            subps xmm7, xmm1
            movaps xmm0, xmm7
            call :Length
            maxss xmm1, [:F.0.0001]
            shufps xmm1, xmm1, $00
            divps xmm7, xmm1
            shufps xmm7, xmm7, $e1          // to its left: y, -x
            mulps xmm7, [:Four.Left]
            cmp dword ptr [:Pen.Taper], 0
            je :DrawBands.wide

            mov eax, [:Path.Last]           // narrower over the last 6 points
            sub eax, esi
            cmp eax, 48
            jae :DrawBands.wide

            cvtsi2ss xmm0, eax
            mulss xmm0, [:F.0.0208333]
            shufps xmm0, xmm0, $00
            mulps xmm7, xmm0

        DrawBands.wide:
            movlps xmm6, [esi]
            call :PutBand
            add ebx, 8
            call :PutBand
            sub ebx, 8
            add esi, 8
            cmp esi, [:Path.Last]
            jbe :DrawBands.point

        add ebx, 16
        dec ebp
        jne :DrawBands.band
}


//------------------------------------------------------------------------------
// A point beside a place. Takes the row of the band in ebx, the place in xmm6 and
// the way to distance 1 in xmm7. Changes eax, edx and xmm0.
//------------------------------------------------------------------------------
PutBand:
    movss xmm0, [ebx]
    shufps xmm0, xmm0, $00
    mulps xmm0, xmm7
    addps xmm0, xmm6
    mov eax, [ebx+4]
    jmp :PutPlace


//==============================================================================
// Images
//==============================================================================

//------------------------------------------------------------------------------
// Left, top, width and height, on the screen and then in the image
//------------------------------------------------------------------------------
fnc DrawImage(x86 ecx, x86 esi, x86 eax) \edx           // image, place, color
{
    mov [:Pen.Color], eax
    call BeginShape(ecx)
    movaps xmm4, [esi]                      // to left, top, right, bottom
    movaps xmm5, [esi+16]
    xorps xmm0, xmm0
    movlhps xmm0, xmm4
    addps xmm4, xmm0
    xorps xmm0, xmm0
    movlhps xmm0, xmm5
    addps xmm5, xmm0

    movaps xmm0, xmm4
    movaps xmm1, xmm5
    mov eax, [:Pen.Color]
    call :PutTexel
    movaps xmm0, xmm4
    movaps xmm1, xmm5
    shufps xmm0, xmm0, $06
    shufps xmm1, xmm1, $06
    mov eax, [:Pen.Color]
    call :PutTexel
    movaps xmm0, xmm4
    movaps xmm1, xmm5
    shufps xmm0, xmm0, $0c
    shufps xmm1, xmm1, $0c
    mov eax, [:Pen.Color]
    call :PutTexel
    movaps xmm0, xmm4
    movaps xmm1, xmm5
    shufps xmm0, xmm0, $0e
    shufps xmm1, xmm1, $0e
    mov eax, [:Pen.Color]
    call :PutTexel
}


//------------------------------------------------------------------------------
// A soft light
//------------------------------------------------------------------------------
fnc DrawGlow(x86 eax) \eax,ecx,edx,esi                  // color. xmm0: middle, xmm1: size
{
    mov esi, :Place.From
    shufps xmm1, xmm1, $00
    movaps xmm2, xmm1
    mulps xmm2, [:Four.Half]
    subps xmm0, xmm2
    movlhps xmm0, xmm1
    movaps [esi], xmm0
    movaps xmm0, [:Glow.Whole]
    movaps [esi+16], xmm0
    call DrawImage(:Image.Glow, esi, eax)
}


//==============================================================================
// Tables
//==============================================================================

memalign quad

Four.1:
    hexfloat 1
    hexfloat 1
    hexfloat 1
    hexfloat 1

Four.Left:
    hexfloat 1
    hexfloat -1
    hexfloat 0
    hexfloat 0

Glow.Whole:
    hexfloat 0
    hexfloat 0
    hexfloat 64
    hexfloat 64


//------------------------------------------------------------------------------
// Commands for a shape without an image: the color as it is, alpha twice. A point
// has two floats for its place, and a color.
//------------------------------------------------------------------------------
ShapeTable:
    .half $1e70, 4
    .word 0
    .half $0ac0, 4
    .word $04200000
    .half $1e40, 4
    .word $000000c0
    .half $0260, 4
    .word $14300000
    .half $0aa0, 4
    .word $000100c0
    .half $1760, 4
    .word $00000c22
    .half $176c, 4
    .word $00000c44
    .half $1784, 4
    .word $00000002


//------------------------------------------------------------------------------
// With an image: the color of the image times that of the point, twice, and alpha too.
// Two floats more for the place in the image.
//------------------------------------------------------------------------------
ImageTable:
    .half $1e70, 4
    .word 1
    .half $0ac0, 4
    .word $08040000
    .half $1e40, 4
    .word $000100c0
    .half $0260, 4
    .word $18140000
    .half $0aa0, 4
    .word $000100c0
    .half $1760, 4
    .word $00001422
    .half $176c, 4
    .word $00001444
    .half $1784, 4
    .word $00001422


//------------------------------------------------------------------------------
// Images: where, 32 bits a pixel, ends at its edges, on, bytes of a line, smooth; size
//------------------------------------------------------------------------------
Image.Logo:
    .half $1b00, 24
    .word :Show.Logo-$80000000, $00011229, $00030303, $4003ffc0, $08000000, $02022000
    .half $1b1c, 4
    .word $02000090

Image.Halo:
    .half $1b00, 24
    .word :Show.Halo-$80000000, $00011229, $00030303, $4003ffc0, $02000000, $02022000
    .half $1b1c, 4
    .word $00800040

Image.Glow:
    .half $1b00, 24
    .word :Show.Glow-$80000000, $00011229, $00030303, $4003ffc0, $01000000, $02022000
    .half $1b1c, 4
    .word $00400040

Image.Message:
    .half $1b00, 24
    .word :Show.Message-$80000000, $00011229, $00030303, $4003ffc0, $05000000, $02022000
    .half $1b1c, 4
    .word $01400020

Image.Liquid:
    .half $1b00, 24
    .word :Show.Liquid-$80000000, $00011229, $00030303, $4003ffc0, $01000000, $02022000
    .half $1b1c, 4
    .word $00400080
