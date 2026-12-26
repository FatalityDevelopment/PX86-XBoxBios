/*******************************************************************************
 Kernel - hard disk

 The first drive of the IDE channel. It is locked after each start, and opens with a password
 that is made from the key in the EEPROM and the names of the disk. Its sectors have 512
 bytes. All of this works with K.DriveLock.

 What is not a whole sector of a file goes through blocks of 8 sectors in memory.
 ******************************************************************************/

processor x86

define Disk.Read            $c8             // commands
define Disk.Write           $ca
define Disk.Flush           $e7
define Disk.Identify        $ec
define Disk.Unlock          $f2
define Disk.MostSectors     128             // of one command: 64 KB
define Disk.Tries           3

define BlockCount           8


//==============================================================================
// Setup
//==============================================================================

SetupDisk:                                  // K.DiskSectors stays 0 if there is none
    push ebx
    push esi
    push edi
    mov edi, :K.BlockTags
    mov ecx, :BlockCount
    or eax, $ffffffff
    rep stosd

    xor ecx, ecx
    call :SelectDisk
    jne :SetupDisk.end

    in al, dx
    test al, $40                            // nobody there
    je :SetupDisk.end

    mov al, :Disk.Identify
    mov ah, :Drive.Ready
    call :DiskCommand
    jne :SetupDisk.end

    mov ebx, [:K.BlockData]                 // 256 words about the disk
    mov edi, ebx
    mov ecx, 256
    mov dx, :Port.Data

    SetupDisk.word:
        in ax, dx
        stosw
        dec ecx
        jne :SetupDisk.word

    lea esi, [ebx+54]
    mov edi, :K.DiskModelText
    mov ecx, 20
    mov edx, :K.DiskModel
    call :DiskName
    lea esi, [ebx+20]
    mov edi, :K.DiskSerialText
    mov ecx, 10
    mov edx, :K.DiskSerial
    call :DiskName

    mov esi, [ebx+120]                      // esi = sectors
    test dword ptr [ebx+256], 4             // locked?
    je :SetupDisk.volumes

    call :UnlockDisk
    test eax, eax
    jne :SetupDisk.end

    SetupDisk.volumes:
        mov [:K.DiskSectors], esi
        call :SetupVolumes

    SetupDisk.end:
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
DiskName:                                   // esi = words with swapped letters, ecx = count, edi = room, edx = string for it
    mov [edx+4], edi

    DiskName.next:
        lodsw
        xchg al, ah
        stosw
        dec ecx
        jne :DiskName.next

    DiskName.space:                         // not those at the end
        cmp edi, [edx+4]
        je :DiskName.end
        cmp byte ptr [edi-1], $20
        jne :DiskName.end

        dec edi
        jmp :DiskName.space

    DiskName.end:
        mov byte ptr [edi], 0
        sub edi, [edx+4]
        mov [edx], di
        inc edi
        mov [edx+2], di
        ret


//------------------------------------------------------------------------------
UnlockDisk:                                 // Gives 0, or something else if it stays locked
    push esi
    push :K.DiskPassword                    // 20 bytes, and 12 that are 0
    movzx eax, word ptr [:K.DiskSerial]
    push eax
    push :K.DiskSerialText
    movzx eax, word ptr [:K.DiskModel]
    push eax
    push :K.DiskModelText
    push 16
    push :K.DiskKey
    call :XcHMAC

    mov al, :Disk.Unlock
    mov ah, :Drive.Ready
    call :DiskCommand
    mov eax, 1
    jne :UnlockDisk.end

    mov dx, :Port.Data
    xor eax, eax
    out dx, ax
    mov esi, :K.DiskPassword
    mov ecx, 16

    UnlockDisk.word:
        lodsw
        out dx, ax
        dec ecx
        jne :UnlockDisk.word

    xor eax, eax
    mov ecx, 239

    UnlockDisk.rest:
        out dx, ax
        dec ecx
        jne :UnlockDisk.rest

    call :WaitDrive
    mov eax, 1
    jne :UnlockDisk.end

    mov dx, :Port.Command
    in al, dx
    and eax, 1

    UnlockDisk.end:
        pop esi
        ret


//==============================================================================
// Commands
//==============================================================================

//------------------------------------------------------------------------------
// The zero flag is set if the disk is ready. Then dx = Port.Control.
//------------------------------------------------------------------------------
SelectDisk:                                 // ecx = first sector. Changes eax, ecx, edx
    mov eax, ecx
    shr eax, 24
    and al, 15
    or al, $e0
    mov dx, :Port.Select
    out dx, al
    mov ah, 0
    jmp :WaitDrive


//------------------------------------------------------------------------------
DiskCommand:                                // al = command, ah = state to wait for. The zero flag is set then
    mov dx, :Port.Command
    out dx, al
    mov dx, :Port.Control                   // the drive needs a moment to be busy
    in al, dx
    in al, dx
    in al, dx
    in al, dx
    jmp :WaitDrive


//------------------------------------------------------------------------------
MoveSectors:                                // al = Disk.Read or .Write, ecx = first, edx = buffer, Count. Gives the status
    test ecx, ecx
    js :MoveOnDevice                        // from $80000000 on

    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    movzx ebx, al
    mov esi, ecx
    mov edi, :Disk.Tries
    mov ecx, [ebp+8]
    shl ecx, 9
    call :ListPages
    test eax, eax
    jne :MoveSectors.end

    MoveSectors.next:
        mov ecx, esi
        call :SelectDisk
        jne :MoveSectors.failed

        call :PrepareDma
        mov dx, :Port.Sectors
        mov al, [ebp+8]
        out dx, al
        mov eax, esi
        mov dx, :Port.Sector
        out dx, al
        shr eax, 8
        mov dx, :Port.CountLow
        out dx, al
        shr eax, 8
        mov dx, :Port.CountHigh
        out dx, al
        mov dx, :Port.Command
        mov al, bl
        out dx, al
        mov al, 9                           // start, to memory
        cmp bl, :Disk.Read
        je :MoveSectors.start

        mov al, 1                           // from memory

    MoveSectors.start:
        mov dx, :Port.Dma
        out dx, al
        call :FinishDma
        jns :MoveSectors.done

        call :StopDma

    MoveSectors.failed:
        mov eax, $c0000185

    MoveSectors.done:
        test eax, eax
        je :MoveSectors.end

        dec edi
        jne :MoveSectors.next

    MoveSectors.end:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 4


//------------------------------------------------------------------------------
FlushDisk:                                  // The disk writes what it still has in its own memory. Gives the status
    push ebx
    mov ebx, $c0000185
    xor ecx, ecx
    call :SelectDisk
    jne :FlushDisk.end

    call :PrepareDma
    mov al, :Disk.Flush
    mov dx, :Port.Command
    out dx, al
    call :FinishDma
    js :FlushDisk.end

    mov ebx, eax

    FlushDisk.end:
        mov eax, ebx
        pop ebx
        ret


//==============================================================================
// Blocks
//==============================================================================

//------------------------------------------------------------------------------
// Brings a sector to memory. It stays there at least until 7 other blocks have come.
//------------------------------------------------------------------------------
GetBlock:                                   // ecx = sector. Gives the status, edx = its address. Changes ecx
    push ebx
    push esi
    push edi
    mov edi, ecx
    mov esi, ecx
    and esi, $fffffff8
    xor ebx, ebx

    GetBlock.look:
        cmp esi, [ebx*4+:K.BlockTags]
        je :GetBlock.there

        inc ebx
        cmp ebx, :BlockCount
        jne :GetBlock.look

    xor ebx, ebx                            // the one that nobody used for the longest time
    mov ecx, 1

    GetBlock.oldest:
        mov eax, [ecx*4+:K.BlockUse]
        cmp eax, [ebx*4+:K.BlockUse]
        jae :GetBlock.newer

        mov ebx, ecx

    GetBlock.newer:
        inc ecx
        cmp ecx, :BlockCount
        jne :GetBlock.oldest

    call :SaveBlock
    test eax, eax
    jne :GetBlock.end

    mov dword ptr [ebx*4+:K.BlockTags], $ffffffff
    push 8
    mov ecx, esi
    call :BlockAddress
    mov al, :Disk.Read
    call :MoveSectors
    test eax, eax
    jne :GetBlock.end

    mov [ebx*4+:K.BlockTags], esi

    GetBlock.there:
        inc dword ptr [:K.BlockClock]
        mov eax, [:K.BlockClock]
        mov [ebx*4+:K.BlockUse], eax
        call :BlockAddress
        and edi, 7
        shl edi, 9
        add edx, edi
        xor eax, eax

    GetBlock.end:
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
BlockAddress:                               // ebx = block. Gives edx
    mov edx, ebx
    shl edx, 12
    add edx, [:K.BlockData]
    ret


//------------------------------------------------------------------------------
MarkBlock:                                  // edx = address in a block that was changed. Keeps all registers
    push edx
    sub edx, [:K.BlockData]
    shr edx, 12
    mov dword ptr [edx*4+:K.BlockChanged], 1
    pop edx
    ret


//------------------------------------------------------------------------------
SaveBlock:                                  // ebx = block. Gives the status. Changes ecx, edx
    xor eax, eax
    cmp [ebx*4+:K.BlockChanged], eax
    je :SaveBlock.end

    mov [ebx*4+:K.BlockChanged], eax
    push 8
    mov ecx, [ebx*4+:K.BlockTags]
    call :BlockAddress
    mov al, :Disk.Write
    call :MoveSectors

    SaveBlock.end:
        ret


//------------------------------------------------------------------------------
SaveBlocks:                                 // All that were changed. Gives the status. Changes ecx, edx
    push ebx
    push esi
    xor ebx, ebx
    xor esi, esi

    SaveBlocks.next:
        call :SaveBlock
        test eax, eax
        je :SaveBlocks.good

        mov esi, eax

    SaveBlocks.good:
        inc ebx
        cmp ebx, :BlockCount
        jne :SaveBlocks.next

    mov eax, esi
    pop esi
    pop ebx
    ret


//------------------------------------------------------------------------------
// Forgets blocks, before their sectors move without them
//------------------------------------------------------------------------------
DropBlocks:                                 // ecx = first sector, edx = count. Gives the status. Changes ecx, edx
    push ebx
    push esi
    push edi
    mov esi, ecx
    lea edi, [ecx+edx]
    and esi, $fffffff8
    xor ebx, ebx

    DropBlocks.next:
        mov eax, [ebx*4+:K.BlockTags]
        cmp eax, esi
        jb :DropBlocks.other
        cmp eax, edi
        jae :DropBlocks.other

        call :SaveBlock
        test eax, eax
        jne :DropBlocks.end

        mov dword ptr [ebx*4+:K.BlockTags], $ffffffff

    DropBlocks.other:
        inc ebx
        cmp ebx, :BlockCount
        jne :DropBlocks.next

    xor eax, eax

    DropBlocks.end:
        pop edi
        pop esi
        pop ebx
        ret
