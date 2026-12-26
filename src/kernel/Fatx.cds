/*******************************************************************************
 Kernel - file system of the hard disk

 The disk has five volumes at fixed places. Each begins with 4 KB of description:
   $00 FATX, $04 number, $08 sectors of a cluster
 Then comes a table with an entry for each cluster: 0 if it is free, the next cluster of the
 same file, or a number from $fff8 on at its end. Entries have 2 bytes, or 4 with many
 clusters. Then the clusters; number 1 is the first folder.

 A folder has entries of 64 bytes, in no order: Fat.*

 All of this works with K.DriveLock. ebx = volume. Changes wait in blocks: the exported
 functions call SaveBlocks at their end.
 ******************************************************************************/

processor x86

define Vol.Start            $00             // first sector
define Vol.Sectors          $04
define Vol.Mounted          $08             // 0: the rest is not known yet
define Vol.Shift            $0c             // sectors of a cluster are 1 << this
define Vol.Wide             $10             // 1: entries of the table have 2 bytes, 2: 4 bytes
define Vol.Data             $14             // sector of cluster 1
define Vol.Clusters         $18
define Vol.Hint             $1c             // where to look for a free cluster
define Vol.Free             $20             // number of free clusters, -1: not counted yet
define Vol.Serial           $24
define Vol.Size             $28

define VolumeCount          6

define Fat.Length           $00             // of the name. $e5: deleted, $ff or 0: no more entries
define Fat.Attributes       $01
define Fat.Name             $02
define Fat.Cluster          $2c
define Fat.Size             $30
define Fat.Made             $34             // times
define Fat.Written          $38
define Fat.Used             $3c

define NameLimit            42


//==============================================================================
// Volumes
//==============================================================================

SetupVolumes:
    push esi
    push edi
    mov esi, :VolumeTable
    mov edi, :K.Volumes
    mov ecx, :VolumeCount

    SetupVolumes.next:
        movsd
        movsd
        mov dword ptr [edi], 0              // Vol.Mounted
        add edi, :Vol.Size-8
        dec ecx
        jne :SetupVolumes.next

    mov eax, [:K.DiskSectors]
    mov [:K.Volumes+:Vol.Sectors], eax
    pop edi
    pop esi
    ret


//------------------------------------------------------------------------------
MountVolume:                                // Gives the status
    push esi
    push edi
    xor eax, eax
    cmp [ebx+:Vol.Mounted], eax
    jne :MountVolume.end

    mov ecx, [ebx+:Vol.Start]
    call :GetBlock
    test eax, eax
    jne :MountVolume.end

    mov eax, $c000014f                      // another file system
    cmp dword ptr [edx], $58544146
    jne :MountVolume.end

    mov esi, [edx+8]
    xor ecx, ecx

    MountVolume.shift:
        cmp ecx, 8
        je :MountVolume.end

        shr esi, 1
        jc :MountVolume.size

        inc ecx
        jmp :MountVolume.shift

    MountVolume.size:
        test esi, esi
        jne :MountVolume.end

    mov [ebx+:Vol.Shift], ecx
    mov eax, [edx+4]
    mov [ebx+:Vol.Serial], eax
    mov edx, [ebx+:Vol.Sectors]
    shr edx, cl
    inc edx                                 // entries of the table
    mov edi, 1
    cmp edx, $fff0
    jb :MountVolume.table

    inc edi

    MountVolume.table:
        mov [ebx+:Vol.Wide], edi
        shl edx, 1
        cmp edi, 1
        je :MountVolume.round

        shl edx, 1

    MountVolume.round:
        add edx, $0fff
        shr edx, 12
        lea edx, [edx*8+8]                  // sectors in front of cluster 1
        mov eax, [ebx+:Vol.Start]
        add eax, edx
        mov [ebx+:Vol.Data], eax
        mov eax, [ebx+:Vol.Sectors]
        sub eax, edx
        shr eax, cl
        mov [ebx+:Vol.Clusters], eax
        mov dword ptr [ebx+:Vol.Hint], 1
        mov dword ptr [ebx+:Vol.Free], $ffffffff
        mov dword ptr [ebx+:Vol.Mounted], 1
        xor eax, eax

    MountVolume.end:
        pop edi
        pop esi
        ret


//==============================================================================
// Clusters
//==============================================================================

FatPlace:                                   // ecx = cluster. Gives the status, edx = address of its entry. Changes ecx
    lea eax, [ecx-1]
    cmp eax, [ebx+:Vol.Clusters]
    mov eax, $c0000102                      // damaged
    jae :FatPlace.end

    mov eax, ecx
    mov ecx, [ebx+:Vol.Wide]
    shl eax, cl
    push eax
    mov ecx, eax
    shr ecx, 9
    add ecx, [ebx+:Vol.Start]
    add ecx, 8
    call :GetBlock
    pop ecx
    and ecx, $01ff
    add edx, ecx

    FatPlace.end:
        test eax, eax
        ret


//------------------------------------------------------------------------------
ReadFat:                                    // ecx = cluster. Gives the status, ecx = the next one, -1 at the end. Changes edx
    call :FatPlace
    jne :ReadFat.end
    cmp dword ptr [ebx+:Vol.Wide], 1
    je :ReadFat.small

    mov ecx, [edx]
    jmp :ReadFat.last

    ReadFat.small:
        movsx ecx, word ptr [edx]           // $fff8 to $ffff become $fffffff8 to $ffffffff
        cmp ecx, $fffffff0
        jae :ReadFat.last

        and ecx, $ffff

    ReadFat.last:
        cmp ecx, $fffffff8
        jb :ReadFat.end

        or ecx, $ffffffff

    ReadFat.end:
        ret


//------------------------------------------------------------------------------
WriteFat:                                   // ecx = cluster, edx = its entry. Gives the status. Changes ecx, edx
    push edx
    call :FatPlace
    pop ecx
    jne :WriteFat.end
    cmp dword ptr [ebx+:Vol.Wide], 1
    je :WriteFat.small

    mov [edx], ecx
    jmp :MarkBlock

    WriteFat.small:
        mov [edx], cx
        jmp :MarkBlock

    WriteFat.end:
        ret


//------------------------------------------------------------------------------
NewCluster:                                 // Gives the status, ecx = cluster, which is the end of a file. Changes edx
    push esi
    push edi
    mov edi, [ebx+:Vol.Clusters]
    mov esi, [ebx+:Vol.Hint]

    NewCluster.next:
        cmp esi, [ebx+:Vol.Clusters]
        jbe :NewCluster.look

        mov esi, 1

    NewCluster.look:
        mov ecx, esi
        call :ReadFat
        test eax, eax
        jne :NewCluster.end
        test ecx, ecx
        je :NewCluster.found

        inc esi
        dec edi
        jne :NewCluster.next

    mov eax, $c000007f                      // full
    jmp :NewCluster.end

    NewCluster.found:
        mov ecx, esi
        or edx, $ffffffff
        call :WriteFat
        test eax, eax
        jne :NewCluster.end

        lea ecx, [esi+1]
        mov [ebx+:Vol.Hint], ecx
        cmp dword ptr [ebx+:Vol.Free], $ffffffff
        je :NewCluster.good

        dec dword ptr [ebx+:Vol.Free]

    NewCluster.good:
        mov ecx, esi

    NewCluster.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
FreeClusters:                               // ecx = first of a chain, or 0. Gives the status. Changes ecx, edx
    push esi
    xor eax, eax

    FreeClusters.next:
        mov esi, ecx
        lea edx, [ecx+1]
        cmp edx, 1
        jbe :FreeClusters.end               // 0 or -1

        call :ReadFat
        test eax, eax
        jne :FreeClusters.end

        push ecx
        mov ecx, esi
        xor edx, edx
        call :WriteFat
        pop ecx
        test eax, eax
        jne :FreeClusters.end
        cmp esi, [ebx+:Vol.Hint]
        jae :FreeClusters.count

        mov [ebx+:Vol.Hint], esi

    FreeClusters.count:
        cmp dword ptr [ebx+:Vol.Free], $ffffffff
        je :FreeClusters.next

        inc dword ptr [ebx+:Vol.Free]
        jmp :FreeClusters.next

    FreeClusters.end:
        pop esi
        ret


//------------------------------------------------------------------------------
CountFree:                                  // Fills in Vol.Free. Gives the status. Changes ecx, edx
    push esi
    push edi
    xor eax, eax
    cmp dword ptr [ebx+:Vol.Free], $ffffffff
    jne :CountFree.end

    mov esi, 1
    xor edi, edi

    CountFree.next:
        mov ecx, esi
        call :FatPlace
        jne :CountFree.end

    CountFree.entry:                        // the rest of this sector
        cmp dword ptr [ebx+:Vol.Wide], 1
        je :CountFree.small

        mov eax, [edx]
        add edx, 4
        jmp :CountFree.test

    CountFree.small:
        movzx eax, word ptr [edx]
        add edx, 2

    CountFree.test:
        cmp eax, 1
        adc edi, 0
        inc esi
        cmp esi, [ebx+:Vol.Clusters]
        ja :CountFree.done
        test edx, $01ff
        jne :CountFree.entry

        jmp :CountFree.next

    CountFree.done:
        mov [ebx+:Vol.Free], edi
        xor eax, eax

    CountFree.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
ClusterSector:                              // ecx = cluster. Gives ecx = its first sector. Changes eax
    lea eax, [ecx-1]
    mov ecx, [ebx+:Vol.Shift]
    shl eax, cl
    mov ecx, eax
    add ecx, [ebx+:Vol.Data]
    ret


//------------------------------------------------------------------------------
ClustersOf:                                 // eax = bytes. Gives ecx = clusters that they take. Changes eax
    xor ecx, ecx
    test eax, eax
    je :ClustersOf.end

    dec eax
    mov ecx, [ebx+:Vol.Shift]
    add ecx, 9
    shr eax, cl
    lea ecx, [eax+1]

    ClustersOf.end:
        ret


//------------------------------------------------------------------------------
EmptyCluster:                               // ecx = cluster. Makes it a part of a folder without entries. Gives the status
    push esi
    push edi
    push ebp
    call :ClusterSector
    mov esi, ecx
    mov ebp, 1
    mov ecx, [ebx+:Vol.Shift]
    shl ebp, cl

    EmptyCluster.next:
        mov ecx, esi
        call :GetBlock
        test eax, eax
        jne :EmptyCluster.end

        call :MarkBlock
        mov edi, edx
        or eax, $ffffffff
        mov ecx, 128
        rep stosd
        inc esi
        dec ebp
        jne :EmptyCluster.next

    xor eax, eax

    EmptyCluster.end:
        pop ebp
        pop edi
        pop esi
        ret


//==============================================================================
// Folders
//==============================================================================

StartScan:                                  // ecx = first cluster of the folder
    mov [:K.ScanCluster], ecx
    mov dword ptr [:K.ScanIndex], 0
    mov dword ptr [:K.Steps], 65536         // a damaged one could have a circle
    ret


//------------------------------------------------------------------------------
// The entry at K.ScanIndex. Whoever goes on adds 1 to that.
//------------------------------------------------------------------------------
ScanEntry:                                  // Gives the status, $80000006 at the end of the folder, edx = address. Changes ecx
    mov eax, 8                              // entries of a cluster
    mov ecx, [ebx+:Vol.Shift]
    shl eax, cl
    cmp [:K.ScanIndex], eax
    jb :ScanEntry.here

    mov ecx, [:K.ScanCluster]
    call :ReadFat
    test eax, eax
    jne :ScanEntry.end

    mov eax, $80000006
    cmp ecx, $ffffffff
    je :ScanEntry.end

    mov [:K.ScanCluster], ecx
    mov dword ptr [:K.ScanIndex], 0

    ScanEntry.here:
        mov eax, $c0000102
        dec dword ptr [:K.Steps]
        je :ScanEntry.end

        mov ecx, [:K.ScanCluster]
        lea edx, [ecx-1]
        cmp edx, [ebx+:Vol.Clusters]
        jae :ScanEntry.end

        call :ClusterSector
        mov edx, [:K.ScanIndex]
        mov eax, edx
        shr eax, 3
        add ecx, eax
        and edx, 7
        shl edx, 6
        mov [:K.ScanSector], ecx
        mov [:K.ScanPlace], edx
        call :GetBlock
        add edx, [:K.ScanPlace]
        test eax, eax

    ScanEntry.end:
        ret


//------------------------------------------------------------------------------
FindEntry:                                  // ecx = folder. Looks for K.NewName. Gives the status, edx = entry. Changes ecx
    push esi
    push edi
    call :StartScan

    FindEntry.next:
        call :ScanEntry
        test eax, eax
        js :FindEntry.end

        inc dword ptr [:K.ScanIndex]
        movzx eax, byte ptr [edx]
        test eax, eax
        je :FindEntry.end
        cmp eax, $ff
        je :FindEntry.end
        cmp eax, [:K.NewLength]
        jne :FindEntry.next

        mov ecx, eax
        lea esi, [edx+:Fat.Name]
        mov edi, [:K.NewName]
        push edx
        call :SameText
        pop edx
        test eax, eax
        jne :FindEntry.next

        jmp :FindEntry.done

    FindEntry.end:
        cmp eax, $80000006
        je :FindEntry.missing
        cmp eax, $ff
        ja :FindEntry.done

    FindEntry.missing:
        mov eax, $c0000034

    FindEntry.done:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
// Finds room for a new entry in a folder. If the folder is full it gets another cluster.
//------------------------------------------------------------------------------
FreeEntry:                                  // ecx = folder. Gives the status, edx = address. Changes ecx
    push esi
    call :StartScan

    FreeEntry.next:
        call :ScanEntry
        cmp eax, $80000006
        je :FreeEntry.more
        test eax, eax
        js :FreeEntry.end
        cmp byte ptr [edx], $e5
        je :FreeEntry.end
        cmp byte ptr [edx], $ff
        je :FreeEntry.last
        cmp byte ptr [edx], 0
        je :FreeEntry.last

        inc dword ptr [:K.ScanIndex]
        jmp :FreeEntry.next

    FreeEntry.last:                         // then the one behind it is the end
        mov eax, 8
        mov ecx, [ebx+:Vol.Shift]
        shl eax, cl
        mov ecx, [:K.ScanIndex]
        inc ecx
        cmp ecx, eax
        jae :FreeEntry.take

        mov [:K.ScanIndex], ecx
        call :ScanEntry
        dec dword ptr [:K.ScanIndex]
        test eax, eax
        js :FreeEntry.end

        mov byte ptr [edx], $ff
        call :MarkBlock
        jmp :FreeEntry.take

    FreeEntry.more:
        call :NewCluster
        test eax, eax
        js :FreeEntry.end

        mov esi, ecx
        call :EmptyCluster
        test eax, eax
        js :FreeEntry.end

        mov ecx, [:K.ScanCluster]
        mov edx, esi
        call :WriteFat
        test eax, eax
        js :FreeEntry.end

        mov ecx, esi
        call :StartScan

    FreeEntry.take:
        call :ScanEntry

    FreeEntry.end:
        pop esi
        ret


//------------------------------------------------------------------------------
IsEmpty:                                    // ecx = folder. Gives the status. Changes ecx, edx
    call :StartScan

    IsEmpty.next:
        call :ScanEntry
        cmp eax, $80000006
        je :IsEmpty.yes
        test eax, eax
        js :IsEmpty.end

        inc dword ptr [:K.ScanIndex]
        movzx ecx, byte ptr [edx]
        cmp ecx, $e5
        je :IsEmpty.next
        test ecx, ecx
        je :IsEmpty.end
        cmp ecx, $ff
        je :IsEmpty.end

    mov eax, $c0000101
    ret

    IsEmpty.yes:
        xor eax, eax

    IsEmpty.end:
        ret


//------------------------------------------------------------------------------
GoodName:                                   // Can K.NewName be one? Gives the status. Changes ecx, edx
    push esi
    push edi
    mov esi, [:K.NewName]
    mov edx, [:K.NewLength]
    lea eax, [edx-1]
    cmp eax, :NameLimit
    jae :GoodName.wrong
    cmp byte ptr [esi], $2e                 // . and ..
    jne :GoodName.next
    cmp edx, 1
    je :GoodName.wrong
    cmp edx, 2
    jne :GoodName.next
    cmp byte ptr [esi+1], $2e
    je :GoodName.wrong

    GoodName.next:
        lodsb
        cmp al, $20
        jb :GoodName.wrong

        mov edi, :WrongLetters
        mov ecx, :WrongCount
        repne scasb
        je :GoodName.wrong

        dec edx
        jne :GoodName.next

    xor eax, eax
    jmp :GoodName.end

    GoodName.wrong:
        mov eax, $c0000033

    GoodName.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
PutName:                                    // edx = entry. Gives it K.NewName. Changes eax, ecx
    push esi
    push edi
    lea edi, [edx+:Fat.Name]
    mov ecx, :NameLimit
    mov al, $ff
    rep stosb
    lea edi, [edx+:Fat.Name]
    mov esi, [:K.NewName]
    mov ecx, [:K.NewLength]
    mov [edx], cl
    rep movsb
    pop edi
    pop esi
    ret


//------------------------------------------------------------------------------
// Makes K.NewName in the folder K.FoundParent. Then it is in K.Found.
//------------------------------------------------------------------------------
MakeEntry:                                  // ecx = attributes. Gives the status. Changes ecx, edx
    push esi
    push edi
    mov edi, ecx
    xor esi, esi                            // esi = its first cluster
    call :GoodName
    test eax, eax
    jne :MakeEntry.end
    test edi, :Attribute.Folder
    je :MakeEntry.entry

    call :NewCluster
    test eax, eax
    jne :MakeEntry.end

    mov esi, ecx
    call :EmptyCluster
    test eax, eax
    jne :MakeEntry.undo

    MakeEntry.entry:
        mov ecx, [:K.FoundParent]
        call :FreeEntry
        test eax, eax
        jne :MakeEntry.undo

    call :PutName
    mov eax, edi
    mov [edx+:Fat.Attributes], al
    mov [edx+:Fat.Cluster], esi
    mov dword ptr [edx+:Fat.Size], 0
    call :MarkBlock
    push edx
    call :PresentTime
    pop edx
    mov [edx+:Fat.Made], eax
    mov [edx+:Fat.Written], eax
    mov [edx+:Fat.Used], eax
    call :TakeEntry
    xor eax, eax
    jmp :MakeEntry.end

    MakeEntry.undo:
        push eax
        mov ecx, esi
        call :FreeClusters
        pop eax

    MakeEntry.end:
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
TakeEntry:                                  // edx = entry of the last ScanEntry. Tells K.Found about it. Changes eax
    mov eax, [edx+:Fat.Cluster]
    mov [:K.Found], eax
    mov eax, [edx+:Fat.Size]
    mov [:K.Found+4], eax
    movzx eax, byte ptr [edx+:Fat.Attributes]
    mov [:K.Found+8], eax
    mov eax, [:K.ScanSector]
    mov [:K.FoundSector], eax
    mov eax, [:K.ScanPlace]
    mov [:K.FoundPlace], eax
    ret


//==============================================================================
// Times. An entry has them in one word: year from 2000 on, month, day, hour, minute, 2 seconds.
//==============================================================================

PresentTime:                                // Gives it as such a word. Changes ecx, edx
    sub esp, 8
    mov eax, esp
    push eax
    call :KeQuerySystemTime
    mov ecx, esp
    call :PackTime
    add esp, 8
    ret


//------------------------------------------------------------------------------
PackTime:                                   // ecx = address of a time. Gives the word. Changes ecx, edx
    push :K.Fields
    push ecx
    call :RtlTimeToTimeFields
    movzx eax, word ptr [:K.Fields]
    sub eax, 2000
    jns :PackTime.year

    xor eax, eax

    PackTime.year:
        shl eax, 4
        movzx ecx, word ptr [:K.Fields+2]
        or eax, ecx
        shl eax, 5
        movzx ecx, word ptr [:K.Fields+4]
        or eax, ecx
        shl eax, 5
        movzx ecx, word ptr [:K.Fields+6]
        or eax, ecx
        shl eax, 6
        movzx ecx, word ptr [:K.Fields+8]
        or eax, ecx
        shl eax, 5
        movzx ecx, word ptr [:K.Fields+10]
        shr ecx, 1
        or eax, ecx
        ret


//------------------------------------------------------------------------------
UnpackTime:                                 // eax = word, ecx = address for the time: 0 if there is no such date. Changes edx
    push ecx
    mov dword ptr [ecx], 0
    mov dword ptr [ecx+4], 0
    mov edx, eax
    and edx, 31
    shl edx, 1
    mov [:K.Fields+10], dx
    shr eax, 5
    mov edx, eax
    and edx, 63
    mov [:K.Fields+8], dx
    shr eax, 6
    mov edx, eax
    and edx, 31
    mov [:K.Fields+6], dx
    shr eax, 5
    mov edx, eax
    and edx, 31
    mov [:K.Fields+4], dx
    shr eax, 5
    mov edx, eax
    and edx, 15
    mov [:K.Fields+2], dx
    shr eax, 4
    add eax, 2000
    mov [:K.Fields], ax
    mov word ptr [:K.Fields+12], 0
    push :K.Fields
    call :RtlTimeFieldsToTime
    ret


//==============================================================================
// Open files. esi = file object
//==============================================================================

FileEntry:                                  // Gives the status, edx = address of its entry. Changes ecx
    mov ecx, [esi+:File.EntrySector]
    call :GetBlock
    add edx, [esi+:File.EntryPlace]
    test eax, eax
    ret


//------------------------------------------------------------------------------
// Another handle may have changed the file: look again. The first folder and a volume
// itself have no entry and stay as they are.
//------------------------------------------------------------------------------
RefreshFile:                                // Gives the status. Changes ecx, edx
    xor eax, eax
    cmp [esi+:File.EntrySector], eax
    je :RefreshFile.end

    call :FileEntry
    jne :RefreshFile.end

    mov ecx, [edx+:Fat.Cluster]
    mov [esi+:File.Sector], ecx
    mov ecx, [edx+:Fat.Size]
    mov [esi+:File.Size], ecx
    movzx ecx, byte ptr [edx+:Fat.Attributes]
    mov [esi+:File.Attributes], ecx

    RefreshFile.end:
        ret


//------------------------------------------------------------------------------
StoreFile:                                  // Writes first cluster, size and time to the entry. Gives the status
    call :FileEntry
    jne :StoreFile.end

    push edx
    call :PresentTime
    pop edx
    mov [edx+:Fat.Written], eax
    mov ecx, [esi+:File.Sector]
    mov [edx+:Fat.Cluster], ecx
    mov ecx, [esi+:File.Size]
    mov [edx+:Fat.Size], ecx
    call :MarkBlock
    xor eax, eax

    StoreFile.end:
        ret


//------------------------------------------------------------------------------
FileCluster:                                // ecx = number in the file from 0 on. Gives the status, ecx = cluster. Changes edx
    push edi
    mov edi, ecx
    cmp dword ptr [esi+:File.LastCluster], 0
    je :FileCluster.first
    cmp edi, [esi+:File.LastIndex]
    jae :FileCluster.next

    FileCluster.first:
        mov ecx, [esi+:File.Sector]
        mov [esi+:File.LastCluster], ecx
        mov dword ptr [esi+:File.LastIndex], 0
        mov eax, $c0000102
        test ecx, ecx
        je :FileCluster.end

    FileCluster.next:
        mov ecx, [esi+:File.LastCluster]
        xor eax, eax
        cmp edi, [esi+:File.LastIndex]
        je :FileCluster.end

        call :ReadFat
        test eax, eax
        jne :FileCluster.end

        mov eax, $c0000102
        cmp ecx, $ffffffff
        je :FileCluster.end

        mov [esi+:File.LastCluster], ecx
        inc dword ptr [esi+:File.LastIndex]
        jmp :FileCluster.next

    FileCluster.end:
        pop edi
        ret


//------------------------------------------------------------------------------
GrowFile:                                   // ecx = clusters that it needs. Gives the status. Changes ecx, edx
    push edi
    mov edi, ecx
    xor eax, eax
    test edi, edi
    je :GrowFile.end
    cmp [esi+:File.Sector], eax
    jne :GrowFile.next

    call :NewCluster
    test eax, eax
    jne :GrowFile.end

    mov [esi+:File.Sector], ecx
    call :StoreFile
    test eax, eax
    jne :GrowFile.end

    GrowFile.next:
        lea ecx, [edi-1]
        call :FileCluster                   // or as far as it goes
        test eax, eax
        je :GrowFile.end
        cmp eax, $c0000102
        jne :GrowFile.end

        mov ecx, [esi+:File.LastCluster]    // is that its end?
        call :ReadFat
        test eax, eax
        jne :GrowFile.end

        mov eax, $c0000102
        cmp ecx, $ffffffff
        jne :GrowFile.end

        call :NewCluster
        test eax, eax
        jne :GrowFile.end

        push ecx
        mov edx, ecx
        mov ecx, [esi+:File.LastCluster]
        call :WriteFat
        pop ecx
        test eax, eax
        jne :GrowFile.end

        mov [esi+:File.LastCluster], ecx
        inc dword ptr [esi+:File.LastIndex]
        jmp :GrowFile.next

    GrowFile.end:
        pop edi
        ret


//------------------------------------------------------------------------------
TrimFile:                                   // ecx = clusters that it keeps. Gives the status. Changes ecx, edx
    test ecx, ecx
    jne :TrimFile.part

    mov ecx, [esi+:File.Sector]
    mov dword ptr [esi+:File.Sector], 0
    push ecx
    call :StoreFile
    pop ecx
    test eax, eax
    jne :TrimFile.end

    jmp :TrimFile.free

    TrimFile.part:
        dec ecx
        call :FileCluster
        cmp eax, $c0000102                  // it has not even as many
        je :TrimFile.good
        test eax, eax
        jne :TrimFile.end

        push ecx
        call :ReadFat
        pop edx
        test eax, eax
        jne :TrimFile.end
        cmp ecx, $ffffffff
        je :TrimFile.end

        push ecx
        mov ecx, edx
        or edx, $ffffffff
        call :WriteFat
        pop ecx
        test eax, eax
        jne :TrimFile.end

    TrimFile.free:
        call :FreeClusters
        push eax
        mov ecx, :ForgetCluster             // other handles may know one that is gone
        call :EachHandle
        pop eax
        ret

    TrimFile.good:
        xor eax, eax

    TrimFile.end:
        ret


//------------------------------------------------------------------------------
ResizeFile:                                 // ecx = bytes. Gives the status. Changes ecx, edx
    push edi
    mov edi, ecx
    mov eax, ecx
    call :ClustersOf
    cmp edi, [esi+:File.Size]
    jbe :ResizeFile.smaller

    call :GrowFile
    test eax, eax
    je :ResizeFile.size

    push eax                                // no room: as it was
    mov eax, [esi+:File.Size]
    call :ClustersOf
    call :TrimFile
    pop eax
    jmp :ResizeFile.end

    ResizeFile.smaller:
        call :TrimFile
        test eax, eax
        jne :ResizeFile.end

    ResizeFile.size:
        mov [esi+:File.Size], edi
        call :StoreFile

    ResizeFile.end:
        pop edi
        ret


//------------------------------------------------------------------------------
// Calls a function for each file object with the entry of this one, also for itself
//------------------------------------------------------------------------------
EachHandle:                                 // ecx = function: gets eax = object, may change eax. Changes ecx, edx
    push edi
    mov edx, [:K.Files]

    EachHandle.next:
        test edx, edx
        je :EachHandle.end

        mov edi, [edx+:File.Next]
        mov eax, [esi+:File.EntrySector]
        cmp eax, [edx+:File.EntrySector]
        jne :EachHandle.other

        mov eax, [esi+:File.EntryPlace]
        cmp eax, [edx+:File.EntryPlace]
        jne :EachHandle.other

        mov eax, edx
        call ecx

    EachHandle.other:
        mov edx, edi
        jmp :EachHandle.next

    EachHandle.end:
        pop edi
        ret


//------------------------------------------------------------------------------
ForgetCluster:                              // for EachHandle
    mov dword ptr [eax+:File.LastCluster], 0
    ret


//------------------------------------------------------------------------------
SetDeleted:                                 // for EachHandle
    mov dword ptr [eax+:File.Deleted], 1
    ret


//------------------------------------------------------------------------------
ClearDeleted:                               // for EachHandle
    mov dword ptr [eax+:File.Deleted], 0
    ret


//------------------------------------------------------------------------------
DeleteEntry:                                // Takes the file off the disk. Gives the status. Changes ecx, edx
    call :FileEntry
    jne :DeleteEntry.end

    mov byte ptr [edx], $e5
    call :MarkBlock
    mov ecx, [edx+:Fat.Cluster]
    jmp :FreeClusters

    DeleteEntry.end:
        ret


//------------------------------------------------------------------------------
// Is what K.Found has open? Then eax = one of its file objects, else 0.
//------------------------------------------------------------------------------
FindOpen:                                   // Changes ecx
    mov eax, [:K.Files]

    FindOpen.next:
        test eax, eax
        je :FindOpen.end

        mov ecx, [eax+:File.EntrySector]
        cmp ecx, [:K.FoundSector]
        jne :FindOpen.other

        mov ecx, [eax+:File.EntryPlace]
        cmp ecx, [:K.FoundPlace]
        je :FindOpen.end

    FindOpen.other:
        mov eax, [eax+:File.Next]
        jmp :FindOpen.next

    FindOpen.end:
        ret


//------------------------------------------------------------------------------
// Moves the file to K.NewName in the folder K.FoundParent, of the same volume
//------------------------------------------------------------------------------
MoveFile:                                   // Gives the status. Changes ecx, edx
    push edi
    call :GoodName
    test eax, eax
    jne :MoveFile.end

    mov ecx, [:K.FoundParent]
    cmp ecx, [esi+:File.Parent]
    jne :MoveFile.folder

    call :FileEntry
    jne :MoveFile.end

    call :PutName
    call :MarkBlock
    xor eax, eax
    jmp :MoveFile.end

    MoveFile.folder:
        call :FreeEntry
        test eax, eax
        jne :MoveFile.end

    call :FileEntry                         // the old one, also in a register: scans go on to others
    jne :MoveFile.end

    push esi
    mov esi, edx
    mov edi, :K.EntryCopy
    mov ecx, 16
    rep movsd
    pop esi
    mov byte ptr [edx], $e5
    call :MarkBlock

    mov ecx, [:K.ScanSector]
    call :GetBlock
    test eax, eax
    jne :MoveFile.end

    add edx, [:K.ScanPlace]
    push esi
    mov esi, :K.EntryCopy
    mov edi, edx
    mov ecx, 16
    rep movsd
    pop esi
    call :PutName
    call :MarkBlock
    mov ecx, :PlaceHandle
    call :EachHandle
    mov eax, esi
    call :PlaceObject
    xor eax, eax

    MoveFile.end:
        pop edi
        ret


//------------------------------------------------------------------------------
PlaceHandle:                                // for EachHandle
    cmp eax, esi                            // this one is what the others are compared with
    je :PlaceHandle.end

    call :PlaceObject

    PlaceHandle.end:
        ret


//------------------------------------------------------------------------------
PlaceObject:                                // eax = object. Its entry is the one of the last scan
    push dword ptr [:K.ScanSector]
    pop dword ptr [eax+:File.EntrySector]
    push dword ptr [:K.ScanPlace]
    pop dword ptr [eax+:File.EntryPlace]
    push dword ptr [:K.FoundParent]
    pop dword ptr [eax+:File.Parent]
    ret


//==============================================================================
// Transfers
//==============================================================================

//------------------------------------------------------------------------------
// Between memory and a file or a volume itself. The file has clusters for all of it.
//------------------------------------------------------------------------------
MoveData:                                   // Place, Buffer, Size, 1: write. Gives the status. Changes ecx, edx
    push ebp
    mov ebp, esp
    push edi
    sub esp, 12                             // ebp-8: first sector, ebp-12: sectors in a row, ebp-16: wanted
    mov edi, [ebp+12]

    MoveData.next:
        xor eax, eax
        cmp [ebp+16], eax
        je :MoveData.end
        cmp dword ptr [esi+:File.EntryPlace], $ffffffff
        jne :MoveData.cluster

        mov eax, [ebp+8]                    // volume
        shr eax, 9
        add eax, [ebx+:Vol.Start]
        mov [ebp-8], eax
        mov dword ptr [ebp-12], :Disk.MostSectors
        jmp :MoveData.kind

    MoveData.cluster:
        mov eax, [ebp+8]
        mov ecx, [ebx+:Vol.Shift]
        add ecx, 9
        shr eax, cl
        mov ecx, eax
        call :FileCluster
        test eax, eax
        jne :MoveData.end

        call :ClusterSector
        mov [ebp-8], ecx
        mov eax, 1
        mov ecx, [ebx+:Vol.Shift]
        shl eax, cl
        lea edx, [eax-1]
        mov ecx, [ebp+8]
        shr ecx, 9
        and ecx, edx
        add [ebp-8], ecx
        sub eax, ecx
        mov [ebp-12], eax

    MoveData.kind:
        cmp dword ptr [ebx+:Vol.Start], 0   // devices of programs move whole blocks only
        jl :MoveData.part
        test dword ptr [ebp+8], $01ff
        jne :MoveData.part
        cmp dword ptr [ebp+16], $0200
        jb :MoveData.part
        test edi, 1
        jne :MoveData.part

        mov eax, [ebp+16]
        shr eax, 9
        cmp eax, :Disk.MostSectors
        jbe :MoveData.wanted

        mov eax, :Disk.MostSectors

    MoveData.wanted:
        mov [ebp-16], eax

    MoveData.row:                           // do the next clusters follow on the disk?
        mov eax, [ebp-12]
        cmp eax, [ebp-16]
        jae :MoveData.whole

        mov ecx, [esi+:File.LastIndex]
        inc ecx
        push dword ptr [esi+:File.LastCluster]
        call :FileCluster
        pop edx
        test eax, eax
        jne :MoveData.end

        inc edx
        cmp ecx, edx
        jne :MoveData.short

        mov eax, 1
        mov ecx, [ebx+:Vol.Shift]
        shl eax, cl
        add [ebp-12], eax
        jmp :MoveData.row

    MoveData.short:
        mov eax, [ebp-12]
        mov [ebp-16], eax

    MoveData.whole:
        mov ecx, [ebp-8]
        mov edx, [ebp-16]
        call :DropBlocks
        test eax, eax
        jne :MoveData.end

        push dword ptr [ebp-16]
        mov ecx, [ebp-8]
        mov edx, edi
        mov al, :Disk.Read
        cmp dword ptr [ebp+20], 0
        je :MoveData.go

        mov al, :Disk.Write

    MoveData.go:
        call :MoveSectors
        test eax, eax
        jne :MoveData.end

        mov ecx, [ebp-16]
        shl ecx, 9
        add edi, ecx
        jmp :MoveData.on

    MoveData.part:
        mov ecx, [ebp-8]
        call :GetBlock
        test eax, eax
        jne :MoveData.end

        mov eax, [ebp+8]
        and eax, $01ff
        add edx, eax
        mov ecx, $0200
        sub ecx, eax
        cmp ecx, [ebp+16]
        jbe :MoveData.copy

        mov ecx, [ebp+16]

    MoveData.copy:
        push esi
        push ecx
        cmp dword ptr [ebp+20], 0
        je :MoveData.read

        call :MarkBlock
        mov esi, edi
        mov edi, edx
        rep movsb
        mov edi, esi
        jmp :MoveData.copied

    MoveData.read:
        mov esi, edx
        rep movsb

    MoveData.copied:
        pop ecx
        pop esi

    MoveData.on:
        add [ebp+8], ecx
        sub [ebp+16], ecx
        jmp :MoveData.next

    MoveData.end:
        add esp, 12
        pop edi
        pop ebp
        ret 16


memalign quad

VolumeTable:                                // first sector, sectors
    .word 0, 0                              // 0: the whole disk
    .word $0055f400, $0098f800              // 1: E, saved data
    .word $00465400, $000fa000              // 2: C, system
    .word $00000400, $00177000              // 3: X, for programs
    .word $00177400, $00177000              // 4: Y
    .word $002ee400, $00177000              // 5: Z

define WrongCount           13

WrongLetters:                               // " * + , / : ; < = > ? \ |
    .byte $22, $2a, $2b, $2c, $2f, $3a, $3b, $3c, $3d, $3e, $3f, $5c, $7c
