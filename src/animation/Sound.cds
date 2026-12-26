/*******************************************************************************
 Animation - its sound

 Both sounds are decoded and mixed before the first picture. The sound chip then plays them
 from memory by itself, 48000 pairs of samples a second. A third one is for each later strike,
 one for the vacuum at the end, and one for the power that fails instead.
 ******************************************************************************/

processor x86

define Sound.Second         $8343a820       // 137736 pairs on: Ignite.Frames at 59.94 a second
define Sound.Samples        615084          // to the end of the last sound
define Sound.ZapSamples     57540
define Sound.VacuumSamples  118524
define Sound.FailureSamples 220748
define Sound.Codec          $fec00000
define Sound.Chip           $fec00110       // the channel of the speakers
define Sound.Control        $fec0011b
define Sound.Link           $fec0012c
define Sound.Status         $fec00130


//==============================================================================
// Playing
//==============================================================================

fnc StartSound(void) \eax,ecx,edx,edi
{
    mov dword ptr [:Sound.Link], 2          // the codec wakes up
    mov ecx, 100000

    StartSound.wait:
        mov eax, [:Sound.Status]
        test eax, $100
        jne :StartSound.ready

        dec ecx
        jne :StartSound.wait

    jmp :StartSound.end                     // there is none

    StartSound.ready:
        mov word ptr [:Sound.Codec+2], 0    // full volume
        mov word ptr [:Sound.Codec+$18], 0
        mov byte ptr [:Sound.Control], 2

    call ListPieces(:Sound.ZapList, :Show.Zap-$80000000, :Sound.ZapSamples)
    call ListPieces(:Sound.VacuumList, :Show.Vacuum-$80000000, :Sound.VacuumSamples)
    call ListPieces(:Sound.FailureList, :Show.Failure-$80000000, :Sound.FailureSamples)
    call ListPieces(:Sound.List, :Show.Sound-$80000000, :Sound.Samples)
    wbinvd                                  // the chip does not see the processor's cache
    mov dword ptr [:Sound.Chip], :Sound.List-$80000000
    mov [:Sound.Chip+5], cl                 // the last piece
    mov byte ptr [:Sound.Control], 1

    StartSound.end:
}


//------------------------------------------------------------------------------
// The chip takes a sound in pieces of up to 65532 samples. Returns the number of the last one in
// ecx.
//------------------------------------------------------------------------------
fnc ListPieces(x86 edi, x86 eax, x86 edx)               // list, physical address, samples
{
    mov ecx, -1

    ListPieces.next:
        mov [edi], eax
        mov dword ptr [edi+4], $fffc
        inc ecx
        cmp edx, $fffc
        jbe :ListPieces.last

        add eax, $1fff8
        add edi, 8
        sub edx, $fffc
        jmp :ListPieces.next

    ListPieces.last:
        mov [edi+4], edx
}


//------------------------------------------------------------------------------
// Another sound, instead of what is heard now
//------------------------------------------------------------------------------
fnc PlaySound(x86 eax, x86 edx) \ecx                    // physical address of its pieces, the last one
{
    call StopSound()
    mov ecx, 100000

    PlaySound.wait:                           // until it has forgotten them
        test byte ptr [:Sound.Control], 2
        je :PlaySound.ready

        dec ecx
        jne :PlaySound.wait

    PlaySound.ready:
        mov [:Sound.Chip], eax
        mov [:Sound.Chip+5], dl
        mov byte ptr [:Sound.Control], 1
}


//------------------------------------------------------------------------------
fnc StopSound(void)
{
    mov byte ptr [:Sound.Control], 0
    mov byte ptr [:Sound.Control], 2        // forgets the pieces
}


//==============================================================================
// Decoding
//==============================================================================

