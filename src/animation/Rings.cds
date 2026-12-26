/*******************************************************************************
 Animation - the metal rings of the orb

 Each ring is a solid: a flat oval bent to a circle, that tumbles around the ball and spins
 on itself. Every point gets its light from the way its surface looks at that moment, so the
 shine runs over the metal as it turns. "Around" goes along the ring, "section" goes
 around the oval.
 ******************************************************************************/

processor x86

define Ring.Radius          $00             // row of Rings.Table
define Ring.Tumble          $04             // numbers of the phases that turn it
define Ring.Lean            $08
define Ring.Spin            $0c
define Ring.Metal           $10             // color: red, green, blue
define Ring.Lamps           $20             // color of the lights in it: the same
define Ring.Next            $30

define Face.Out             $00             // row of Rings.Section: place and look of a corner
define Face.Up              $04
define Face.LookOut         $08
define Face.LookUp          $0c
define Face.Next            $10

define Axis.X               $00             // the ring's own axes on the screen, in Rings.Axes
define Axis.Y               $10
define Axis.Z               $20

define Corner.Place         $00             // a corner that MakeCorner has made
define Corner.Color         $08
define Corner.Next          $10
define Corner.Row           $b0             // 11 corners
define Corner.Ring          $2cb0           // 65 rows

define Edge.Corner          $00             // row of Rings.Edges: the outermost corner and
define Edge.Place           $08             // where the soft edge ends; the same at $10 for
define Edge.Next            $20             // the other side
define Edge.Ring            $820


//==============================================================================
// Movement
//==============================================================================

//------------------------------------------------------------------------------
// Turns the rings and makes all their corners, for this frame
//------------------------------------------------------------------------------
fnc UpdateRings(void) \eax,ebx,ecx,edx,esi
{
    xor ecx, ecx

    UpdateRings.ring:
        mov eax, [ecx*4+:Rings.Drop]
        mov [:Rings.Below+4], eax
        imul ebx, ecx, :Ring.Next
        add ebx, :Rings.Table               // ebx = ring
        call TurnRing()
        mov eax, [:Rings.Axes+:Axis.Y+8]    // which half is in front? The depth of the axis Y
        shr eax, 31
        mov [ecx*4+:Rings.Front], eax
        imul esi, ecx, :Corner.Ring
        add esi, :Rings.Corners             // esi = corners
        push esi
        xor edx, edx

        UpdateRings.row:                    // rows around
            call MakeRow()
            add esi, :Corner.Row
            inc edx
            cmp edx, 65
            jne :UpdateRings.row

        pop esi
        imul edx, ecx, :Edge.Ring
        add edx, :Rings.Edges
        call FindEdges()
        inc ecx
        cmp ecx, 2
        jne :UpdateRings.ring
}


//------------------------------------------------------------------------------
// Sets the axes: it leans from side to side while it tumbles
//------------------------------------------------------------------------------
fnc TurnRing(void) \eax,esi                             // ebx: ring
{
    mov esi, :Rings.Axes
    mov eax, [ebx+:Ring.Tumble]
    movss xmm0, [eax*4+:Orb.Phases]
    call :Direction
    movaps xmm3, xmm0                       // xmm3, xmm4 = cosine and sine of the tumbling
    movaps xmm4, xmm0
    shufps xmm3, xmm3, $00
    shufps xmm4, xmm4, $55
    mov eax, [ebx+:Ring.Lean]
    movss xmm0, [eax*4+:Orb.Phases]
    call :Direction

    xorps xmm1, xmm1
    movlhps xmm0, xmm1
    movaps [esi+:Axis.X], xmm0              // X = cos lean, sin lean, 0
    shufps xmm0, xmm0, $e1
    mulps xmm0, [:Four.Left]                // Y = X turned by 90 degrees, tumbled out of the
    movaps xmm1, xmm0                       // screen
    mulps xmm1, xmm3
    xorps xmm2, xmm2
    subps xmm2, xmm1
    movaps [esi+:Axis.Y], xmm2
    movss [esi+:Axis.Y+8], xmm4
    mulps xmm0, xmm4                        // Z = across both
    movaps [esi+:Axis.Z], xmm0
    movss [esi+:Axis.Z+8], xmm3
}


//------------------------------------------------------------------------------
// The corners of the oval at one place of the ring
//------------------------------------------------------------------------------
fnc MakeRow(void) \eax,ebp,esi                          // ebx: ring, esi: corners to write,
{                                                       // edx: row
    cvtsi2ss xmm3, edx
    mulss xmm3, [:F.0.015625]               // xmm3 = turns around
    mov eax, [ebx+:Ring.Spin]               // three lights in the metal run around
    movss xmm0, [eax*4+:Orb.Phases]
    addss xmm0, xmm3
    mulss xmm0, [:F.3]
    call :Sine
    maxss xmm0, [:F.0]
    mulss xmm0, xmm0
    mulss xmm0, xmm0
    mulss xmm0, xmm0
    mulss xmm0, [:Rings.Lit]
    movss [:Rings.Shine], xmm0              // how close one is

    movss xmm0, xmm3
    call :Direction
    movaps xmm7, xmm0
    movaps xmm6, xmm0
    shufps xmm7, xmm7, $00
    shufps xmm6, xmm6, $55
    mulps xmm7, [:Rings.Axes+:Axis.X]
    mulps xmm6, [:Rings.Axes+:Axis.Y]
    addps xmm7, xmm6                        // xmm7 = outward
    movaps xmm6, [:Rings.Axes+:Axis.Z]      // xmm6 = up
    mov ebp, :Rings.Section

    MakeRow.corner:
        call :MakeCorner
        add esi, :Corner.Next
        add ebp, :Face.Next
        cmp ebp, :Rings.Section.end
        jne :MakeRow.corner
}


//------------------------------------------------------------------------------
// Places a corner and gives it its light. Takes the ring in ebx, the corner in esi, the
// face in ebp and the ways of MakeRow in xmm6 and xmm7. Changes eax.
//------------------------------------------------------------------------------
MakeCorner:
    //---------------------------------------------------------------- place
    movss xmm0, [ebx+:Ring.Radius]
    addss xmm0, [ebp+:Face.Out]
    shufps xmm0, xmm0, $00
    mulps xmm0, xmm7
    movss xmm1, [ebp+:Face.Up]
    shufps xmm1, xmm1, $00
    mulps xmm1, xmm6
    addps xmm0, xmm1                        // x, y and z, to the front
    movaps xmm1, xmm0
    shufps xmm1, xmm1, $aa
    movss xmm2, [:F.400]                    // the eye is as far away
    movss xmm3, xmm2
    subss xmm3, xmm1
    divss xmm2, xmm3
    shufps xmm2, xmm2, $00
    mulps xmm0, xmm2
    addps xmm0, [:Rings.Below]
    movlps [esi+:Corner.Place], xmm0


    //---------------------------------------------------------------- where it looks
    movss xmm5, [ebp+:Face.LookOut]         // xmm5 = outward: the lights are on that side
    movaps xmm0, xmm5
    shufps xmm0, xmm0, $00
    mulps xmm0, xmm7
    movss xmm1, [ebp+:Face.LookUp]
    shufps xmm1, xmm1, $00
    mulps xmm1, xmm6
    addps xmm0, xmm1


    //---------------------------------------------------------------- light
    movaps xmm1, xmm0                       // a lamp above on the left
    mulps xmm1, [:Rings.LampLeft]
    movaps xmm2, xmm1
    shufps xmm2, xmm2, $55
    movhlps xmm3, xmm1
    addss xmm1, xmm2
    addss xmm1, xmm3
    maxss xmm1, [:F.0]                      // xmm1 = how much it looks at the lamp
    movss xmm3, xmm1
    mulss xmm3, xmm3
    mulss xmm3, xmm3
    movss xmm4, xmm3
    mulss xmm3, xmm3
    mulss xmm3, xmm4                        // xmm3 = its shine: to the power of 12

    mulps xmm0, [:Rings.LampRight]          // a second one on the right
    movaps xmm2, xmm0
    shufps xmm2, xmm2, $55
    movhlps xmm4, xmm0
    addss xmm0, xmm2
    addss xmm0, xmm4
    maxss xmm0, [:F.0]
    mulss xmm0, xmm0
    mulss xmm0, xmm0
    mulss xmm0, xmm0
    mulss xmm0, xmm0                        // to the power of 16
    mulss xmm0, [:F.0.7]
    addss xmm3, xmm0


    //---------------------------------------------------------------- color
    mulss xmm1, [:F.0.8]                    // the metal: 0.12 to 0.92 of its color
    addss xmm1, [:F.0.12]
    shufps xmm1, xmm1, $00
    mulps xmm1, [ebx+:Ring.Metal]
    mulss xmm3, [:F.210]                    // and white
    shufps xmm3, xmm3, $00
    addps xmm1, xmm3
    xorps xmm2, xmm2
    subss xmm2, xmm5                        // the inner side has the light of the ball
    maxss xmm2, [:F.0]
    mulss xmm2, [:Rings.Lit]
    shufps xmm2, xmm2, $00
    mulps xmm2, [:Rings.BallLight]
    addps xmm1, xmm2
    maxss xmm5, [:F.0]
    mulss xmm5, [:Rings.Shine]
    shufps xmm5, xmm5, $00
    mulps xmm5, [ebx+:Ring.Lamps]
    addps xmm1, xmm5
    minps xmm1, [:Four.255]
    addps xmm1, [:Four.Round]               // the low byte of each one is its number now
    movaps [:Orb.Colors], xmm1
    mov eax, $80
    shl eax, 8
    mov al, [:Orb.Colors+8]
    shl eax, 8
    mov al, [:Orb.Colors+4]
    shl eax, 8
    mov al, [:Orb.Colors]
    mov [esi+:Corner.Color], eax
    ret


//------------------------------------------------------------------------------
// Finds the two rims of a ring as they look on the screen: in each row the corners that are
// farthest to both sides of its way. A second point a bit farther out ends the soft edge.
//------------------------------------------------------------------------------
fnc FindEdges(void) \eax,ebx,ecx,edx,esi,ebp            // esi: corners of the ring, edx: edges
{                                                       // to write
    xor ecx, ecx

    FindEdges.row:                          // the rows before and after; the last row is at the
        lea eax, [esi-:Corner.Row]          // place of the first
        lea ebx, [esi+:Corner.Row]
        test ecx, ecx
        jne :FindEdges.last

        lea eax, [esi+$2b50]                // 63 rows on

        FindEdges.last:
            cmp ecx, 64
            jne :FindEdges.way

            lea ebx, [esi-$2b50]

        FindEdges.way:                      // that of the outer and the inner side
            movlps xmm0, [ebx]
            movlps xmm1, [ebx+$50]
            addps xmm0, xmm1
            movlps xmm1, [eax]
            subps xmm0, xmm1
            movlps xmm1, [eax+$50]
            subps xmm0, xmm1
            call :Length
            maxss xmm1, [:F.0.01]
            shufps xmm1, xmm1, $00
            divps xmm0, xmm1
            shufps xmm0, xmm0, $e1
            mulps xmm0, [:Four.Left]
            movaps xmm7, xmm0               // xmm7 = to the side, 1 long

        movss xmm5, [:F.-100000]            // the farthest to this side and to the other
        movss xmm6, [:F.100000]
        mov eax, esi
        mov ebx, 10

        FindEdges.corner:
            movlps xmm0, [eax+:Corner.Place]
            mulps xmm0, xmm7
            movaps xmm1, xmm0
            shufps xmm1, xmm1, $55
            addss xmm0, xmm1
            comiss xmm0, xmm5
            jbe :FindEdges.other

            movss xmm5, xmm0
            mov [edx+:Edge.Corner], eax

            FindEdges.other:
                comiss xmm0, xmm6
                jae :FindEdges.next

            movss xmm6, xmm0
            mov [edx+$10], eax

            FindEdges.next:
                add eax, :Corner.Next
                dec ebx
                jne :FindEdges.corner

        mulps xmm7, [:Rings.Soft]
        mov eax, [edx+:Edge.Corner]
        movlps xmm0, [eax+:Corner.Place]
        addps xmm0, xmm7
        movlps [edx+:Edge.Place], xmm0
        mov eax, [edx+$10]
        movlps xmm0, [eax+:Corner.Place]
        subps xmm0, xmm7
        movlps [edx+$18], xmm0
        add esi, :Corner.Row
        add edx, :Edge.Next
        inc ecx
        cmp ecx, 65
        jne :FindEdges.row
}


//==============================================================================
// Picture
//==============================================================================

//------------------------------------------------------------------------------
// The halves behind the ball (0) or in front of it (1). The large ring is farther away from
// the ball.
//------------------------------------------------------------------------------
fnc DrawRings(x86 eax) \ecx
{
    mov ecx, eax
    xor ecx, 1
    call DrawRing(eax, ecx)
    xor ecx, 1
    call DrawRing(eax, ecx)
}


//------------------------------------------------------------------------------
fnc DrawRing(x86 eax, x86 ecx) \eax,ebx,ecx,edx,esi,ebp // half, ring
{
    imul esi, ecx, :Corner.Ring
    add esi, :Rings.Corners
    imul ebx, ecx, :Edge.Ring
    add ebx, :Rings.Edges
    cmp eax, [ecx*4+:Rings.Front]
    jne :DrawRing.sides

    add esi, $1600                          // the second half of the ring: 32 rows on
    add ebx, $400

    DrawRing.sides:
        call SetSides(:Sides.Front)
        mov ebp, 10

    DrawRing.face:                          // a strip along the ring for each face
        call BeginShape(0)
        push esi
        mov ecx, 33                         // half a ring

        DrawRing.row:
            movlps xmm0, [esi+:Corner.Place]
            mov eax, [esi+:Corner.Color]
            call :PutPlace
            movlps xmm0, [esi+:Corner.Next]
            mov eax, [esi+$18]
            call :PutPlace
            add esi, :Corner.Row
            dec ecx
            jne :DrawRing.row

        pop esi
        add esi, :Corner.Next
        dec ebp
        jne :DrawRing.face

    call SetSides(:Sides.Both)
    call DrawEdge(ebx)
    add ebx, $10
    call DrawEdge(ebx)
}


//------------------------------------------------------------------------------
// The soft edge along one rim of half a ring: the metal fades out, so no steps show
//------------------------------------------------------------------------------
fnc DrawEdge(x86 ebx) \eax,ebx,ecx,edx,esi              // first row
{
    call BeginShape(0)
    mov ecx, 33

    DrawEdge.row:
        mov esi, [ebx+:Edge.Corner]
        movlps xmm0, [esi+:Corner.Place]
        mov eax, [esi+:Corner.Color]
        call :PutPlace
        movlps xmm0, [ebx+:Edge.Place]
        mov eax, [esi+:Corner.Color]
        and eax, $00ffffff
        call :PutPlace
        add ebx, :Edge.Next
        dec ecx
        jne :DrawEdge.row
}


//==============================================================================
// Tables
//==============================================================================

memalign quad

Rings.Table:
    hexfloat 77                             // steel, near the ball
    .word 5, 6, 7
    hexfloat 160
    hexfloat 166
    hexfloat 158
    hexfloat 0
    hexfloat 80
    hexfloat 200
    hexfloat 20
    hexfloat 0

    hexfloat 91                             // green, outside
    .word 8, 9, 10
    hexfloat 62
    hexfloat 170
    hexfloat 40
    hexfloat 0
    hexfloat 170
    hexfloat 230
    hexfloat 90
    hexfloat 0

Rings.LampLeft:                             // where the lamps are
    hexfloat -0.42
    hexfloat -0.66
    hexfloat 0.62
    hexfloat 0

Rings.LampRight:
    hexfloat 0.75
    hexfloat 0.25
    hexfloat 0.6
    hexfloat 0

Rings.BallLight:
    hexfloat 60
    hexfloat 170
    hexfloat 8
    hexfloat 0

Rings.Soft:                                 // width of the soft edge
    hexfloat 1.4
    hexfloat 1.4
    hexfloat 0
    hexfloat 0


//------------------------------------------------------------------------------
// The oval, 9 wide and 5 thick: out, up, and where it looks: out, up
//------------------------------------------------------------------------------
Rings.Section:
    hexfloat 4.5
    hexfloat 0
    hexfloat 1
    hexfloat 0

    hexfloat 3.64058
    hexfloat 1.46946
    hexfloat 0.60743
    hexfloat 0.79438

    hexfloat 1.39058
    hexfloat 2.37764
    hexfloat 0.17764
    hexfloat 0.9841

    hexfloat -1.39058
    hexfloat 2.37764
    hexfloat -0.17764
    hexfloat 0.9841

    hexfloat -3.64058
    hexfloat 1.46946
    hexfloat -0.60743
    hexfloat 0.79438

    hexfloat -4.5
    hexfloat 0
    hexfloat -1
    hexfloat 0

    hexfloat -3.64058
    hexfloat -1.46946
    hexfloat -0.60743
    hexfloat -0.79438

    hexfloat -1.39058
    hexfloat -2.37764
    hexfloat -0.17764
    hexfloat -0.9841

    hexfloat 1.39058
    hexfloat -2.37764
    hexfloat 0.17764
    hexfloat -0.9841

    hexfloat 3.64058
    hexfloat -1.46946
    hexfloat 0.60743
    hexfloat -0.79438

    hexfloat 4.5
    hexfloat 0
    hexfloat 1
    hexfloat 0
Rings.Section.end:
