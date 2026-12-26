/*******************************************************************************
 Animation - lightning between two places

 The orb reaches out with it. A strike keeps its shape for a few frames, but always some of
 its corners jump.
 ******************************************************************************/

processor x86

define Strike.Fork          $88             // corners of its fork, after the 17 of the strike
define Strike.JagsEnd       $d0
define Strike.AllJagsEnd    $834e9300       // 5 strikes


//------------------------------------------------------------------------------
fnc InitLightning(void) \ecx,esi
{
    mov esi, :Orb.Bolts
    xor ecx, ecx

    InitLightning.bolt:                     // the first ones strike one after the other
        mov [esi+:Bolt.Age], ecx
        mov dword ptr [esi+:Bolt.Life], 0
        sub ecx, 8
        add esi, :Bolt.Next
        cmp esi, :Orb.BoltsEnd
        jne :InitLightning.bolt

    mov esi, :Strike.Jags

    InitLightning.jag:
        call RandomSide()
        movss [esi], xmm0
        add esi, 4
        cmp esi, :Strike.AllJagsEnd
        jne :InitLightning.jag
}


//------------------------------------------------------------------------------
// One strike from Place.From to Place.To, as bright as SetFade says, and light at both ends
//------------------------------------------------------------------------------
fnc DrawStrike(x86 eax) \eax,ebx,ecx,edx,esi,ebp        // number
{
    inc dword ptr [:Strike.Seen]
    mov [:Strike.Number], eax
    mov edx, eax
    shl edx, 8
    add edx, :Strike.Jags                   // edx = its corners
    mov ebx, edx
    lea ecx, [edx+:Strike.JagsEnd]

    DrawStrike.jag:
        call Random()
        test eax, 3
        jne :DrawStrike.keep

        call RandomPair(ebx)

        DrawStrike.keep:
            add ebx, 8
            cmp ebx, ecx
            jne :DrawStrike.jag

    movlps xmm0, [:Place.From]
    movlps [:Orb.Path], xmm0
    movlps xmm1, [:Place.To]
    movlps [:Orb.Path+$80], xmm1
    subps xmm1, xmm0
    movlps [:Place.Way], xmm1
    movaps xmm0, xmm1
    call :Length
    movss xmm0, xmm1                        // a long one has larger corners
    mulss xmm0, [:F.0.008]
    maxss xmm0, [:F.0.25]
    call BreakPath(:Orb.Path, edx, 64)
    call SetBlend(:Blend.Add)
    mov dword ptr [:Pen.Taper], 1
    call DrawBands(:Orb.Path, 17, :Bands.StrikeGlow, 2)
    call DrawBands(:Orb.Path, 17, :Bands.Strike, 2)

    movlps xmm0, [:Orb.Path+$30]            // a fork from its point 6
    movlps [:Orb.ForkPath], xmm0
    movlps xmm1, [:Place.Way]
    movaps xmm2, xmm1
    mulps xmm2, [:Four.0.34]
    addps xmm0, xmm2
    movss xmm2, [edx]                       // to the side by a corner that nothing else uses
    mulss xmm2, [:F.0.45]
    shufps xmm2, xmm2, $00
    shufps xmm1, xmm1, $e1
    mulps xmm1, [:Four.Left]
    mulps xmm1, xmm2
    subps xmm0, xmm1
    movlps [:Orb.ForkPath+$40], xmm0
    add edx, :Strike.Fork
    movss xmm0, [:F.0.7]
    call BreakPath(:Orb.ForkPath, edx, 32)
    call DrawBands(:Orb.ForkPath, 9, :Bands.ForkGlow, 2)
    call DrawBands(:Orb.ForkPath, 9, :Bands.Fork, 2)
    mov dword ptr [:Pen.Taper], 0

    movlps xmm0, [:Orb.Path+$80]            // light where it strikes
    movss xmm1, [:F.70]
    call DrawGlow($6050ff62)
    movlps xmm0, [:Orb.Path]                // and where it starts
    movss xmm1, [:F.44]
    call DrawGlow($6060ff80)
    movlps xmm0, [:Orb.Path]
    movss xmm1, [:F.26]
    call DrawGlow($6060ff80)
    call DrawOoze()
}


//==============================================================================
// Tables
//==============================================================================

Bands.StrikeGlow:
    hexfloat -11
    .word $0008ff29
    hexfloat 0
    .word $5824ff50
    hexfloat 0
    .word $5824ff50
    hexfloat 11
    .word $0008ff29

Bands.Strike:                               // white in the middle
    hexfloat -2.6
    .word $0048ff7d
    hexfloat 0
    .word $80f8fffc
    hexfloat 0
    .word $80f8fffc
    hexfloat 2.6
    .word $0048ff7d

memalign quad

Four.0.34:
    hexfloat 0.34
    hexfloat 0.34
    hexfloat 0.34
    hexfloat 0.34
