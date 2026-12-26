/*******************************************************************************
 Animation - bolts that strike in the orb, from its core to its surface

 Each has a life of its own: it waits, strikes in a random direction, jumps about and goes
 out. Two forks leave it on its way.
 ******************************************************************************/

processor x86

define Bolt.Age             $00             // frames
define Bolt.Life            $04
define Bolt.Start           $08             // place
define Bolt.End             $10             // place
define Bolt.Front           $18             // 1 = strikes the near side
define Bolt.Forks           $20             // how far the ends of the two forks are from its own
define Bolt.Jags            $30             // 17 pairs, -1 to 1
define Bolt.ForkJags        $c0             // 9 pairs for each fork
define Bolt.JagsEnd         $148
define Bolt.Next            $180
define Orb.BoltsEnd         $834e8d80       // 9 bolts


//==============================================================================
// Movement
//==============================================================================

fnc MoveBolts(void) \esi
{
    mov esi, :Orb.Bolts

    MoveBolts.next:
        call MoveBolt()
        add esi, :Bolt.Next
        cmp esi, :Orb.BoltsEnd
        jne :MoveBolts.next
}


//------------------------------------------------------------------------------
fnc MoveBolt(void) \eax,ecx,ebx                         // esi: bolt
{
    inc dword ptr [esi+:Bolt.Age]
    js :MoveBolt.end                        // waits

    mov eax, [esi+:Bolt.Age]
    cmp eax, [esi+:Bolt.Life]
    jl :MoveBolt.jags

    call Strike()
    jmp :MoveBolt.end

    MoveBolt.jags:
        lea ebx, [esi+:Bolt.Jags]
        xor ecx, ecx

    MoveBolt.jag:                           // the finer a corner, the more often it jumps:
        call Random()                       // odd ones 10 times of 16, the others 2
        and eax, 15
        test ecx, 1
        je :MoveBolt.even

        sub eax, 8

        MoveBolt.even:
            cmp eax, 2
            jge :MoveBolt.next

        call RandomPair(ebx)

        MoveBolt.next:
            add ebx, 8
            inc ecx
            cmp ecx, 35
            jne :MoveBolt.jag

    call RandomSide()                       // the end creeps over the surface
    addss xmm0, [esi+:Bolt.End]
    movss [esi+:Bolt.End], xmm0
    call RandomSide()
    addss xmm0, [esi+:Bolt.End+4]
    movss [esi+:Bolt.End+4], xmm0

    MoveBolt.end:
}


//------------------------------------------------------------------------------
fnc RandomPair(x86 ebx)                                 // where two numbers from -1 to 1 go
{
    call RandomSide()
    movss [ebx], xmm0
    call RandomSide()
    movss [ebx+4], xmm0
}


//------------------------------------------------------------------------------
// A new bolt in a random direction
//------------------------------------------------------------------------------
fnc Strike(void) \eax,ecx,ebx                           // esi: bolt
{
    call Random()
    mov ecx, eax
    and ecx, 15
    neg ecx
    mov [esi+:Bolt.Age], ecx                // up to a quarter of a second from now
    mov ecx, eax
    shr ecx, 8
    and ecx, 31
    add ecx, 12
    mov [esi+:Bolt.Life], ecx               // 12 to 43 frames
    shr eax, 16
    and eax, 3
    neg eax
    sbb eax, eax
    neg eax
    mov [esi+:Bolt.Front], eax              // 3 of 4 are in front

    call RandomSide()
    call :Direction
    movaps xmm3, xmm0
    addps xmm0, xmm0
    movlps [esi+:Bolt.Start], xmm0          // from the core
    call RandomSide()
    mulss xmm0, [:F.11]
    addss xmm0, [:F.54]
    shufps xmm0, xmm0, $00
    mulps xmm0, xmm3
    movlps [esi+:Bolt.End], xmm0

    lea ebx, [esi+:Bolt.Forks]
    call RandomFork(ebx)
    add ebx, 8
    call RandomFork(ebx)
    lea ebx, [esi+:Bolt.Jags]
    mov ecx, 35

    Strike.jag:
        call RandomPair(ebx)
        add ebx, 8
        dec ecx
        jne :Strike.jag
}


//------------------------------------------------------------------------------
fnc RandomFork(x86 ebx)                                 // x and y to set, -24 to 24
{
    call RandomPair(ebx)
    movlps xmm0, [ebx]
    mulps xmm0, [:Four.24]
    movlps [ebx], xmm0
}


//==============================================================================
// Picture
//==============================================================================

//------------------------------------------------------------------------------
// The bolts that strike the far side (0) or the near one (1)
//------------------------------------------------------------------------------
fnc DrawBolts(x86 eax) \ecx,esi
{
    mov esi, :Orb.Bolts

    DrawBolts.next:
        cmp [esi+:Bolt.Front], eax
        jne :DrawBolts.skip

        mov ecx, [esi+:Bolt.Age]
        test ecx, ecx
        js :DrawBolts.skip

        cmp ecx, [esi+:Bolt.Life]
        jge :DrawBolts.skip

        call DrawBolt()

        DrawBolts.skip:
            add esi, :Bolt.Next
            cmp esi, :Orb.BoltsEnd
            jne :DrawBolts.next
}


//------------------------------------------------------------------------------
fnc DrawBolt(void) \eax,ebx,ecx,edx,ebp                 // esi: bolt
{
    mov eax, [esi+:Bolt.Life]
    sub eax, [esi+:Bolt.Age]
    call Progress(eax, 0, 6)                // goes out in the last frames
    movss xmm3, xmm0
    call RandomSide()                       // and flickers
    andps xmm0, [:Four.Absolute]
    addss xmm0, [:F.1]
    mulss xmm0, [:F.0.5]
    mulss xmm0, xmm3
    cmp dword ptr [esi+:Bolt.Front], 0
    jne :DrawBolt.fade

    mulss xmm0, [:F.0.6]

    DrawBolt.fade:
        mulss xmm0, [:Orb.Fade]
        call SetFade()

    movlps xmm0, [esi+:Bolt.Start]
    movlps [:Orb.Path], xmm0
    movlps xmm0, [esi+:Bolt.End]
    movlps [:Orb.Path+$80], xmm0
    lea edx, [esi+:Bolt.Jags]
    movss xmm0, [:F.1]
    push esi
    call BreakPath(:Orb.Path, edx, 64)
    call DrawBands(:Orb.Path, 17, :Bands.Bolt, 2)
    call DrawBands(:Orb.Path, 17, :Bands.BoltGlow, 2)
    pop esi
    movlps xmm0, [:Orb.Path+40]             // forks from its points 5 and 10
    movlps xmm1, [esi+:Bolt.Forks]
    lea edx, [esi+:Bolt.ForkJags]
    call DrawFork(edx)
    movlps xmm0, [:Orb.Path+80]
    movlps xmm1, [esi+:Bolt.Forks+8]
    lea edx, [esi+:Bolt.ForkJags+72]
    call DrawFork(edx)
}


//------------------------------------------------------------------------------
fnc DrawFork(x86 edx) \esi                  // jags. esi: bolt, xmm0: start, xmm1: end
{
    movlps [:Orb.ForkPath], xmm0
    movlps xmm0, [esi+:Bolt.End]
    mulps xmm0, [:Four.0.8]
    addps xmm0, xmm1
    movlps [:Orb.ForkPath+$40], xmm0
    movss xmm0, [:F.1]
    call BreakPath(:Orb.ForkPath, edx, 32)
    mov dword ptr [:Pen.Taper], 1
    call DrawBands(:Orb.ForkPath, 9, :Bands.ForkGlow, 2)
    call DrawBands(:Orb.ForkPath, 9, :Bands.Fork, 2)
    mov dword ptr [:Pen.Taper], 0
}


//------------------------------------------------------------------------------
// Puts points between the first and the last one: always in the middle of two others, and
// away from there by up to as many pixels as there are steps to them, times the size
//------------------------------------------------------------------------------
fnc BreakPath(x86 esi, x86 edx, x86 ecx) \eax,ebx,ecx,esi,ebp
{                                                       // points, jags, 8 * middle point
    movss xmm4, xmm0                                    // xmm0: size
    mulss xmm4, [:F.0.125]
    lea ebp, [ecx*2]

    BreakPath.step:                         // ecx = step, eax = point: times 8
        cvtsi2ss xmm3, ecx
        mulss xmm3, xmm4
        shufps xmm3, xmm3, $00
        mov eax, ecx

        BreakPath.next:
            lea ebx, [esi+eax]
            sub ebx, ecx
            movlps xmm0, [ebx]
            movlps xmm1, [ebx+ecx*2]
            addps xmm0, xmm1
            mulps xmm0, [:Four.Half]
            movlps xmm1, [edx+eax]
            mulps xmm1, xmm3
            addps xmm0, xmm1
            movlps [ebx+ecx], xmm0
            lea eax, [eax+ecx*2]
            cmp eax, ebp
            jb :BreakPath.next

        shr ecx, 1
        cmp ecx, 4
        jne :BreakPath.step
}


//==============================================================================
// Tables
//==============================================================================

Bands.BoltGlow:
    hexfloat -6.5
    .word $0008ff2b
    hexfloat 0
    .word $5420ff4c
    hexfloat 0
    .word $5420ff4c
    hexfloat 6.5
    .word $0008ff2b

Bands.Bolt:                                 // white in the middle
    hexfloat -1.5
    .word $0040ff75
    hexfloat 0
    .word $80f4fffa
    hexfloat 0
    .word $80f4fffa
    hexfloat 1.5
    .word $0040ff75

Bands.ForkGlow:
    hexfloat -4
    .word $0008ff2b
    hexfloat 0
    .word $3818ff44
    hexfloat 0
    .word $3818ff44
    hexfloat 4
    .word $0008ff2b

Bands.Fork:
    hexfloat -1
    .word $0030ff65
    hexfloat 0
    .word $68d8ffe5
    hexfloat 0
    .word $68d8ffe5
    hexfloat 1
    .word $0030ff65

memalign quad

Four.0.8:
    hexfloat 0.8
    hexfloat 0.8
    hexfloat 0.8
    hexfloat 0.8
