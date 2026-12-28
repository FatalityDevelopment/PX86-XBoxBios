/*******************************************************************************
 Kernel - memory

 $00010000  virtual memory of programs, up to $7fff0000
 $80000000  physical memory
 $c0000000  page tables, and at $c0300000 the page directory
 $d0000000  system memory, up to $e0000000: stacks and large blocks

 The functions without an exported name run at level 2 or above.
 ******************************************************************************/

processor x86


//==============================================================================
// Setup
//==============================================================================

SetupMemory:
    push edi
    mov ecx, $0277                          // how pages are cached, by their bits 3 and 4:
    mov eax, $00070106                      //   normal, write combined, two kinds of uncached
    mov edx, eax
    wrmsr
    mov dword ptr [:K.FreePages], 16384
    mov dword ptr [:K.PageHint], 16384
    mov dword ptr [:K.RegionsEnd], :Kernel.Regions
    mov dword ptr [:K.SystemHint], $d0000000
    xor ecx, ecx                            // up to the end of the kernel
    mov edx, $58
    call :SetupMemory.fixed
    mov ecx, $3eb4                          // screen and GPU
    mov edx, $014c
    call :SetupMemory.fixed
    pop edi
    ret

    SetupMemory.fixed:
        lea edi, [ecx+:Kernel.PageUse]
        mov ecx, edx
        sub [:K.FreePages], ecx
        mov al, :Page.Fixed
        rep stosb
        ret


//==============================================================================
// Pages
//==============================================================================

// The highest free page: programs ask for blocks at fixed addresses right behind the kernel
AllocatePage:                               // dl = use. Gives the physical address or 0. Changes ecx
    mov eax, [:K.PageHint]

    AllocatePage.next:
        dec eax
        js :AllocatePage.none
        cmp byte ptr [eax+:Kernel.PageUse], 0
        jne :AllocatePage.next

    mov [eax+:Kernel.PageUse], dl
    mov [:K.PageHint], eax
    dec dword ptr [:K.FreePages]
    shl eax, 12
    ret

    AllocatePage.none:
        xor eax, eax
        mov [:K.PageHint], eax
        ret


//------------------------------------------------------------------------------
FreePage:                                   // eax = physical address. Changes it
    shr eax, 12
    mov byte ptr [eax+:Kernel.PageUse], 0
    inc dword ptr [:K.FreePages]
    inc eax
    cmp eax, [:K.PageHint]
    jbe :FreePage.end

    mov [:K.PageHint], eax

    FreePage.end:
        ret


//------------------------------------------------------------------------------
ClearPage:                                  // eax = physical address. Keeps all registers
    push eax
    push ecx
    push edi
    lea edi, [eax+$80000000]
    xor eax, eax
    mov ecx, 1024
    rep stosd
    pop edi
    pop ecx
    pop eax
    ret


//==============================================================================
// Page tables
//==============================================================================

//------------------------------------------------------------------------------
// Where the table's entry of an address is. Makes the table if there is none, and
// splits a 4 MB page into 1024 small ones.
//------------------------------------------------------------------------------
GetPte:                                     // ecx = address. Gives the entry's address, or 0 without memory
    push ebx
    push esi
    push ecx
    mov ebx, ecx
    shr ebx, 22
    lea ebx, [ebx*4+$c0300000]
    mov esi, [ebx]
    test esi, 1
    je :GetPte.new
    test esi, $80
    jne :GetPte.split

    GetPte.found:
        pop ecx
        mov eax, ecx
        shr eax, 12
        lea eax, [eax*4+$c0000000]
        pop esi
        pop ebx
        ret

    GetPte.new:
        mov dl, :Page.Table
        call :AllocatePage
        test eax, eax
        je :GetPte.none

        call :ClearPage
        jmp :GetPte.set

    GetPte.split:
        mov dl, :Page.Table
        call :AllocatePage
        test eax, eax
        je :GetPte.none

        push eax
        push edi
        lea edi, [eax+$80000000]
        mov eax, esi
        and eax, $ffffff7f
        or eax, :Pte.Used
        mov ecx, 1024

    GetPte.small:
        mov [edi], eax
        add edi, 4
        add eax, $1000
        dec ecx
        jne :GetPte.small

        pop edi
        pop eax

    GetPte.set:
        or eax, $63
        mov [ebx], eax
        mov eax, cr3
        mov cr3, eax
        jmp :GetPte.found

    GetPte.none:
        pop ecx
        xor eax, eax
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
// The entry as it is, also of a 4 MB page: that gives its own with the right address
//------------------------------------------------------------------------------
ReadPte:                                    // ecx = address. Gives it or 0. Changes edx
    mov edx, ecx
    shr edx, 22
    mov eax, [edx*4+$c0300000]
    test al, 1
    je :ReadPte.none
    test al, $80
    jne :ReadPte.large

    mov edx, ecx
    shr edx, 12
    mov eax, [edx*4+$c0000000]
    ret

    ReadPte.large:
        mov edx, ecx
        and edx, $003ff000
        and eax, $ffc0007f
        or eax, edx
        or eax, :Pte.Used
        ret

    ReadPte.none:
        xor eax, eax
        ret


