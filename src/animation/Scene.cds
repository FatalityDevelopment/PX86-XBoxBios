/*******************************************************************************
 Animation - what happens after power on

 It begins in the middle of a dark screen: the rings lie flat on the ground below the orb. The
 orb flickers, and they twitch. Then it strikes and stays lit: its lightning grabs the rings,
 pulls them up around it and makes them orbit. The camera, close to the orb until now, pulls
 away: the dark logo comes into sight above the orb, whose lightning strikes it, and it lights
 up from the middle outwards while the camera still moves. The metal melts
 where it hits, and drips to the floor.
 When a program can start, lightning grabs the logo and the orb takes everything in. It swells,
 collapses into a point, and a flash is left.

 The flicker is also in the sound, so both have the same times.
 ******************************************************************************/

processor x86

define Ignite.Full          94              // frames: from here on the orb stays lit
define Ignite.Frames        172             // the logo is there, still dark
define Pull.Start           144             // the camera begins to pull away
define Pull.Frames          96
define Logo.Strike          40              // frames from there on: lightning reaches the logo,
define Logo.Light           48              // and it lights up, at the loudest moment
define Logo.StrikeEnd       96
define Logo.Period          256             // frames from one of the later strikes to the next
define Later.Strike        468             // the first of them: Ignite.Frames+Logo.Strike+Logo.Period
define Logo.StrikeFrames    16              // how long they are there

define Columns.Image        $00             // row of the Columns tables
define Columns.Level        $04             // function: how bright, for frames since the power came
define Columns.Green        $08             // 1: green light, 0: the image's own colors
define Columns.Step         $10             // from one column to the next: x, y, in the image
define Columns.Top          $20             // of the first one: the same
define Columns.Height       $30
define Magnet.Rise          36              // frames until a ring is up
define Magnet.Later         7               // the outer one follows
define Magnet.End           150             // from here on the rings turn as fast as always
define Show.Least           384             // it lasts at least so long. Its sound has ended then
define Show.Dark            74              // frames from the first pull until all is dark
define Collapse.In          26              // frames: the orb falls into itself
define Collapse.Fall        28
define Collapse.Point       54              // it is a point; the flash
define Show.Protect         $04             // its memory can be read and written
define Show.MaxSteps        4               // if the GPU is late


//==============================================================================
// Thread
//==============================================================================

RunShow:                                    // Context
    push :Show.Protect
    push 0
    push :Show.Last
    push :Show.First
    push :Show.MemorySize
    call :MmAllocateContiguousMemoryEx
    cmp eax, :Show.Memory
    jne :RunShow.end

    mov edi, :Show.Variables
    xor eax, eax
    mov ecx, $4000                          // Show.VariablesSize, in words
    rep stosd
    call UnpackImages()
    call MakeSound()
    call InitOrb()
    call SetupGpu()
    call StartSound()
    mov eax, [:K.Frames]
    mov [:Show.Blanks], eax
    mov ebx, 1

    RunShow.next:
        call UpdateScene()
        dec ebx
        jne :RunShow.next

    call BeginPicture()
    call DrawScene()
    call EndPicture(edi)
    call ShowPicture()
    mov ebx, 1                              // a step for each vertical blank
    cmp dword ptr [:Show.Leaving], :Show.Dark+2 // both pictures are dark
    jae :RunShow.stop
    cmp eax, ebx
    jb :RunShow.next

    mov ebx, :Show.MaxSteps
    cmp eax, ebx
    ja :RunShow.next

    mov ebx, eax
    jmp :RunShow.next

    RunShow.stop:
        call StopGpu()
        call StopSound()
        push :Show.Memory
        call :MmFreeContiguousMemory

    RunShow.end:                            // the program can start
        push 0
        push 0
        push :K.ShowEnd
        call :KeSetEvent
        push 0
        call :PsTerminateSystemThread


//==============================================================================
// Movement
//==============================================================================

//------------------------------------------------------------------------------
// One frame further
//------------------------------------------------------------------------------
fnc UpdateScene(void) \eax,ebx,ecx,edx,esi,edi,ebp
{
    inc dword ptr [:Show.Frame]
    cmp dword ptr [:Show.Leaving], 0
    jne :UpdateScene.quiet
    mov eax, [:Show.Frame]
    sub eax, :Later.Strike
    jb :UpdateScene.quiet
    test eax, :Logo.Period-1
    jne :UpdateScene.quiet

    call PlaySound(:Sound.ZapList-$80000000, 0)

    UpdateScene.quiet:
    cmp dword ptr [:Show.Frame], :Show.Least
    jb :UpdateScene.move
    cmp dword ptr [:K.Launch], :Launch.Loaded
    jne :UpdateScene.move

    inc dword ptr [:Show.Leaving]
    cmp dword ptr [:Show.Leaving], 1
    jne :UpdateScene.move

    call PlaySound(:Sound.VacuumList-$80000000, 1)

    UpdateScene.move:
    call UpdateLight()
    call UpdatePlasma()
    call MoveRings()
    call UpdateOrb()
}


//------------------------------------------------------------------------------
// The light jumps up with the flicker, and goes out like a hot wire
//------------------------------------------------------------------------------
fnc UpdateLight(void) \eax,ecx
{
    mov eax, [:Show.Frame]
    mov ecx, :Power.Flicker
    xorps xmm3, xmm3

    UpdateLight.row:
        cmp eax, [ecx]
        jb :UpdateLight.found

        movss xmm3, [ecx+4]
        add ecx, 8
        cmp ecx, :Power.Flicker.end
        jne :UpdateLight.row

    UpdateLight.found:
        cmp eax, :Ignite.Full
        jae :UpdateLight.set

    call RandomSide()                       // never quite the same
    andps xmm0, [:Four.Absolute]
    mulss xmm0, [:F.0.3]
    movss xmm1, [:F.1]
    subss xmm1, xmm0
    mulss xmm3, xmm1

    UpdateLight.set:
        movss xmm0, xmm3
        subss xmm0, [:Show.Light]
        mulss xmm0, [:F.0.28]
        addss xmm0, [:Show.Light]
        maxss xmm0, xmm3
        movss [:Show.Light], xmm0
}

Power.Flicker:                              // from this frame on: how bright. 1 at Ignite.Full
    .word 12
    hexfloat 0.35
    .word 15
    hexfloat 0.03
    .word 30
    hexfloat 0.5
    .word 34
    hexfloat 0.06
    .word 37
    hexfloat 0.6
    .word 42
    hexfloat 0.03
    .word 58
    hexfloat 0.7
    .word 61
    hexfloat 0.15
    .word 64
    hexfloat 0.8
    .word 70
    hexfloat 0.25
    .word 73
    hexfloat 0.9
    .word 78
    hexfloat 0.2
    .word 82
    hexfloat 0.5
    .word 90
    hexfloat 0.3
    .word 94
    hexfloat 1
Power.Flicker.end:


//------------------------------------------------------------------------------
// Until the orb stays lit the rings lie on the ground and only twitch with the flicker. Then
// they rise. Their turning starts from there, much faster than usual at first; UpdateOrb adds
// the usual speed, this function what is missing or more.
//------------------------------------------------------------------------------
fnc MoveRings(void) \eax,ecx,edx
{
    mov eax, [:Show.Frame]
    cmp eax, :Ignite.Full
    jae :MoveRings.up

    call Progress(eax, 0, 30)               // a trace of them shows without any light
    mulss xmm0, [:F.0.16]
    movss [:Rings.Least], xmm0
    call LayRing(0)
    call LayRing(1)
    return

    MoveRings.up:
        mov dword ptr [:Rings.Least], 0
        cmp dword ptr [:Show.Magnet], :Magnet.End
        jae :MoveRings.end

    inc dword ptr [:Show.Magnet]
    mov eax, [:Show.Magnet]
    call RaiseRing(0, eax)
    mov eax, [:Show.Magnet]
    sub eax, :Magnet.Later
    call RaiseRing(1, eax)

    mov eax, [:Show.Magnet]                 // xmm3 = times the usual speed, less 1
    call Progress(eax, 0, 24)
    movss xmm3, xmm0
    mov eax, :Magnet.End
    sub eax, [:Show.Magnet]
    call Progress(eax, 0, :Magnet.End-24)
    mulss xmm0, xmm0
    mulss xmm0, [:F.9]
    addss xmm0, [:F.1]
    mulss xmm3, xmm0
    subss xmm3, [:F.1]
    mov ecx, 5                              // Orb.Speeds of both rings

    MoveRings.speed:
        movss xmm0, [ecx*4+:Orb.Speeds]
        mulss xmm0, xmm3
        addss xmm0, [ecx*4+:Orb.Phases]
        movss [ecx*4+:Orb.Phases], xmm0
        inc ecx
        cmp ecx, 11
        jne :MoveRings.speed

    MoveRings.end:
}


//------------------------------------------------------------------------------
fnc RaiseRing(x86 ecx, x86 eax)                         // ring, frames since it began
{
    push ecx
    call Progress(eax, 2, :Magnet.Rise)
    pop ecx
    call Smooth()
    movss xmm1, [:F.1]
    subss xmm1, xmm0
    mulss xmm1, [:F.86]
    movss [ecx*4+:Rings.Drop], xmm1
}


//------------------------------------------------------------------------------
// Puts a ring on the ground, 86 below the middle of the orb. The brighter the orb, the more
// it shakes and hops.
//------------------------------------------------------------------------------
fnc LayRing(x86 ecx) \eax                               // ring
{
    lea eax, [ecx+ecx*2]                    // tumble, lean and spin of the ring: from phase 5
    call RandomSide()
    mulss xmm0, [:Show.Light]
    mulss xmm0, [:F.0.012]
    addss xmm0, [:F.0.1914]                 // it lies flat, seen from here
    movss [eax*4+:Orb.Phases+20], xmm0
    call RandomSide()
    mulss xmm0, [:Show.Light]
    mulss xmm0, [:F.0.01]
    movss [eax*4+:Orb.Phases+24], xmm0
    call RandomSide()
    andps xmm0, [:Four.Absolute]
    mulss xmm0, [:Show.Light]
    mulss xmm0, [:F.9]
    movss xmm1, [:F.86]
    subss xmm1, xmm0
    movss [ecx*4+:Rings.Drop], xmm1
}


//==============================================================================
// Pictures
//==============================================================================

fnc DrawScene(void) \eax
{
    mov eax, [:Show.Frame]
    sub eax, :Ignite.Frames
    jb :DrawScene.ignition

    call DrawLogoScene(eax)
    return

    DrawScene.ignition:
        call DrawIgnition()
}


//------------------------------------------------------------------------------
// The camera: close to the orb, then farther away with the logo above it
//------------------------------------------------------------------------------
fnc SetView(void) \eax,ecx,edx
{
    mov eax, [:Show.Frame]
    call Progress(eax, :Pull.Start, :Pull.Frames)
    call Smooth()
    movss xmm2, [:F.1]
    subss xmm2, xmm0                        // xmm2 = the way that is left
    movss xmm1, xmm2
    mulss xmm1, [:F.0.95]
    addss xmm1, [:F.1.05]
    shufps xmm2, xmm2, $00
    movaps xmm0, [:Near.Middle]
    subps xmm0, [:Far.Middle]
    mulps xmm0, xmm2
    addps xmm0, [:Far.Middle]
    call SetCamera()
}


//------------------------------------------------------------------------------
fnc DrawIgnition(void) \eax,ebx,ecx,edx,esi,ebp
{
    call SetView()
    mov ebp, [:Show.Frame]
    movss xmm0, [:Show.Light]               // the light around it
    mulss xmm0, [:F.0.5]
    movss xmm1, [:F.330]
    call DrawHalo($6030ff42)
    movss xmm0, [:Show.Light]
    call DrawGround()
    call DrawPuddles()
    movss xmm0, [:Show.Light]
    call DrawOrb()

    movss xmm0, [:Show.Light]               // sparks jump off while it is bright
    comiss xmm0, [:F.0.45]
    jb :DrawIgnition.flash

    call SetFade()
    mov ebx, ebp                            // each one is there for 4 frames
    shr ebx, 2
    cmp ebp, 112
    jae :DrawIgnition.rings

    call StrikeAround(0, ebx)
    cmp ebp, 60
    jb :DrawIgnition.rings

    lea ecx, [ebx+40]
    call StrikeAround(1, ecx)

    DrawIgnition.rings:                     // until they are up
        cmp ebp, :Ignite.Full+32
        jae :DrawIgnition.flash

    lea ecx, [ebx+200]
    call StrikeRing(4, ecx, 1)
    cmp ebp, :Ignite.Full
    jb :DrawIgnition.flash

    lea ecx, [ebx+80]
    call StrikeRing(2, ecx, 0)
    lea ecx, [ebx+121]
    call StrikeRing(3, ecx, 1)

    DrawIgnition.flash:
        cmp ebp, :Ignite.Full
        jb :DrawIgnition.end

    mov eax, :Ignite.Full+30
    sub eax, ebp
    call Progress(eax, 0, 30)
    mulss xmm0, xmm0
    movss xmm1, [:F.520]
    call DrawHalo($8058ff78)

    DrawIgnition.end:
        call DrawDrops()
        call DrawOrbLight()
}


//------------------------------------------------------------------------------
// The direction with a number, in xmm0. The same number is always the same one.
//------------------------------------------------------------------------------
fnc WayAround(x86 ecx)                                  // number
{
    cvtsi2ss xmm0, ecx
    mulss xmm0, [:F.0.381966]               // turns: never the same direction again
    call :Direction
}


//------------------------------------------------------------------------------
// A strike from the orb into the dark
//------------------------------------------------------------------------------
fnc StrikeAround(x86 eax, x86 ecx)                      // number of the strike, of the direction
{
    call WayAround(ecx)
    movaps xmm1, xmm0
    mulps xmm0, [:Four.62]                  // its surface
    movlps [:Place.From], xmm0
    mulps xmm1, [:Four.112]
    movlps [:Place.To], xmm1
    call DrawStrike(eax)
}


//------------------------------------------------------------------------------
// A strike from the orb to one of the rings, as long as they are below it. The metal melts.
//------------------------------------------------------------------------------
fnc StrikeRing(x86 eax, x86 ecx, x86 edx)               // number of the strike, of the direction,
{                                                       // ring
    call WayAround(ecx)
    imul ecx, edx, :Ring.Next
    movss xmm1, [ecx+:Rings.Table+:Ring.Radius]
    shufps xmm1, xmm1, $00
    mulps xmm0, xmm1
    mulps xmm0, [:Ground.Flat]
    movss xmm1, [edx*4+:Rings.Drop]
    shufps xmm1, xmm1, $00
    mulps xmm1, [:Ground.Down]
    addps xmm0, xmm1
    movlps [:Place.To], xmm0
    call MeltRing(eax)
    movlps xmm0, [:Place.To]
    call :Length
    movss xmm2, [:F.60]                     // from the surface of the ball
    divss xmm2, xmm1
    shufps xmm2, xmm2, $00
    mulps xmm0, xmm2
    movlps [:Place.From], xmm0
    call DrawStrike(eax)
}


//------------------------------------------------------------------------------
// The orb strikes the logo above it, which stays lit
//------------------------------------------------------------------------------
fnc DrawLogoScene(x86 eax) \eax,ebx,ecx,edx,esi         // frames since it began
{
    mov ebx, eax
    call SetView()
    call StartVacuum()
    movaps xmm0, [:Logo.Place]              // the same camera, from the middle of the logo
    mulps xmm0, [:Pen.Scale]
    addps xmm0, [:Pen.Shift]
    movaps xmm1, [:Pen.Scale]
    call SetCamera()
    mov dword ptr [:Pen.Fade], $10000
    call DrawLogo(ebx)
    call SetView()
    mov eax, 24                             // the light on the ground stays behind
    sub eax, ebx
    jle :DrawLogoScene.orb

    call Progress(eax, 0, 24)
    call DrawGround()

    DrawLogoScene.orb:
        call DrawPuddles()
        mov dword ptr [:Pen.Vacuum], 0
        mov eax, [:Show.Leaving]
        test eax, eax
        jne :DrawLogoScene.leave

        movss xmm0, [:F.1]
        call DrawOrb()
        call DrawDrips()
        cmp ebx, :Logo.Strike
        jb :DrawLogoScene.end

    mov ecx, ebx                            // each strike is there for 4 frames
    shr ecx, 2
    cmp ebx, :Logo.StrikeEnd
    jae :DrawLogoScene.later

    call StrikeLogo(0, ecx)
    add ecx, 5
    call StrikeLogo(2, ecx)
    add ecx, 3
    call StrikeLogo(3, ecx)
    jmp :DrawLogoScene.end

    DrawLogoScene.later:                    // now and then it gets some more
        lea eax, [ebx-:Logo.Strike]
        and eax, :Logo.Period-1
        cmp eax, :Logo.StrikeFrames
        jae :DrawLogoScene.end

        call StrikeLogo(0, ecx)

    DrawLogoScene.end:
        call DrawDrops()
        call DrawOrbLight()
        return

    DrawLogoScene.leave:
        push ebx
        call DrawCollapse(eax)
        pop ebx
        call StartVacuum()
        call DrawDrips()
        call DrawDrops()
        mov ecx, ebx
        shr ecx, 2
        cmp dword ptr [:Show.Leaving], :Collapse.In
        jae :DrawLogoScene.gone

        call StrikeLogo(0, ecx)
        add ecx, 5
        call StrikeLogo(2, ecx)
        add ecx, 3
        call StrikeLogo(3, ecx)

    DrawLogoScene.gone:
        mov dword ptr [:Pen.Vacuum], 0
}


//==============================================================================
// The end
//==============================================================================

//------------------------------------------------------------------------------
// From here on all places are pulled to the orb, until Pen.Vacuum is 0
//------------------------------------------------------------------------------
fnc StartVacuum(void)
{
    cvtsi2ss xmm0, dword ptr [:Show.Leaving]
    movss [:Pen.Vacuum], xmm0
}


//------------------------------------------------------------------------------
// The orb swells while it takes everything in, then falls into itself and drags lightning
// along. A flash is left, with a line of light through it.
//------------------------------------------------------------------------------
fnc DrawCollapse(x86 ebx) \eax,ecx,edx,esi,ebp          // frames since it began
{
    cmp ebx, :Collapse.Point
    jae :DrawCollapse.flash

    call Progress(ebx, :Collapse.In, :Collapse.Fall)
    movss [:Collapse.Fallen], xmm0
    call Progress(ebx, 0, :Collapse.In)
    mulss xmm0, [:F.0.12]
    addss xmm0, [:F.1]
    movss xmm1, [:Collapse.Fallen]
    movss xmm2, xmm1
    mulss xmm2, xmm1
    mulss xmm2, xmm1
    mulss xmm2, [:F.1.1]                    // a little of it is left for the flash
    subss xmm0, xmm2
    mulss xmm0, [:F.1.05]
    movss xmm1, xmm0
    movaps xmm0, [:Far.Middle]
    call SetCamera()
    movss xmm0, [:F.1]
    call DrawOrb()
    call SetView()

    movss xmm0, [:Collapse.Fallen]          // the core gets hot
    movss xmm2, xmm0
    mulss xmm2, [:F.220]
    movss xmm1, [:F.300]
    subss xmm1, xmm2
    mulss xmm0, [:F.0.9]
    call DrawHalo($8060ff80)

    mov ebp, ebx                            // each strike is there for 4 frames
    shr ebp, 2
    call StrikeInto(1, ebp)
    lea ecx, [ebp+30]
    call StrikeInto(4, ecx)
    cmp ebx, :Collapse.In
    jb :DrawCollapse.end

    lea ecx, [ebp+60]
    call StrikeInto(0, ecx)
    lea ecx, [ebp+90]
    call StrikeInto(2, ecx)
    return

    DrawCollapse.flash:
        mov eax, :Collapse.Point+18
        sub eax, ebx
        jle :DrawCollapse.end

    call Progress(eax, 0, 18)
    mulss xmm0, xmm0
    movss [:Collapse.Fallen], xmm0          // what is left of the flash
    movss xmm1, xmm0
    mulss xmm1, [:F.360]
    call DrawHalo($8058ff78)

    movss xmm0, [:Collapse.Fallen]
    call SetFade()
    movss xmm1, xmm0
    mulss xmm1, [:F.620]
    mulss xmm0, [:F.16]
    unpcklps xmm1, xmm0                     // width and height
    movlps [:Place.From+8], xmm1
    mulps xmm1, [:Four.Half]
    xorps xmm0, xmm0
    subps xmm0, xmm1
    movlps [:Place.From], xmm0
    movaps xmm0, [:Glow.Whole]
    movaps [:Place.From+16], xmm0
    call SetBlend(:Blend.Add)
    call DrawImage(:Image.Glow, :Place.From, $8080ffa0)
    mov dword ptr [:Pen.Fade], $10000

    DrawCollapse.end:
}


//------------------------------------------------------------------------------
// A strike from the dark into the orb. The further the orb has fallen, the nearer it starts.
//------------------------------------------------------------------------------
fnc StrikeInto(x86 eax, x86 ecx)                        // number of the strike, of the direction
{
    mov dword ptr [:Pen.Fade], $10000
    call WayAround(ecx)
    movss xmm1, [:F.1]
    subss xmm1, [:Collapse.Fallen]
    movss xmm2, xmm1
    mulss xmm1, [:F.200]
    addss xmm1, [:F.24]
    shufps xmm1, xmm1, $00
    mulps xmm1, xmm0
    movlps [:Place.From], xmm1
    mulss xmm2, [:F.46]
    shufps xmm2, xmm2, $00
    mulps xmm2, xmm0
    movlps [:Place.To], xmm2
    call DrawStrike(eax)
}


//------------------------------------------------------------------------------
// A strike from the upper side of the orb to the logo
//------------------------------------------------------------------------------
fnc StrikeLogo(x86 eax, x86 ecx)                        // number of the strike, of its place.
{                                                       // ebx: frames since the logo is there
    cvtsi2ss xmm3, ecx
    mulss xmm3, [:F.0.381966]
    cvtss2si edx, xmm3
    cvtsi2ss xmm0, edx
    subss xmm3, xmm0                        // -0.5 to 0.5
    push eax
    push ecx
    call Progress(ebx, :Logo.Strike, 40)    // farther outwards, like the power
    pop ecx
    pop eax
    mulss xmm0, [:F.300]
    mulss xmm3, xmm0
    cmp ebx, :Logo.Light
    jb :StrikeLogo.dark

    call HeatLogo()

    StrikeLogo.dark:
    movss xmm0, xmm3
    movss xmm1, [:F.-184]                   // the letters
    unpcklps xmm0, xmm1
    movlps [:Place.To], xmm0
    call :Length
    movss xmm2, [:F.60]                     // from the surface of the ball
    divss xmm2, xmm1
    shufps xmm2, xmm2, $00
    mulps xmm0, xmm2
    movlps [:Place.From], xmm0
    call DrawStrike(eax)
}


//------------------------------------------------------------------------------
// The logo is dark metal until the lightning reaches it. The power runs through it from the
// middle outwards, with green light behind it, and the orb feeds it from then on.
//------------------------------------------------------------------------------
fnc DrawLogo(x86 ebx) \eax,ebx,ecx,edx,esi,ebp          // frames since it is there
{
    call Progress(ebx, 0, 30)
    mulss xmm0, [:F.0.08]
    movss [:Logo.Dark], xmm0
    sub ebx, :Logo.Light
    call SetBlend(:Blend.Add)
    call DrawColumns(:Columns.Halo)
    call SetBlend(:Blend.Mix)
    call DrawColumns(:Columns.Metal)
    call SetBlend(:Blend.Add)
    call DrawColumns(:Columns.Flash)
}


//------------------------------------------------------------------------------
// An image in 16 columns, each as bright as the power in it. ebx: frames since the first one
// has it.
//------------------------------------------------------------------------------
fnc DrawColumns(x86 ebp) \eax,ecx,edx,esi,ebp           // row of the Columns tables
{
    mov ecx, [ebp+:Columns.Image]
    call BeginShape(ecx)
    xor ecx, ecx

    DrawColumns.next:
        lea eax, [ecx-8]                    // steps from the middle, 3 frames each
        mov edx, eax
        sar edx, 31
        xor eax, edx
        sub eax, edx
        imul eax, eax, -3
        add eax, ebx                        // eax = frames since the power is here
        call dword ptr [ebp+:Columns.Level]
        mulss xmm0, [:F.128]
        cvttss2si eax, xmm0
        mov edx, eax
        imul eax, eax, $00010101
        test dword ptr [ebp+:Columns.Green], 1
        je :DrawColumns.put

        mov eax, edx                        // green: 5/8 red, 1/4 blue
        shl eax, 8
        mov esi, edx
        shr esi, 2
        shl esi, 16
        or eax, esi
        lea esi, [edx+edx*4]
        shr esi, 3
        or eax, esi

        DrawColumns.put:
            or eax, $80000000
            mov esi, eax

        cvtsi2ss xmm3, ecx
        shufps xmm3, xmm3, $00
        mulps xmm3, [ebp+:Columns.Step]     // to the side on the screen, and in the image
        addps xmm3, [ebp+:Columns.Top]
        movaps xmm0, xmm3
        movhlps xmm1, xmm3
        call :PutTexel
        addps xmm3, [ebp+:Columns.Height]
        movaps xmm0, xmm3
        movhlps xmm1, xmm3
        mov eax, esi
        call :PutTexel
        inc ecx
        cmp ecx, 17
        jne :DrawColumns.next
}


