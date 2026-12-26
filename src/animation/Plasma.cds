/*******************************************************************************
 Animation - plasma

 The arcs are strong enough to melt metal. Plasma hangs from the lightning itself, and where it
 hits the logo or a ring, they melt: molten plasma swells, stretches, tears off and falls to
 the floor. There it splashes and spreads into puddles, which cool from white to dark green and
 are gone.

 All of it is one shape, a goo: a flat root, a neck, and a round end that hangs from it.
 ******************************************************************************/

processor x86

define Drop.X               $00             // row of the drops
define Drop.Y               $04
define Drop.Side            $08             // how far it moves in a frame: to the side,
define Drop.Speed           $0c             // and down
define Drop.Size            $10             // 0: none
define Drop.Floor           $14             // where it lands
define Drop.Next            $20
define Puddle.X             $00             // row of the puddles
define Puddle.Y             $04
define Puddle.Mass          $08             // of the drops in it
define Puddle.Size          $0c             // half its width: it spreads
define Puddle.Heat          $10             // 1 to 0, or none
define Puddle.Next          $20
define Drip.X               $00             // row of the Drips table
define Drip.Y               $04
define Drip.Length          $08
define Drip.Size            $0c
define Drip.Period          $10
define Drip.Next            $14


//==============================================================================
// Shape
//==============================================================================

//------------------------------------------------------------------------------
// The goo that the Goo variables describe, as visible as Pen.Fade says
//------------------------------------------------------------------------------
fnc DrawGoo(void) \eax,ebx,ecx,edx,esi
{
    movss xmm3, [:Goo.End]                  // the light around it: left, top, width, height
    mulss xmm3, [:F.3.2]
    movss xmm4, xmm3
    addss xmm4, xmm3
    movss xmm0, [:Goo.Place]
    subss xmm0, xmm3
    movss [:Place.From], xmm0
    movss xmm0, [:Goo.Place+4]
    subss xmm0, xmm3
    movss [:Place.From+4], xmm0
    movss [:Place.From+8], xmm4
    addss xmm4, [:Goo.Length]
    movss [:Place.From+12], xmm4
    movaps xmm0, [:Glow.Whole]
    movaps [:Place.From+16], xmm0
    call SetBlend(:Blend.Add)
    mov eax, $5828ff48
    call DrawImage(:Image.Glow, :Place.From, eax)

    call ShapeGoo()
    call SetBlend(:Blend.Mix)
    call PutGoo(:Goo.Body, 5)
    call SetBlend(:Blend.Add)
    call PutGoo(:Goo.Shine, 2)
}


//------------------------------------------------------------------------------
// Half the width and the height of each row, to Goo.Rows
//------------------------------------------------------------------------------
fnc ShapeGoo(void) \ecx,edx
{
    movss xmm4, [:Goo.Root]
    movss xmm5, [:Goo.Neck]
    movss xmm6, [:Goo.End]
    movss xmm0, xmm4                        // xmm3 = how far it is stretched: 1 when there is
    mulss xmm0, [:F.1.2]                    // room for a neck
    movss xmm1, xmm6
    mulss xmm1, [:F.3.2]
    addss xmm0, xmm1
    addss xmm0, [:F.0.0001]
    movss xmm3, [:Goo.Length]
    divss xmm3, xmm0
    minss xmm3, [:F.1]
    subss xmm5, xmm6                        // before that the neck is as wide as the end
    mulss xmm5, xmm3
    addss xmm5, xmm6

    movss [:Goo.High], xmm4                 // what the table's columns are times
    movss xmm0, xmm4
    mulss xmm0, xmm3
    movss [:Goo.High+4], xmm0
    movss xmm0, [:Goo.Length]
    movss [:Goo.High+8], xmm0
    movss [:Goo.High+12], xmm6
    mulss xmm3, xmm6
    movss [:Goo.Wide], xmm3
    movss [:Goo.Wide+4], xmm4
    movss [:Goo.Wide+8], xmm5
    movss [:Goo.Wide+12], xmm6

    mov ecx, :Goo.Table
    mov edx, :Goo.Rows

    ShapeGoo.row:
        movaps xmm0, [ecx]
        mulps xmm0, [:Goo.High]
        movhlps xmm1, xmm0
        addps xmm0, xmm1
        movaps xmm1, xmm0
        shufps xmm1, xmm1, $55
        addss xmm0, xmm1
        movaps xmm2, [ecx+16]
        mulps xmm2, [:Goo.Wide]
        addss xmm0, xmm2
        movss [edx+4], xmm0
        movaps xmm0, xmm2
        shufps xmm0, xmm0, $55
        movhlps xmm1, xmm2
        addss xmm0, xmm1
        shufps xmm1, xmm1, $55
        addss xmm0, xmm1
        movss [edx], xmm0
        add ecx, 32
        add edx, 8
        cmp edx, :Goo.RowsEnd
        jne :ShapeGoo.row
}


//------------------------------------------------------------------------------
// Bands from the top to the bottom. Four words a band: how far to the side, 1 is the edge,
// color, and both again.
//------------------------------------------------------------------------------
fnc PutGoo(x86 ebx, x86 ecx) \eax,ebx,ecx,edx,esi       // bands, their count
{
    PutGoo.band:
        push ecx
        call BeginShape(0)
        mov esi, :Goo.Rows

        PutGoo.row:
            call :PutGoo.point
            add ebx, 8
            call :PutGoo.point
            sub ebx, 8
            add esi, 8
            cmp esi, :Goo.RowsEnd
            jne :PutGoo.row

        add ebx, 16
        pop ecx
        dec ecx
        jne :PutGoo.band

    return

    PutGoo.point:
        movss xmm0, [ebx]
        mulss xmm0, [esi]
        movss xmm1, [esi+4]
        unpcklps xmm0, xmm1
        movlps xmm1, [:Goo.Place]
        addps xmm0, xmm1
        mov eax, [ebx+4]
        jmp :PutPlace
}


//==============================================================================
// From the strikes
//==============================================================================

//------------------------------------------------------------------------------
// Plasma hangs from 3 points of the strike that has just been drawn, and moves with it. It
// grows for 16 frames, again and again, and is only there when the strike is.
//------------------------------------------------------------------------------
fnc DrawOoze(void) \eax,ebx,ecx,edx
{
    cmp dword ptr [:Show.Leaving], 0        // the vacuum takes it
    jne :DrawOoze.end

    mov ebx, 40

    DrawOoze.next:
        movlps xmm0, [ebx+:Orb.Path]
        movlps [:Goo.Place], xmm0
        mov eax, ebx                        // each point has its own time
        shr eax, 3
        lea eax, [eax+eax*4]
        imul ecx, [:Strike.Number], 7
        add eax, ecx
        add eax, [:Show.Frame]
        and eax, 15
        call Progress(eax, 0, 16)
        movss xmm1, xmm0
        mulss xmm1, [:F.3]
        addss xmm1, [:F.1.2]
        movss [:Goo.End], xmm1
        mulss xmm0, xmm0
        mulss xmm0, [:F.26]
        movss [:Goo.Length], xmm0
        movss xmm0, [:F.0.95]
        movss [:Goo.Root], xmm0
        movss [:Goo.Neck], xmm0
        call DrawGoo()
        add ebx, 32
        cmp ebx, 136
        jne :DrawOoze.next

    DrawOoze.end:
}


//==============================================================================
// From the logo
//==============================================================================

//------------------------------------------------------------------------------
// Lightning hits a ring at Place.To: a drop falls from there every 8 frames
//------------------------------------------------------------------------------
fnc MeltRing(x86 eax) \eax,ecx                          // number of the strike
{
    lea ecx, [eax+eax*2]
    add ecx, [:Show.Frame]
    test ecx, 7
    jne :MeltRing.end

    movss xmm0, [:Place.To]
    movss [:Drop.New], xmm0
    movss xmm0, [:Place.To+4]
    movss [:Drop.New+:Drop.Y], xmm0
    addss xmm0, [:F.8]
    maxss xmm0, [:F.100]
    movss [:Drop.New+:Drop.Floor], xmm0
    mov dword ptr [:Drop.New+:Drop.Side], 0
    mov dword ptr [:Drop.New+:Drop.Speed], 0
    movss xmm0, [:F.4]
    movss [:Drop.New+:Drop.Size], xmm0
    call AddDrop()

    MeltRing.end:
}


//------------------------------------------------------------------------------
// Lightning hits the logo: the places near it get hot
//------------------------------------------------------------------------------
fnc HeatLogo(void) \eax,ecx                             // xmm3: where, from the middle
{
    mov ecx, :Drips
    xor eax, eax

    HeatLogo.next:
        movss xmm0, [ecx+:Drip.X]
        subss xmm0, xmm3
        andps xmm0, [:Four.Absolute]
        comiss xmm0, [:F.26]
        ja :HeatLogo.skip

        movss xmm0, [eax+:Drips.Heat]
        addss xmm0, [:F.0.3]
        minss xmm0, [:F.1]
        movss [eax+:Drips.Heat], xmm0

        HeatLogo.skip:
            add eax, 4
            add ecx, :Drip.Next
            cmp ecx, :DripsEnd
            jne :HeatLogo.next
}


//------------------------------------------------------------------------------
// One frame further: the hot places cool down within 50 frames. As long as one is hot, the
// end of its drip tears off again and again.
//------------------------------------------------------------------------------
fnc MeltLogo(void) \eax,ebx,ecx,edx,esi
{
    mov esi, :Drips
    xor ebx, ebx

    MeltLogo.next:
        inc dword ptr [ebx+:Drips.Age]
        movss xmm0, [ebx+:Drips.Heat]
        subss xmm0, [:F.0.02]
        xorps xmm1, xmm1
        comiss xmm0, xmm1
        ja :MeltLogo.hot

        mov dword ptr [ebx+:Drips.Age], 0
        movss [ebx+:Drips.Heat], xmm1
        jmp :MeltLogo.skip

        MeltLogo.hot:
            movss [ebx+:Drips.Heat], xmm0
            comiss xmm0, [:F.0.25]
            jb :MeltLogo.skip

        mov eax, [ebx+:Drips.Age]
        xor edx, edx
        mov ecx, [esi+:Drip.Period]
        div ecx
        lea ecx, [ecx+ecx*4]
        shr ecx, 3
        cmp edx, ecx
        jne :MeltLogo.skip

        movss xmm0, [esi+:Drip.X]
        movss [:Drop.New], xmm0
        movss xmm0, [esi+:Drip.Y]
        addss xmm0, [esi+:Drip.Length]
        movss [:Drop.New+:Drop.Y], xmm0
        mov dword ptr [:Drop.New+:Drop.Side], 0
        movss xmm0, [:F.1]
        movss [:Drop.New+:Drop.Speed], xmm0
        movss xmm0, [esi+:Drip.Size]
        movss [:Drop.New+:Drop.Size], xmm0
        mov eax, ebx                        // the floor is nearer or farther there
        and eax, 28
        add eax, 92
        cvtsi2ss xmm0, eax
        movss [:Drop.New+:Drop.Floor], xmm0
        call AddDrop()

        MeltLogo.skip:
            add ebx, 4
            add esi, :Drip.Next
            cmp esi, :DripsEnd
            jne :MeltLogo.next
}


//------------------------------------------------------------------------------
// Each hot place glows and drips in its own time: stretching for 5/8 of it, then the rest
// draws back
//------------------------------------------------------------------------------
fnc DrawDrips(void) \eax,ebx,ecx,edx,esi
{
    mov esi, :Drips
    xor ebx, ebx

    DrawDrips.next:
        mov eax, [ebx+:Drips.Age]
        test eax, eax
        je :DrawDrips.skip

        movss xmm0, [ebx+:Drips.Heat]
        call SetFade()
        call SetBlend(:Blend.Add)
        movlps xmm0, [esi+:Drip.X]
        movss xmm1, [:F.60]
        call DrawGlow($7060ff60)
        movlps xmm0, [esi+:Drip.X]          // the metal melts here
        movss xmm1, [:F.26]
        call DrawGlow($80c0ffe8)
        movlps xmm0, [esi+:Drip.X]
        movlps [:Goo.Place], xmm0
        mov eax, [ebx+:Drips.Age]
        call Progress(eax, 0, 8)            // it wells up out of the edge
        call Smooth()
        mulss xmm0, [esi+:Drip.Size]
        movss xmm3, xmm0                    // xmm3 = its size
        mulss xmm0, [:F.1.4]
        movss [:Goo.Root], xmm0

        xor edx, edx
        mov ecx, [esi+:Drip.Period]
        div ecx                             // edx = where it is in its time
        lea ecx, [ecx+ecx*4]
        shr ecx, 3                          // ecx = when the end tears off
        cmp edx, ecx
        jae :DrawDrips.torn

        call Progress(edx, 0, ecx)          // slow at first, then faster
        movss xmm4, xmm0
        mulss xmm4, xmm4
        movss xmm1, xmm4
        mulss xmm1, [esi+:Drip.Length]
        movss [:Goo.Length], xmm1
        mulss xmm0, [:F.0.6]
        addss xmm0, [:F.0.4]
        mulss xmm0, xmm3
        movss [:Goo.End], xmm0
        movss xmm1, [:F.0.45]
        mulss xmm4, [:F.0.3]
        subss xmm1, xmm4
        mulss xmm1, xmm3
        movss [:Goo.Neck], xmm1
        call DrawGoo()
        jmp :DrawDrips.skip

        DrawDrips.torn:
            sub edx, ecx                    // the rest draws back
            call Progress(edx, 0, 11)
            movss xmm1, [:F.1]
            subss xmm1, xmm0
            mulss xmm1, xmm1
            mulss xmm1, [esi+:Drip.Length]
            mulss xmm1, [:F.0.8]
            movss [:Goo.Length], xmm1
            movss xmm0, xmm3
            mulss xmm0, [:F.0.4]
            movss [:Goo.End], xmm0
            movss xmm0, xmm3
            mulss xmm0, [:F.0.15]
            movss [:Goo.Neck], xmm0
            call DrawGoo()

        DrawDrips.skip:
            add ebx, 4
            add esi, :Drip.Next
            cmp esi, :DripsEnd
            jne :DrawDrips.next

    mov dword ptr [:Pen.Fade], $10000
}


//==============================================================================
// Drops
//==============================================================================

//------------------------------------------------------------------------------
fnc UpdatePlasma(void)
{
    call MeltLogo()
    call MoveDrops()
    call CoolPuddles()
}


//------------------------------------------------------------------------------
// The one in Drop.New, instead of the oldest one
//------------------------------------------------------------------------------
fnc AddDrop(void) \eax
{
    mov eax, [:Drops.Count]
    inc eax
    cmp eax, 48
    jb :AddDrop.set

    xor eax, eax

    AddDrop.set:
        mov [:Drops.Count], eax
        shl eax, 5
        movaps xmm0, [:Drop.New]
        movaps [eax+:Drops.List], xmm0
        movaps xmm0, [:Drop.New+16]
        movaps [eax+:Drops.List+16], xmm0
}


//------------------------------------------------------------------------------
fnc MoveDrops(void) \esi
{
    mov esi, :Drops.List

    MoveDrops.next:
        cmp dword ptr [esi+:Drop.Size], 0
        je :MoveDrops.skip

        movss xmm0, [esi+:Drop.X]
        addss xmm0, [esi+:Drop.Side]
        movss [esi+:Drop.X], xmm0
        movss xmm0, [esi+:Drop.Speed]       // faster and faster
        addss xmm0, [:F.0.4]
        movss [esi+:Drop.Speed], xmm0
        addss xmm0, [esi+:Drop.Y]
        movss [esi+:Drop.Y], xmm0
        comiss xmm0, [esi+:Drop.Floor]
        jb :MoveDrops.skip

        movss xmm0, [esi+:Drop.Size]
        comiss xmm0, [:F.2.2]
        jb :MoveDrops.gone                  // only a splash

        call Land(esi)

        MoveDrops.gone:
            mov dword ptr [esi+:Drop.Size], 0

        MoveDrops.skip:
            add esi, :Drop.Next
            cmp esi, :Drops.End
            jne :MoveDrops.next
}