fnc MakeSound(void) \eax,ebx,ecx,edx,esi,edi,ebp
{
    mov edi, :Show.Sound
    xor eax, eax
    mov ecx, $4c000                          // Show.SoundSize, in words
    rep stosd
    call AddSound(:File.Ignite, :File.IgniteSize, :Show.Sound, 60211)
    call AddSound(:File.Boot, :File.BootSize, :Sound.Second, 43691)
    mov edi, :Show.Zap
    xor eax, eax
    mov ecx, $8000
    rep stosd
    call AddSound(:File.Zap, :File.ZapSize, :Show.Zap, 43691)
    mov edi, :Show.Vacuum
    xor eax, eax
    mov ecx, $e800                          // Show.VacuumSize, in words
    rep stosd
    call AddSound(:File.Vacuum, :File.VacuumSize, :Show.Vacuum, 43691)
    mov edi, :Show.Failure
    xor eax, eax
    mov ecx, $1b000
    rep stosd
    call AddSound(:File.Failure, :File.FailureSize, :Show.Failure, 43691)
}


//------------------------------------------------------------------------------
// Adds a sound to the others. Its blocks have 16 bytes for 28 samples: shift and filter, a
// byte that does not matter here, and half a byte for each sample. A filter guesses a sample
// from the two before it.
//------------------------------------------------------------------------------
fnc AddSound(x86 esi, x86 eax, x86 edi, x86 edx) \eax,ebx,ecx,edx,ebp
{                                           // sound, its size, where it goes, 65536 * its rate / 48000
    add eax, esi
    mov [:Sound.End], eax
    mov [:Sound.Step], edx
    xor eax, eax
    mov [:Sound.Old], eax
    mov [:Sound.Old+4], eax
    mov [:Sound.Phase], eax

    AddSound.block:
        movzx eax, byte ptr [esi]
        mov ecx, eax
        and ecx, 15
        mov [:Sound.Shift], ecx
        shr eax, 4
        lea ebp, [eax*8+:Sound.Filters]
        mov ebx, 4                          // ebx = half bytes from the start of the block

        AddSound.sample:
            mov ecx, ebx
            shr ecx, 1
            movzx eax, byte ptr [esi+ecx]
            test ebx, 1
            jne :AddSound.high

            shl eax, 4

            AddSound.high:
                and eax, $f0
                shl eax, 24                 // with its sign
                sar eax, 16
                mov ecx, [:Sound.Shift]
                sar eax, cl
                mov ecx, [:Sound.Old]
                imul ecx, [ebp]
                mov edx, [:Sound.Old+4]
                imul edx, [ebp+4]
                add ecx, edx
                sar ecx, 6
                add eax, ecx
                call :Limit
                mov ecx, [:Sound.Old]
                mov [:Sound.Old+4], ecx
                mov [:Sound.Old], eax
                call PutSamples()
                inc ebx
                cmp ebx, 32
                jne :AddSound.sample

        add esi, 16
        cmp esi, [:Sound.End]
        jb :AddSound.block
}


//------------------------------------------------------------------------------
// Adds what lies between the last two samples of the sound to the mix at edi
//------------------------------------------------------------------------------
fnc PutSamples(void) \eax,ebx,ecx
{
    mov ebx, [:Sound.Phase]                 // ebx = the place between them, 0 to 65535

    PutSamples.next:
        cmp ebx, $10000
        jae :PutSamples.end

        mov eax, [:Sound.Old]
        mov ecx, [:Sound.Old+4]
        sub eax, ecx
        mov edx, ebx
        shr edx, 2
        imul eax, edx
        sar eax, 14
        add eax, ecx
        movsx ecx, word ptr [edi]
        add eax, ecx
        call :Limit
        mov [edi], ax                       // left and right
        mov [edi+2], ax
        add edi, 4
        add ebx, [:Sound.Step]
        jmp :PutSamples.next

    PutSamples.end:
        sub ebx, $10000
        mov [:Sound.Phase], ebx
}


//------------------------------------------------------------------------------
Limit:                                      // eax = what fits into 16 bits of it
    cmp eax, 32767
    jle :Limit.low

    mov eax, 32767

    Limit.low:
        cmp eax, -32768
        jge :Limit.end

    mov eax, -32768

    Limit.end:
        ret

memalign quad

Sound.Filters:                              // how much the last sample counts, and the one before
    .word 0, 0
    .word 60, 0
    .word 115, -52
    .word 98, -55
    .word 122, -60
