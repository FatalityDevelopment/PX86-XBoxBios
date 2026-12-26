/*******************************************************************************
 Animation - numbers

 Angles are in turns: 1 is a full circle.
 ******************************************************************************/

processor x86


//------------------------------------------------------------------------------
// Returns 32 random bits. The same number comes again after 4 billion others.
//------------------------------------------------------------------------------
fnc Random(void) \edx
{
    mov eax, [:Show.Random]
    mov edx, eax
    shl edx, 13
    xor eax, edx
    mov edx, eax
    shr edx, 17
    xor eax, edx
    mov edx, eax
    shl edx, 5
    xor eax, edx
    mov [:Show.Random], eax
}


//------------------------------------------------------------------------------
// Returns a random number from -1 to 1 in xmm0. Changes no other one.
//------------------------------------------------------------------------------
fnc RandomSide(void) \eax
{
    call Random()
    sar eax, 8
    cvtsi2ss xmm0, eax
    mulss xmm0, [:Two.-23]
}


//------------------------------------------------------------------------------
// Returns how far a value is on its way, 0 to 1, in xmm0. Changes xmm1.
//------------------------------------------------------------------------------
fnc Progress(x86 eax, x86 edx, x86 ecx)                 // value, from, length
{
    sub eax, edx
    cvtsi2ss xmm0, eax
    cvtsi2ss xmm1, ecx
    divss xmm0, xmm1
    maxss xmm0, [:F.0]
    minss xmm0, [:F.1]
}


//------------------------------------------------------------------------------
// Slow at both ends: xmm0 = t * t * (3 - 2 * t). Changes xmm1.
//------------------------------------------------------------------------------
fnc Smooth(void)                                        // xmm0: t
{
    movss xmm1, [:F.3]
    subss xmm1, xmm0
    subss xmm1, xmm0
    mulss xmm0, xmm0
    mulss xmm0, xmm1
}


//------------------------------------------------------------------------------
// The cosine and the sine of the angle in xmm0. Changes xmm1 and xmm2.
//------------------------------------------------------------------------------
Direction:
    shufps xmm0, xmm0, $00
    addps xmm0, [:Four.Quarter]


//------------------------------------------------------------------------------
// The sines of the 4 angles in xmm0: a parabola, 8 t - 16 t |t|, bent into a sine.
// Changes xmm1 and xmm2.
//------------------------------------------------------------------------------
Sine:
    movaps xmm1, [:Four.Round]              // to -0.5 to 0.5: whole turns do not matter
    movaps xmm2, xmm0
    addps xmm2, xmm1
    subps xmm2, xmm1
    subps xmm0, xmm2

    movaps xmm1, xmm0
    andps xmm1, [:Four.Absolute]
    movaps xmm2, [:Four.Half]
    subps xmm2, xmm1
    mulps xmm0, xmm2
    mulps xmm0, [:Four.16]

    movaps xmm1, xmm0
    andps xmm1, [:Four.Absolute]
    mulps xmm1, xmm0
    subps xmm1, xmm0
    mulps xmm1, [:Four.Bend]
    addps xmm0, xmm1
    ret


//------------------------------------------------------------------------------
// Returns the sine of one of the swings of Orb.Speeds in xmm0. Changes xmm1, xmm2.
//------------------------------------------------------------------------------
fnc Swing(x86 eax)                                      // number
{
    movss xmm0, [eax*4+:Orb.Phases]
    call :Sine
}


//------------------------------------------------------------------------------
// The size of the way from the middle to the place in xmm0, in xmm1. Keeps xmm0,
// changes xmm2.
//------------------------------------------------------------------------------
Length:
    movaps xmm1, xmm0
    mulps xmm1, xmm1
    movaps xmm2, xmm1
    shufps xmm2, xmm2, $55
    addss xmm1, xmm2
    sqrtss xmm1, xmm1
    ret


//==============================================================================
// Constants
//==============================================================================

memalign quad

Four.Quarter:                               // an angle's cosine is the sine of a quarter turn more
    hexfloat 0.25
    hexfloat 0
    hexfloat 0
    hexfloat 0

Four.Round:                                 // 1.5 * 2 to the power of 23: no room for fractions
    .word $4b400000, $4b400000, $4b400000, $4b400000

Four.Absolute:
    .word $7fffffff, $7fffffff, $7fffffff, $7fffffff

Four.Half:
    hexfloat 0.5
    hexfloat 0.5
    hexfloat 0.5
    hexfloat 0.5

Four.16:
    hexfloat 16
    hexfloat 16
    hexfloat 16
    hexfloat 16

Four.Bend:
    hexfloat 0.225
    hexfloat 0.225
    hexfloat 0.225
    hexfloat 0.225

Two.-23:                                    // 2 to the power of -23
    .word $34000000