//------------------------------------------------------------------------------
// A drop reaches the floor: it joins a puddle near it or makes a new one, and splashes
//------------------------------------------------------------------------------
fnc Land(x86 esi) \eax,ebx,ecx,esi                      // drop
{
    mov ecx, :Puddles.List
    mov ebx, ecx                            // ebx = the coldest one

    Land.next:
        movss xmm0, [ecx+:Puddle.Heat]
        comiss xmm0, [ebx+:Puddle.Heat]
        jae :Land.near

        mov ebx, ecx

        Land.near:
            cmp dword ptr [ecx+:Puddle.Mass], 0
            je :Land.other

        movss xmm0, [ecx+:Puddle.X]
        subss xmm0, [esi+:Drop.X]
        andps xmm0, [:Four.Absolute]
        comiss xmm0, [:F.26]
        ja :Land.other

        mov ebx, ecx
        jmp :Land.join

        Land.other:
            add ecx, :Puddle.Next
            cmp ecx, :Puddles.End
            jne :Land.next

    movss xmm0, [esi+:Drop.X]
    movss [ebx+:Puddle.X], xmm0
    movss xmm0, [esi+:Drop.Floor]
    movss [ebx+:Puddle.Y], xmm0
    mov dword ptr [ebx+:Puddle.Mass], 0
    movss xmm0, [:F.3]
    movss [ebx+:Puddle.Size], xmm0

    Land.join:
        movss xmm0, [esi+:Drop.Size]
        mulss xmm0, xmm0
        addss xmm0, [ebx+:Puddle.Mass]
        movss [ebx+:Puddle.Mass], xmm0
        movss xmm0, [:F.1]
        movss [ebx+:Puddle.Heat], xmm0

    mov ebx, 3

    Land.splash:
        movss xmm0, [esi+:Drop.X]
        movss [:Drop.New], xmm0
        movss xmm0, [esi+:Drop.Floor]
        movss [:Drop.New+:Drop.Floor], xmm0
        subss xmm0, [:F.1]
        movss [:Drop.New+:Drop.Y], xmm0
        call RandomSide()
        mulss xmm0, [:F.1.8]
        movss [:Drop.New+:Drop.Side], xmm0
        call RandomSide()
        subss xmm0, [:F.3]
        movss [:Drop.New+:Drop.Speed], xmm0
        movss xmm0, [:F.1.8]
        movss [:Drop.New+:Drop.Size], xmm0
        call AddDrop()
        dec ebx
        jne :Land.splash
}


//------------------------------------------------------------------------------
fnc DrawDrops(void) \esi
{
    mov dword ptr [:Pen.Fade], $10000
    mov esi, :Drops.List

    DrawDrops.next:
        cmp dword ptr [esi+:Drop.Size], 0
        je :DrawDrops.skip

        movss xmm3, [esi+:Drop.Size]
        movss xmm0, xmm3
        mulss xmm0, [:F.0.95]
        movss [:Goo.End], xmm0
        movss xmm0, xmm3
        mulss xmm0, [:F.0.12]
        movss [:Goo.Root], xmm0
        movss [:Goo.Neck], xmm0
        movss xmm0, [esi+:Drop.Speed]       // the faster, the longer its tail
        andps xmm0, [:Four.Absolute]
        mulss xmm0, xmm3
        mulss xmm0, [:F.0.25]
        addss xmm0, xmm3
        movss [:Goo.Length], xmm0
        movss xmm1, [esi+:Drop.Y]
        subss xmm1, xmm3
        subss xmm1, xmm0
        movss [:Goo.Place+4], xmm1
        movss xmm0, [esi+:Drop.X]
        movss [:Goo.Place], xmm0
        call DrawGoo()

        DrawDrops.skip:
            add esi, :Drop.Next
            cmp esi, :Drops.End
            jne :DrawDrops.next
}


//==============================================================================
// Puddles
//==============================================================================

//------------------------------------------------------------------------------
// One frame further: they spread as far as their mass goes, and are cold after 63 frames
//------------------------------------------------------------------------------
fnc CoolPuddles(void) \esi
{
    mov esi, :Puddles.List

    CoolPuddles.next:
        movss xmm0, [esi+:Puddle.Mass]
        sqrtss xmm0, xmm0
        mulss xmm0, [:F.2.2]
        minss xmm0, [:F.44]
        subss xmm0, [esi+:Puddle.Size]
        mulss xmm0, [:F.0.15]
        addss xmm0, [esi+:Puddle.Size]
        movss [esi+:Puddle.Size], xmm0
        movss xmm0, [esi+:Puddle.Heat]
        subss xmm0, [:F.0.016]
        xorps xmm1, xmm1
        comiss xmm0, xmm1
        ja :CoolPuddles.set

        movss xmm0, xmm1
        mov dword ptr [esi+:Puddle.Mass], 0

        CoolPuddles.set:
            movss [esi+:Puddle.Heat], xmm0
            add esi, :Puddle.Next
            cmp esi, :Puddles.End
            jne :CoolPuddles.next
}


//------------------------------------------------------------------------------
// A soft light that lies flat on the floor, in the middle of the puddle
//------------------------------------------------------------------------------
fnc DrawFlat(x86 esi, x86 eax) \eax,ecx,edx,esi        // puddle, color. xmm3: half its width
{
    movss xmm4, xmm3
    mulss xmm4, [:F.0.3]
    movss xmm0, [esi+:Puddle.X]
    subss xmm0, xmm3
    movss [:Place.From], xmm0
    movss xmm0, [esi+:Puddle.Y]
    subss xmm0, xmm4
    movss [:Place.From+4], xmm0
    addss xmm3, xmm3
    movss [:Place.From+8], xmm3
    addss xmm4, xmm4
    movss [:Place.From+12], xmm4
    movaps xmm0, [:Glow.Whole]
    movaps [:Place.From+16], xmm0
    push eax
    call SetBlend(:Blend.Add)
    pop eax
    call DrawImage(:Image.Glow, :Place.From, eax)
}


//------------------------------------------------------------------------------
fnc DrawPuddles(void) \eax,ecx,edx,esi
{
    mov esi, :Puddles.List

    DrawPuddles.next:
        cmp dword ptr [esi+:Puddle.Mass], 0
        je :DrawPuddles.skip

        movss xmm0, [esi+:Puddle.Heat]      // its light on the floor
        call SetFade()
        movss xmm3, [esi+:Puddle.Size]
        mulss xmm3, [:F.3]
        call DrawFlat(esi, $7028ff40)

        mov ecx, :Puddle.Table
        mov edx, :Goo.Rows
        movss xmm3, [esi+:Puddle.Size]
        movss xmm4, xmm3
        mulss xmm4, [:F.0.3]

        DrawPuddles.row:
            movss xmm0, [ecx]
            mulss xmm0, xmm3
            movss [edx], xmm0
            movss xmm0, [ecx+4]
            mulss xmm0, xmm4
            movss [edx+4], xmm0
            add ecx, 8
            add edx, 8
            cmp edx, :Goo.RowsEnd
            jne :DrawPuddles.row

        movlps xmm0, [esi+:Puddle.X]
        movlps [:Goo.Place], xmm0
        movss xmm0, [esi+:Puddle.Heat]      // visible until it is nearly cold
        mulss xmm0, [:F.3]
        minss xmm0, [:F.1]
        call SetFade()
        call SetBlend(:Blend.Mix)
        call PutGoo(:Puddle.Body, 5)

        movss xmm0, [esi+:Puddle.Heat]      // it glows from the middle, first white, then green
        call SetFade()
        movss xmm3, [esi+:Puddle.Size]
        mulss xmm3, [:F.1.4]
        call DrawFlat(esi, $8030ff50)
        movss xmm0, [esi+:Puddle.Heat]
        mulss xmm0, xmm0
        call SetFade()
        movss xmm3, [esi+:Puddle.Size]
        call DrawFlat(esi, $80c0ffe8)
        movss xmm3, [esi+:Puddle.Size]
        mulss xmm3, [:F.0.7]
        call DrawFlat(esi, $80ffffff)

        DrawPuddles.skip:
            add esi, :Puddle.Next
            cmp esi, :Puddles.End
            jne :DrawPuddles.next

    mov dword ptr [:Pen.Fade], $10000
}


//==============================================================================
// Tables
//==============================================================================

memalign quad

Goo.Table:                                  // of each row, for its height: root, root when stretched,
                                            // length, end, end when stretched; for its width: root,
                                            // neck, end
    hexfloat -0.5
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0

    hexfloat -0.4
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.6
    hexfloat 0
    hexfloat 0

    hexfloat -0.2
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.92
    hexfloat 0
    hexfloat 0

    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat 0

    hexfloat 0
    hexfloat 0.12
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.74
    hexfloat 0.15
    hexfloat 0

    hexfloat 0
    hexfloat 0.3
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.46
    hexfloat 0.4
    hexfloat 0

    hexfloat 0
    hexfloat 0.6
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.2
    hexfloat 0.75
    hexfloat 0

    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.06
    hexfloat 0.95
    hexfloat 0

    hexfloat 0
    hexfloat 0
    hexfloat 0.5
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat -1.6
    hexfloat 0
    hexfloat 0.88
    hexfloat 0.12

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat -1.2
    hexfloat 0
    hexfloat 0.62
    hexfloat 0.33

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat -0.8
    hexfloat 0
    hexfloat 0.32
    hexfloat 0.64

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat -0.4
    hexfloat 0
    hexfloat 0.06
    hexfloat 0.92

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 1

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0.26
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.966

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0.5
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.866

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0.71
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.71

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0.87
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.5

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 0.966
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0.26

    hexfloat 0
    hexfloat 0
    hexfloat 1
    hexfloat 1
    hexfloat 0
    hexfloat 0
    hexfloat 0
    hexfloat 0

Goo.Body:                                   // hot inside, green at the edge
    hexfloat -1
    .word $0828e020
    hexfloat -0.72
    .word $7a30f848
    hexfloat -0.72
    .word $7a30f848
    hexfloat -0.22
    .word $8098ffc4
    hexfloat -0.22
    .word $8098ffc4
    hexfloat 0.16
    .word $8098ffc4
    hexfloat 0.16
    .word $8098ffc4
    hexfloat 0.72
    .word $7a30f848
    hexfloat 0.72
    .word $7a30f848
    hexfloat 1
    .word $0828e020

Goo.Shine:                                  // and hottest a little to the left
    hexfloat -0.5
    .word $0060ff80
    hexfloat -0.18
    .word $48ffffff
    hexfloat -0.18
    .word $48ffffff
    hexfloat 0.2
    .word $0060ff60

Puddle.Table:                               // of each row: half the width, and the height
    hexfloat 0
    hexfloat -1
    hexfloat 0.165
    hexfloat -0.986
    hexfloat 0.325
    hexfloat -0.946
    hexfloat 0.476
    hexfloat -0.879
    hexfloat 0.614
    hexfloat -0.789
    hexfloat 0.736
    hexfloat -0.677
    hexfloat 0.837
    hexfloat -0.547
    hexfloat 0.916
    hexfloat -0.402
    hexfloat 0.969
    hexfloat -0.245
    hexfloat 0.997
    hexfloat -0.083
    hexfloat 0.997
    hexfloat 0.083
    hexfloat 0.969
    hexfloat 0.245
    hexfloat 0.916
    hexfloat 0.402
    hexfloat 0.837
    hexfloat 0.547
    hexfloat 0.736
    hexfloat 0.677
    hexfloat 0.614
    hexfloat 0.789
    hexfloat 0.476
    hexfloat 0.879
    hexfloat 0.325
    hexfloat 0.946
    hexfloat 0.165
    hexfloat 0.986
    hexfloat 0
    hexfloat 1

Puddle.Body:                                // dark, with a brighter edge
    hexfloat -1
    .word $0018c020
    hexfloat -0.93
    .word $7830d848
    hexfloat -0.93
    .word $7830d848
    hexfloat -0.6
    .word $7c083806
    hexfloat -0.6
    .word $7c083806
    hexfloat 0.6
    .word $7c083806
    hexfloat 0.6
    .word $7c083806
    hexfloat 0.93
    .word $7830d848
    hexfloat 0.93
    .word $7830d848
    hexfloat 1
    .word $0018c020

Drips:                                      // x, y, length, size, period
    hexfloat -183
    hexfloat -158
    hexfloat 34
    hexfloat 5.5
    .word 34

    hexfloat -168
    hexfloat -158
    hexfloat 46
    hexfloat 8
    .word 42

    hexfloat -124
    hexfloat -193
    hexfloat 30
    hexfloat 5.5
    .word 33

    hexfloat -96
    hexfloat -193
    hexfloat 40
    hexfloat 7
    .word 38

    hexfloat -73
    hexfloat -158
    hexfloat 32
    hexfloat 6
    .word 35

    hexfloat -57
    hexfloat -158
    hexfloat 48
    hexfloat 8.5
    .word 44

    hexfloat -13
    hexfloat -187
    hexfloat 24
    hexfloat 6
    .word 32

    hexfloat 24
    hexfloat -170
    hexfloat 36
    hexfloat 7
    .word 37

    hexfloat 50
    hexfloat -157
    hexfloat 46
    hexfloat 8
    .word 41

    hexfloat 66
    hexfloat -157
    hexfloat 30
    hexfloat 5.5
    .word 34

    hexfloat 98
    hexfloat -165
    hexfloat 46
    hexfloat 8
    .word 43

    hexfloat 138
    hexfloat -168
    hexfloat 30
    hexfloat 5.5
    .word 33

    hexfloat 158
    hexfloat -165
    hexfloat 42
    hexfloat 7.5
    .word 40

    hexfloat 180
    hexfloat -165
    hexfloat 36
    hexfloat 6.5
    .word 36

DripsEnd:
