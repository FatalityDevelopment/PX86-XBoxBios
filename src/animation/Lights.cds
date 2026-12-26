/*******************************************************************************
 Animation - lights around the orb
 ******************************************************************************/

processor x86


//------------------------------------------------------------------------------
// The light of the orb on the ground
//------------------------------------------------------------------------------
fnc DrawGround(void) \eax,ecx,edx,esi                   // xmm0: how bright
{
    call SetFade()
    call SetBlend(:Blend.Add)
    mov eax, $5838ff4a
    call DrawImage(:Image.Glow, :Ground.Light, eax)
    mov dword ptr [:Pen.Fade], $10000
}


//------------------------------------------------------------------------------
// A soft light in the middle of the orb
//------------------------------------------------------------------------------
fnc DrawHalo(x86 eax)                                   // color. xmm0: how visible, xmm1: size
{
    movss xmm3, xmm1
    call SetFade()
    push eax
    call SetBlend(:Blend.Add)
    pop eax
    xorps xmm0, xmm0
    movss xmm1, xmm3
    call DrawGlow(eax)
    mov dword ptr [:Pen.Fade], $10000
}


//------------------------------------------------------------------------------
// The orb shines brighter while it strikes, and fades slowly
//------------------------------------------------------------------------------
fnc DrawOrbLight(void) \eax
{
    xorps xmm0, xmm0
    cmp dword ptr [:Strike.Seen], 0
    je :DrawOrbLight.fade

    movss xmm0, [:F.0.8]

    DrawOrbLight.fade:
        mov dword ptr [:Strike.Seen], 0
        movss xmm1, [:Strike.Light]
        subss xmm0, xmm1
        mulss xmm0, [:F.0.15]
        addss xmm0, xmm1
        movss [:Strike.Light], xmm0
        comiss xmm0, [:F.0.02]
        jb :DrawOrbLight.end

    movss xmm1, [:F.290]
    call DrawHalo($80808080)

    DrawOrbLight.end:
}


//==============================================================================
// Tables
//==============================================================================

memalign quad

Ground.Light:                               // on the screen: left, top, width, height; in the
    hexfloat -190                           // image
    hexfloat 28
    hexfloat 380
    hexfloat 128
    hexfloat 0
    hexfloat 0
    hexfloat 64
    hexfloat 64
