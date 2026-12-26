/*******************************************************************************
 Kernel - DVD drive

 The second drive of the IDE channel; Disk.cds has the first one. A command is a packet of
 12 bytes. What the drive reads goes into memory by itself; an interrupt says when it has
 finished.
 ******************************************************************************/

processor x86

define Port.Data            $01f0
define Port.Features        $01f1
define Port.Sectors         $01f2           // hard disk: number of sectors, the first one
define Port.Sector          $01f3
define Port.CountLow        $01f4           // DVD drive: bytes. Hard disk: more of the first one
define Port.CountHigh       $01f5
define Port.Select          $01f6
define Port.Command         $01f7           // read: status
define Port.Control         $03f6           // read: status, without an effect on the interrupt
define Port.Dma             $ff60
define Port.DmaStatus       $ff62
define Port.DmaList         $ff64

define Drive.Busy           $80             // status
define Drive.Ready          $08             //   for data
define Drive.State          $88             //   both
define Drive.Tries          4
define Drive.MostSectors    32              // of one command: 64 KB


//==============================================================================
// Setup
//==============================================================================

SetupDrive:
    push 0
    push 1
    push :K.DriveEvent
    call :KeInitializeEvent
    push :K.DriveEvent
    push :SignalContext
    push :K.DriveDpc
    call :KeInitializeDpc
    push :K.DriveLock
    call :RtlInitializeCriticalSection
    push $1000                              // for parts of sectors
    call :MmAllocateContiguousMemory
    mov [:K.SectorData], eax
    mov dword ptr [:K.SectorNumber], $ffffffff
    push $8000                              // for blocks of the hard disk
    call :MmAllocateContiguousMemory
    mov [:K.BlockData], eax

    mov dword ptr [:K.Irq+56], :DriveInterrupt  // line 14
    mov dx, :Port.Control
    xor eax, eax
    out dx, al
    mov ecx, 14
    jmp :EnableLine


//------------------------------------------------------------------------------
DriveInterrupt:
    mov dx, :Port.DmaStatus
    in al, dx
    test al, 4
    je :DriveInterrupt.end

    and al, $fd                             // the error stays for SendPacket
    out dx, al
    mov dx, :Port.Command
    in al, dx
    push 0
    push 0
    push :K.DriveDpc
    call :KeInsertQueueDpc

    DriveInterrupt.end:
        ret


//==============================================================================
// Commands. One thread at a time: the caller has K.DriveLock.
//==============================================================================

//------------------------------------------------------------------------------
// Sends K.DrivePacket, and again if that fails
//------------------------------------------------------------------------------
DriveCommand:                               // edx = buffer, ecx = its bytes or 0. Gives the status
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov esi, edx
    mov edi, :Drive.Tries

    DriveCommand.next:
        mov ecx, ebx
        mov edx, esi
        call :SendPacket
        test eax, eax
        je :DriveCommand.end
        cmp eax, $c0000005
        je :DriveCommand.end

    push dword ptr [:K.DrivePacket]         // ask why
    push dword ptr [:K.DrivePacket+4]
    push dword ptr [:K.DrivePacket+8]
    mov dword ptr [:K.DrivePacket], $03
    mov dword ptr [:K.DrivePacket+4], 18
    mov dword ptr [:K.DrivePacket+8], 0
    mov edx, :K.DriveSense
    mov ecx, 18
    call :SendPacket
    pop dword ptr [:K.DrivePacket+8]
    pop dword ptr [:K.DrivePacket+4]
    pop dword ptr [:K.DrivePacket]
    test eax, eax
    jne :DriveCommand.failed

    mov cl, [:K.DriveSense+2]
    and cl, 15
    mov eax, $c0000013
    cmp cl, 2                               // no disc
    je :DriveCommand.end
    cmp cl, 6
    jne :DriveCommand.failed

    mov dword ptr [:K.SectorNumber], $ffffffff  // another disc
    mov dword ptr [:K.DiscRoot], 0

    DriveCommand.failed:
        mov eax, $c0000185
        dec edi
        jne :DriveCommand.next

    DriveCommand.end:
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
SendPacket:                                 // edx = buffer, ecx = its bytes or 0. Gives the status
    push ebx
    push esi
    xor ebx, ebx
    test ecx, ecx
    je :SendPacket.select

    call :ListPages
    test eax, eax
    jne :SendPacket.end

    inc ebx                                 // ebx = 1: with data

    SendPacket.select:
        mov dx, :Port.Select
        mov al, $b0
        out dx, al
        mov ah, 0
        call :WaitDrive
        jne :SendPacket.late

    mov dx, :Port.Features                  // 1: straight into memory
    mov al, bl
    out dx, al
    xor eax, eax
    mov dx, :Port.CountLow
    out dx, al
    mov dx, :Port.CountHigh
    out dx, al
    mov dx, :Port.Command
    mov al, $a0
    out dx, al
    mov ah, :Drive.Ready
    call :WaitDrive
    jne :SendPacket.late

    call :PrepareDma
    mov esi, :K.DrivePacket
    mov ecx, 6
    mov dx, :Port.Data

    SendPacket.word:
        lodsw
        out dx, ax
        dec ecx
        jne :SendPacket.word

    test ebx, ebx
    je :SendPacket.wait

    mov dx, :Port.Dma
    mov al, 9                               // start, to memory
    out dx, al

    SendPacket.wait:
        call :FinishDma
        jns :SendPacket.end

    SendPacket.late:                        // it does not answer: start it again
        call :StopDma
        mov dx, :Port.Command
        mov al, $08
        out dx, al
        mov eax, $c0000185

    SendPacket.end:
        pop esi
        pop ebx
        ret


//==============================================================================
// Transfers between a drive and memory
//==============================================================================

ListPages:                                  // edx = buffer, ecx = its bytes. Tells K.DriveList where they are, gives the status
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov esi, edx
    mov edi, :K.DriveList

    ListPages.next:
        push esi
        call :MmGetPhysicalAddress
        test eax, eax
        je :ListPages.missing

        mov [edi], eax
        mov edx, esi
        and edx, $0fff
        mov ecx, $1000
        sub ecx, edx
        cmp ecx, ebx
        jbe :ListPages.piece

        mov ecx, ebx

    ListPages.piece:
        mov [edi+4], ecx
        add edi, 8
        add esi, ecx
        sub ebx, ecx
        jne :ListPages.next

    or dword ptr [edi-4], $80000000         // the last one
    xor eax, eax
    jmp :ListPages.end

    ListPages.missing:
        mov eax, $c0000005

    ListPages.end:
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
PrepareDma:                                 // Changes eax, ecx, edx
    push :K.DriveEvent
    call :KeResetEvent
    mov eax, :K.DriveList-$80000000
    mov dx, :Port.DmaList
    out dx, eax
    mov dx, :Port.DmaStatus
    mov al, 6
    out dx, al
    ret


//------------------------------------------------------------------------------
// Waits for the end of a command. The sign flag is set if the drive does not answer.
//------------------------------------------------------------------------------
FinishDma:                                  // Gives the status
    push :Time.Drive
    push 0
    push 0
    push 0
    push :K.DriveEvent
    call :KeWaitForSingleObject
    test eax, eax
    jne :FinishDma.late

    mov dx, :Port.Control
    in al, dx
    test al, :Drive.State
    jne :FinishDma

    call :StopDma
    mov ah, al
    mov dx, :Port.Command
    in al, dx
    and ah, 2
    and al, 1
    or al, ah
    mov eax, 0
    je :FinishDma.end

    mov eax, $c0000185

    FinishDma.end:
        cmp eax, eax                        // clears the sign flag
        ret

    FinishDma.late:
        or eax, $ffffffff
        ret


//------------------------------------------------------------------------------
StopDma:                                    // al = its status, with 2 for an error. Changes edx
    mov dx, :Port.Dma
    xor eax, eax
    out dx, al
    mov dx, :Port.DmaStatus
    in al, dx
    ret


//------------------------------------------------------------------------------
// Waits until the drive is not busy, and ready for data or not. Then the zero flag is set.
//------------------------------------------------------------------------------
WaitDrive:                                  // ah = Drive.Ready or 0. Changes al, ecx, edx
    mov dx, :Port.Control
    mov ecx, 1000000

    WaitDrive.next:
        in al, dx
        and al, :Drive.State
        cmp al, ah
        je :WaitDrive.end

        dec ecx
        jne :WaitDrive.next

    inc ecx                                 // clears the zero flag

    WaitDrive.end:
        ret


//------------------------------------------------------------------------------
// A program's own command. The block: status at 2, 1 at 8 for data to memory, bytes at 12, buffer at 20, packet at 28.
//------------------------------------------------------------------------------
PassPacket:                                 // ecx = block. Gives the status, ecx = its bytes
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov eax, $c000000d
    mov ecx, [ebx+12]
    cmp ecx, $10000
    ja :PassPacket.end
    test ecx, ecx
    je :PassPacket.send
    test ecx, 1
    jne :PassPacket.end
    test dword ptr [ebx+20], 1
    jne :PassPacket.end
    cmp byte ptr [ebx+8], 1
    jne :PassPacket.end

    PassPacket.send:
        push :K.DriveLock
        call :RtlEnterCriticalSectionAndRegion
        lea esi, [ebx+28]
        mov edi, :K.DrivePacket
        movsd
        movsd
        movsd
        mov edx, [ebx+20]
        mov ecx, [ebx+12]
        call :DriveCommand
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        cmp eax, 1                          // 2: the drive refused it
        sbb ecx, ecx
        inc ecx
        add ecx, ecx
        mov [ebx+2], cl

    PassPacket.end:
        mov ecx, $2c
        pop edi
        pop esi
        pop ebx
        ret


//==============================================================================
// Reading
//==============================================================================

ReadSectors:                                // ecx = first, edx = buffer, eax = count. Gives the status
    bswap ecx
    mov dword ptr [:K.DrivePacket], $28
    mov dword ptr [:K.DrivePacket+8], 0
    mov [:K.DrivePacket+2], ecx
    mov ecx, eax
    shl ecx, 16
    mov [:K.DrivePacket+6], ecx
    mov ecx, eax
    shl ecx, 11
    jmp :DriveCommand


//------------------------------------------------------------------------------
GetSector:                                  // ecx = number. Brings it to K.SectorData, gives the status
    xor eax, eax
    cmp ecx, [:K.SectorNumber]
    je :GetSector.end

    mov dword ptr [:K.SectorNumber], $ffffffff
    push ecx
    mov edx, [:K.SectorData]
    mov eax, 1
    call :ReadSectors
    pop ecx
    test eax, eax
    jne :GetSector.end

    mov [:K.SectorNumber], ecx

    GetSector.end:
        ret


//------------------------------------------------------------------------------
// Reads from a file. Whole sectors go straight to the buffer.
//------------------------------------------------------------------------------
ReadDisc:                                   // ecx = its first sector, edx = place in it, Buffer, Size. Gives the status
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ebx, edx                            // ebx = sector, esi = place in it
    shr ebx, 11
    add ebx, ecx
    mov esi, edx
    and esi, $07ff
    mov edi, [ebp+8]
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion

    ReadDisc.next:
        xor eax, eax
        mov ecx, [ebp+12]
        test ecx, ecx
        je :ReadDisc.end
        test esi, esi
        jne :ReadDisc.part
        test edi, 1
        jne :ReadDisc.part

        shr ecx, 11
        je :ReadDisc.part
        cmp ecx, :Drive.MostSectors
        jbe :ReadDisc.whole

        mov ecx, :Drive.MostSectors

    ReadDisc.whole:
        push ecx
        mov eax, ecx
        mov ecx, ebx
        mov edx, edi
        call :ReadSectors
        pop ecx
        test eax, eax
        jne :ReadDisc.end

        add ebx, ecx
        shl ecx, 11
        add edi, ecx
        sub [ebp+12], ecx
        jmp :ReadDisc.next

    ReadDisc.part:
        mov ecx, ebx
        call :GetSector
        test eax, eax
        jne :ReadDisc.end

        mov ecx, $0800
        sub ecx, esi
        cmp ecx, [ebp+12]
        jbe :ReadDisc.copy

        mov ecx, [ebp+12]

    ReadDisc.copy:
        sub [ebp+12], ecx
        add esi, [:K.SectorData]
        rep movsb
        xor esi, esi
        inc ebx
        jmp :ReadDisc.next

    ReadDisc.end:
        push eax
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        pop eax
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 8


memalign quad

Time.Drive:
    .word $fa0a1f00, $ffffffff              // 10 seconds