//------------------------------------------------------------------------------
// Protection as programs name it: 1 none, 2 read, 4 write, $10 to $40 the same
// with execute, and with it $100 guard, $200 uncached, $400 write combined
//------------------------------------------------------------------------------
PteFromProtect:                             // ecx = protection. Gives the entry's bits or 0. Changes edx
    mov eax, :Pte.Used
    movzx edx, cl
    cmp edx, 1
    je :PteFromProtect.end

    or eax, $61
    test edx, $32
    jne :PteFromProtect.single

    or eax, $02
    test edx, $44
    je :PteFromProtect.failed

    PteFromProtect.single:                  // one of them, not two
        push ecx
        lea ecx, [edx-1]
        test ecx, edx
        pop ecx
        jne :PteFromProtect.failed

    test ecx, $0200
    je :PteFromProtect.combined

    or eax, $18

    PteFromProtect.combined:
        test ecx, $0400
        je :PteFromProtect.guard

        or eax, $08

    PteFromProtect.guard:
        test ecx, $0100
        je :PteFromProtect.end

        xor eax, :Pte.Guard+1

    PteFromProtect.end:
        ret

    PteFromProtect.failed:
        xor eax, eax
        ret


//------------------------------------------------------------------------------
ProtectFromPte:                             // eax = entry. Gives the protection. Changes edx
    mov edx, eax
    mov eax, 1
    test edx, :Pte.Guard+1
    je :ProtectFromPte.end

    inc eax
    test dl, $02
    je :ProtectFromPte.guard

    mov eax, 4

    ProtectFromPte.guard:
        test edx, :Pte.Guard
        je :ProtectFromPte.cache

        or eax, $0100

    ProtectFromPte.cache:
        test dl, $08
        je :ProtectFromPte.end

        test dl, $10
        jne :ProtectFromPte.uncached

        or eax, $0400
        ret

    ProtectFromPte.uncached:
        or eax, $0200

    ProtectFromPte.end:
        ret


//------------------------------------------------------------------------------
ProtectPages:                               // ecx = address, edx = count, eax = new bits. Pages that are not there stay so
    push ebx
    push esi
    push edi
    mov ebx, ecx
    mov esi, edx
    mov edi, eax

    ProtectPages.next:
        mov ecx, ebx
        call :GetPte
        test eax, eax
        je :ProtectPages.end

        mov edx, [eax]
        test edx, edx
        je :ProtectPages.skip

        and edx, $fffff200
        or edx, edi
        mov [eax], edx
        invlpg [ebx]

    ProtectPages.skip:
        add ebx, $1000
        dec esi
        jne :ProtectPages.next

    ProtectPages.end:
        pop edi
        pop esi
        pop ebx
        ret


//==============================================================================
// Contiguous memory: at $80000000, from the end downwards
//==============================================================================

MmAllocateContiguousMemory:                 // Size
    mov ecx, [esp+4]
    xor eax, eax
    push 4
    push eax
    push $ffffffff
    push eax
    push ecx
    call :MmAllocateContiguousMemoryEx
    ret 4


//------------------------------------------------------------------------------
MmAllocateContiguousMemoryEx:               // Size, Lowest, Highest, Alignment, Protect. Gives the address or 0
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [ebp+24]
    call :PteFromProtect
    push eax                                // new bits
    test eax, eax
    je :MmAllocateContiguousMemoryEx.failed

    mov ebx, [ebp+8]                        // pages
    dec ebx
    shr ebx, 12
    inc ebx
    cmp dword ptr [ebp+8], 0
    je :MmAllocateContiguousMemoryEx.failed
    cmp ebx, 16384
    ja :MmAllocateContiguousMemoryEx.failed

    mov edx, [ebp+20]                       // alignment in pages, as a mask
    shr edx, 12
    jne :MmAllocateContiguousMemoryEx.align

    inc edx

    MmAllocateContiguousMemoryEx.align:
        neg edx
        mov esi, [ebp+16]                   // first page behind the block
        shr esi, 12
        inc esi
        cmp esi, 16384
        jbe :MmAllocateContiguousMemoryEx.next

        mov esi, 16384

    MmAllocateContiguousMemoryEx.next:
        sub esi, ebx
        js :MmAllocateContiguousMemoryEx.failed

        and esi, edx
        mov eax, [ebp+12]
        add eax, $0fff
        shr eax, 12
        cmp esi, eax
        jb :MmAllocateContiguousMemoryEx.failed

        lea edi, [esi+ebx]

    MmAllocateContiguousMemoryEx.check:
        dec edi
        cmp byte ptr [edi+:Kernel.PageUse], 0
        jne :MmAllocateContiguousMemoryEx.used
        cmp edi, esi
        jne :MmAllocateContiguousMemoryEx.check

        jmp :MmAllocateContiguousMemoryEx.found

    MmAllocateContiguousMemoryEx.used:
        mov esi, edi
        jmp :MmAllocateContiguousMemoryEx.next

    MmAllocateContiguousMemoryEx.found:
        add edi, :Kernel.PageUse
        mov al, :Page.Contiguous
        mov ecx, ebx
        rep stosb
        sub [:K.FreePages], ebx
        mov [esi*2+:Kernel.PageCount], bx
        shl esi, 12
        or esi, $80000000
        pop eax
        cmp eax, :Pte.Normal
        je :MmAllocateContiguousMemoryEx.done

        mov ecx, esi
        mov edx, ebx
        call :ProtectPages
        jmp :MmAllocateContiguousMemoryEx.done

    MmAllocateContiguousMemoryEx.failed:
        pop eax
        xor esi, esi

    MmAllocateContiguousMemoryEx.done:
        pop ecx
        call :KfLowerIrql
        mov eax, esi
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 20


//------------------------------------------------------------------------------
MmFreeContiguousMemory:                     // Address
    push ebx
    push esi
    push edi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ebx, [esp+20]
    mov esi, ebx
    and esi, $7fffffff
    shr esi, 12
    cmp esi, 16384
    jae :MmFreeContiguousMemory.end
    cmp byte ptr [esi+:Kernel.PageUse], :Page.Contiguous
    jne :MmFreeContiguousMemory.end

    movzx edi, word ptr [esi*2+:Kernel.PageCount]
    test edi, edi
    je :MmFreeContiguousMemory.end

    mov word ptr [esi*2+:Kernel.PageCount], 0

    MmFreeContiguousMemory.next:
        mov ecx, ebx
        call :ReadPte
        and eax, $1b                        // back to normal
        cmp eax, $03
        je :MmFreeContiguousMemory.free

        mov ecx, ebx
        mov edx, 1
        mov eax, :Pte.Normal
        call :ProtectPages

    MmFreeContiguousMemory.free:
        mov eax, ebx
        and eax, $7fffffff
        call :FreePage
        add ebx, $1000
        dec edi
        jne :MmFreeContiguousMemory.next

    MmFreeContiguousMemory.end:
        pop ecx
        call :KfLowerIrql
        pop edi
        pop esi
        pop ebx
        ret 4


//------------------------------------------------------------------------------
// The GPU's memory at the end. All but what is asked for becomes free.
//------------------------------------------------------------------------------
MmClaimGpuInstanceMemory:                   // Size or -1, address for the bytes behind it. Gives its end
    push ebx
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+16]
    mov dword ptr [ecx], $00010000
    mov ecx, [esp+12]
    cmp ecx, $ffffffff
    je :MmClaimGpuInstanceMemory.end

    add ecx, $0fff
    shr ecx, 12
    mov ebx, $3ff0
    sub ebx, ecx                            // first page of it

    MmClaimGpuInstanceMemory.next:
        dec ebx
        cmp ebx, $3fe0
        jl :MmClaimGpuInstanceMemory.end
        cmp byte ptr [ebx+:Kernel.PageUse], :Page.Fixed
        jne :MmClaimGpuInstanceMemory.next

        mov eax, ebx
        shl eax, 12
        call :FreePage
        jmp :MmClaimGpuInstanceMemory.next

    MmClaimGpuInstanceMemory.end:
        pop ecx
        call :KfLowerIrql
        mov eax, $83ff0000
        pop ebx
        ret 8


//==============================================================================
// System memory: whole pages that need not be next to each other
//==============================================================================

SystemAllocate:                             // ecx = pages, edx = new bits, al = use, ah = 1: guard page first. Gives the address or 0
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 12
    mov [ebp-16], edx
    mov [ebp-20], eax
    mov [ebp-24], ecx
    test ecx, ecx
    je :SystemAllocate.failed
    cmp ecx, [:K.FreePages]
    ja :SystemAllocate.failed

    mov ebx, [:K.SystemHint]

    SystemAllocate.search:
        mov esi, ebx                        // start of a free range
        xor edi, edi

    SystemAllocate.next:
        cmp ebx, $e0000000
        jae :SystemAllocate.failed

        mov ecx, ebx
        call :ReadPte
        add ebx, $1000
        test eax, eax
        jne :SystemAllocate.search

        inc edi
        cmp edi, [ebp-24]
        jne :SystemAllocate.next

    cmp esi, [:K.SystemHint]                // the hint moves if this begins there
    jne :SystemAllocate.fill

    mov [:K.SystemHint], ebx

    SystemAllocate.fill:
        mov ebx, esi
        mov edi, [ebp-24]
        cmp byte ptr [ebp-19], 0
        je :SystemAllocate.page

        mov ecx, ebx
        call :GetPte
        test eax, eax
        je :SystemAllocate.undo

        mov dword ptr [eax], :Pte.Guard
        jmp :SystemAllocate.filled

    SystemAllocate.page:
        mov ecx, ebx
        call :GetPte
        test eax, eax
        je :SystemAllocate.undo

        push eax
        mov dl, [ebp-20]
        call :AllocatePage
        pop edx
        test eax, eax
        je :SystemAllocate.undo

        or eax, [ebp-16]
        cmp edi, 1
        jne :SystemAllocate.set

        or eax, :Pte.End

    SystemAllocate.set:
        mov [edx], eax

    SystemAllocate.filled:
        add ebx, $1000
        dec edi
        jne :SystemAllocate.page

        mov eax, esi
        jmp :SystemAllocate.end

    SystemAllocate.undo:
        cmp ebx, esi
        je :SystemAllocate.failed

        lea ecx, [ebx-$1000]                // what there is ends here
        call :GetPte
        or dword ptr [eax], :Pte.End
        mov ecx, esi
        call :SystemFree

    SystemAllocate.failed:
        xor eax, eax

    SystemAllocate.end:
        add esp, 12
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret


//------------------------------------------------------------------------------
SystemFree:                                 // ecx = address. Gives the number of pages
    push ebx
    push esi
    push edi
    mov ebx, ecx
    xor edi, edi
    cmp ebx, [:K.SystemHint]
    jae :SystemFree.next

    mov [:K.SystemHint], ebx

    SystemFree.next:
        mov ecx, ebx
        call :ReadPte
        test eax, eax
        je :SystemFree.end

        mov esi, eax
        mov edx, ebx
        shr edx, 12
        mov dword ptr [edx*4+$c0000000], 0
        invlpg [ebx]
        and eax, $fffff000
        je :SystemFree.guard

        call :FreePage

    SystemFree.guard:
        inc edi
        add ebx, $1000
        test esi, :Pte.End
        je :SystemFree.next

    SystemFree.end:
        mov eax, edi
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
MmAllocateSystemMemory:                     // Size, Protect. Gives the address or 0
    push ebx
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+16]
    call :PteFromProtect
    xor ebx, ebx
    test eax, eax
    je :MmAllocateSystemMemory.end

    mov edx, eax
    mov ecx, [esp+12]
    add ecx, $0fff
    shr ecx, 12
    mov eax, :Page.System
    call :SystemAllocate
    mov ebx, eax

    MmAllocateSystemMemory.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop ebx
        ret 8


//------------------------------------------------------------------------------
MmFreeSystemMemory:                         // Address, Size. Gives the number of pages
    push ebx
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+12]
    call :SystemFree
    mov ebx, eax
    pop ecx
    call :KfLowerIrql
    mov eax, ebx
    pop ebx
    ret 8


//------------------------------------------------------------------------------
// The page in front of a stack is left out, so that running over it is a fault
//------------------------------------------------------------------------------
MmCreateKernelStack:                        // Size, Debugger. Gives the end or 0
    push ebx
    push esi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov esi, [esp+16]
    add esi, $0fff
    shr esi, 12
    xor ebx, ebx
    lea ecx, [esi+1]
    mov edx, :Pte.Normal
    mov eax, :Page.Stack+$100
    call :SystemAllocate
    test eax, eax
    je :MmCreateKernelStack.end

    add [:K.StackPages], esi
    inc esi
    shl esi, 12
    lea ebx, [eax+esi]

    MmCreateKernelStack.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
MmDeleteKernelStack:                        // End, Start
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+12]
    sub ecx, $1000
    call :SystemFree
    dec eax
    sub [:K.StackPages], eax
    pop ecx
    call :KfLowerIrql
    ret 8


//==============================================================================
// Devices: they always have their physical address
//==============================================================================

MmMapIoSpace:                               // Physical address, Size, Protect. Gives the address or 0
    mov eax, [esp+4]
    cmp eax, $04000000
    jb :MmMapIoSpace.memory
    cmp eax, $f0000000
    jae :MmMapIoSpace.end

    xor eax, eax
    ret 12

    MmMapIoSpace.memory:
        or eax, $80000000

    MmMapIoSpace.end:
        ret 12


//------------------------------------------------------------------------------
MmUnmapIoSpace:                             // Address, Size
    ret 8


//==============================================================================
// Questions and changes, for all kinds of memory
//==============================================================================

MmGetPhysicalAddress:                       // Address. Gives 0 if there is nothing
    mov ecx, [esp+4]
    call :ReadPte
    test eax, $fffff001                     // the first page's address is 0
    je :MmGetPhysicalAddress.none

    and eax, $fffff000
    and ecx, $0fff
    or eax, ecx
    ret 4

    MmGetPhysicalAddress.none:
        xor eax, eax
        ret 4


//------------------------------------------------------------------------------
MmIsAddressValid:                           // Address
    mov ecx, [esp+4]
    call :ReadPte
    and eax, 1
    ret 4


//------------------------------------------------------------------------------
MmQueryAddressProtect:                      // Address. Gives 0 if there is nothing
    mov ecx, [esp+4]
    call :ReadPte
    test eax, eax
    je :MmQueryAddressProtect.end

    call :ProtectFromPte

    MmQueryAddressProtect.end:
        ret 4


//------------------------------------------------------------------------------
MmSetAddressProtect:                        // Address, Size, Protect
    push ebx
    call :KeRaiseIrqlToDpcLevel
    mov ebx, eax
    mov ecx, [esp+16]
    call :PteFromProtect
    test eax, eax
    je :MmSetAddressProtect.end

    mov ecx, [esp+8]
    mov edx, ecx
    add edx, [esp+12]
    add edx, $0fff
    and ecx, $fffff000
    sub edx, ecx
    shr edx, 12
    je :MmSetAddressProtect.end

    call :ProtectPages

    MmSetAddressProtect.end:
        mov ecx, ebx
        call :KfLowerIrql
        pop ebx
        ret 12


//------------------------------------------------------------------------------
MmQueryAllocationSize:                      // Address. Gives the bytes
    push ebx
    mov ebx, [esp+8]
    cmp ebx, $d0000000
    jae :MmQueryAllocationSize.system

    mov ecx, ebx
    and ecx, $7fffffff
    shr ecx, 12
    xor eax, eax
    cmp ecx, 16384
    jae :MmQueryAllocationSize.end

    movzx eax, word ptr [ecx*2+:Kernel.PageCount]
    shl eax, 12

    MmQueryAllocationSize.end:
        pop ebx
        ret 4

    MmQueryAllocationSize.system:
        mov ecx, ebx
        call :ReadPte
        test eax, eax
        je :MmQueryAllocationSize.last

        add ebx, $1000
        test eax, :Pte.End
        je :MmQueryAllocationSize.system

    MmQueryAllocationSize.last:
        mov eax, ebx
        sub eax, [esp+8]
        pop ebx
        ret 4


//------------------------------------------------------------------------------
MmQueryStatistics:                          // address of size and 8 values
    mov ecx, [esp+4]
    mov eax, $c000000d
    cmp dword ptr [ecx], 36
    jne :MmQueryStatistics.end

    mov dword ptr [ecx+4], 16384            // pages: all, free
    mov eax, [:K.FreePages]
    mov [ecx+8], eax
    mov eax, [:K.Committed]                 // bytes of virtual memory
    mov [ecx+12], eax
    mov eax, [:K.Reserved]
    mov [ecx+16], eax
    mov dword ptr [ecx+20], 0               // pages: file cache, pool, stacks, program
    mov eax, [:K.PoolPages]
    mov [ecx+24], eax
    mov eax, [:K.StackPages]
    mov [ecx+28], eax
    mov dword ptr [ecx+32], 0
    xor eax, eax

    MmQueryStatistics.end:
        ret 4


//------------------------------------------------------------------------------
// Pages never leave memory here, so there is nothing to lock
//------------------------------------------------------------------------------
MmLockUnlockBufferPages:                    // Address, Size, Unlock
    ret 12


//------------------------------------------------------------------------------
MmPersistContiguousMemory:                  // Address, Size, 1: keep it over a restart
    ret 12


//------------------------------------------------------------------------------
MmLockUnlockPhysicalPage:                   // Physical address, Unlock
    ret 8


//==============================================================================
// Pool: blocks of 16, 32 ... 2048 bytes, and whole pages of system memory
//==============================================================================

ExAllocatePool:                             // Size
    push 0
    push dword ptr [esp+8]
    call :ExAllocatePoolWithTag
    ret 4


//------------------------------------------------------------------------------
ExAllocatePoolWithTag:                      // Size, Tag. Gives the address or 0
    push ebx
    push esi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+16]
    cmp ecx, 2048
    ja :ExAllocatePoolWithTag.large
    cmp ecx, 1                              // 0 is like 1
    adc ecx, $ffffffff
    or ecx, 15
    bsr ebx, ecx
    sub ebx, 3                              // number of the list
    mov eax, [ebx*4+:K.Pool]
    test eax, eax
    jne :ExAllocatePoolWithTag.take

    lea edx, [ebx+:Page.Pool]
    call :AllocatePage
    test eax, eax
    je :ExAllocatePoolWithTag.end

    inc dword ptr [:K.PoolPages]
    or eax, $80000000
    mov ecx, ebx
    mov esi, 16
    shl esi, cl
    lea ecx, [eax+$1000]
    xor edx, edx

    ExAllocatePoolWithTag.split:            // from the last block to the first
        sub ecx, esi
        mov [ecx], edx
        mov edx, ecx
        cmp ecx, eax
        jne :ExAllocatePoolWithTag.split

    ExAllocatePoolWithTag.take:
        mov ecx, [eax]
        mov [ebx*4+:K.Pool], ecx
        jmp :ExAllocatePoolWithTag.end

    ExAllocatePoolWithTag.large:
        xor eax, eax
        cmp ecx, $04000000
        ja :ExAllocatePoolWithTag.end

        add ecx, $0fff
        shr ecx, 12
        mov edx, :Pte.Normal
        mov eax, :Page.System
        call :SystemAllocate

    ExAllocatePoolWithTag.end:
        mov ebx, eax
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
ExFreePool:                                 // Address
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [esp+8]
    cmp ecx, $d0000000
    jae :ExFreePool.large

    mov eax, ecx
    and eax, $7fffffff
    shr eax, 12
    movzx eax, byte ptr [eax+:Kernel.PageUse]
    sub eax, :Page.Pool
    cmp eax, 7
    ja :ExFreePool.end

    mov edx, [eax*4+:K.Pool]
    mov [ecx], edx
    mov [eax*4+:K.Pool], ecx
    jmp :ExFreePool.end

    ExFreePool.large:
        call :SystemFree

    ExFreePool.end:
        pop ecx
        call :KfLowerIrql
        ret 4


//------------------------------------------------------------------------------
ExQueryPoolBlockSize:                       // Address
    mov ecx, [esp+4]
    cmp ecx, $d0000000
    jae :MmQueryAllocationSize

    and ecx, $7fffffff
    shr ecx, 12
    mov cl, [ecx+:Kernel.PageUse]
    sub cl, :Page.Pool
    mov eax, 16
    shl eax, cl
    ret 4