//------------------------------------------------------------------------------
// How bright something is, in xmm0, eax frames after the power arrives. Changes eax, edx,
// xmm1, xmm2.
//------------------------------------------------------------------------------
Level.Metal:                                // it flickers before it stays lit
    movss xmm0, [:Logo.Dark]
    test eax, eax
    js :Level.end

    movss xmm0, [:F.1]
    cmp eax, 24
    jae :Level.end

    mov edx, $00fb3b1b                      // a bit for each frame: on or off
    bt edx, eax
    jc :Level.end

    movss xmm0, [:F.0.3]

    Level.end:
        ret


//------------------------------------------------------------------------------
Level.Halo:                                 // as bright as the metal, more with each strike
    xorps xmm0, xmm0
    test eax, eax
    js :Level.end

    push eax
    call :Level.Metal
    pop eax
    mulss xmm0, [:F.0.55]
    movss xmm3, xmm0
    call :Level.Flash
    addss xmm0, xmm3
    mov eax, 20                             // the vacuum takes it first
    sub eax, [:Show.Leaving]
    cvtsi2ss xmm1, eax
    mulss xmm1, [:F.0.07]
    maxss xmm1, [:F.0]
    minss xmm1, [:F.1]
    mulss xmm0, xmm1
    ret


//------------------------------------------------------------------------------
Level.Flash:                                // when the power arrives, and weaker after each of
    xorps xmm0, xmm0                        // the later strikes
    test eax, eax
    js :Level.end

    movss xmm2, [:F.1]
    cmp eax, 30
    jb :Level.fade

    and eax, :Logo.Period-1
    movss xmm2, [:F.0.45]

    Level.fade:
        mov edx, 30
        sub edx, eax
        jle :Level.end

    cvtsi2ss xmm0, edx
    mulss xmm0, [:F.0.033333]
    mulss xmm0, xmm0
    mulss xmm0, xmm2
    ret


//==============================================================================
// Tables
//==============================================================================

memalign quad

Near.Middle:                                // of the orb while it lights up, twice as large
    hexfloat 320
    hexfloat 205
    hexfloat 0
    hexfloat 0

Far.Middle:                                 // and in the end, 1.05 times
    hexfloat 320
    hexfloat 345
    hexfloat 0
    hexfloat 0

Logo.Place:                                 // from the middle of the orb
    hexfloat 0
    hexfloat -210
    hexfloat 0
    hexfloat 0

Columns.Metal:
    .word :Image.Logo, :Level.Metal, 0, 0
    hexfloat 26.875
    hexfloat 0
    hexfloat 32
    hexfloat 0

    hexfloat -215
    hexfloat -60.5
    hexfloat 0
    hexfloat 0

    hexfloat 0
    hexfloat 121
    hexfloat 0
    hexfloat 144

Columns.Flash:
    .word :Image.Logo, :Level.Flash, 1, 0
    hexfloat 26.875
    hexfloat 0
    hexfloat 32
    hexfloat 0

    hexfloat -215
    hexfloat -60.5
    hexfloat 0
    hexfloat 0

    hexfloat 0
    hexfloat 121
    hexfloat 0
    hexfloat 144

Columns.Halo:
    .word :Image.Halo, :Level.Halo, 1, 0
    hexfloat 36.953125
    hexfloat 0
    hexfloat 8
    hexfloat 0

    hexfloat -295.625
    hexfloat -141.09375
    hexfloat 0
    hexfloat 0

    hexfloat 0
    hexfloat 282.1875
    hexfloat 0
    hexfloat 64

Ground.Flat:                                // a ring on the ground, as it looks from here
    hexfloat 1
    hexfloat 0.37
    hexfloat 0
    hexfloat 0

Ground.Down:
    hexfloat 0
    hexfloat 1
    hexfloat 0
    hexfloat 0

Four.62:
    hexfloat 62
    hexfloat 62
    hexfloat 62
    hexfloat 62

Four.112:
    hexfloat 112
    hexfloat 112
    hexfloat 112
    hexfloat 112
