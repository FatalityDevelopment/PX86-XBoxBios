/*******************************************************************************
 Kernel - virtual memory of programs

 Kernel.Regions has what is reserved, sorted by address. A page with an entry in
 the page tables is committed.
 ******************************************************************************/

processor x86


//==============================================================================
// Regions. All of this happens at level 2.
//==============================================================================

FindRegion:                                 // ecx = address. eax = its region or 0, edx = the first that ends behind it
    mov edx, :Kernel.Regions

    FindRegion.next:
        cmp edx, [:K.RegionsEnd]
        je :FindRegion.none

        mov eax, [edx+:Region.Base]
        add eax, [edx+:Region.Size]
        cmp ecx, eax
        jb :FindRegion.found

        add edx, 16
        jmp :FindRegion.next

    FindRegion.found:
        mov eax, edx
        cmp ecx, [edx+:Region.Base]
        jae :FindRegion.end

    FindRegion.none:
        xor eax, eax

    FindRegion.end:
        ret


//------------------------------------------------------------------------------
InsertRegion:                               // edx = place, ecx = base, eax = size. Gives 0 if the table is full
    push esi
    push edi
    mov edi, [:K.RegionsEnd]
    cmp edi, :Kernel.RegionsEnd
    je :InsertRegion.full

    add dword ptr [:K.RegionsEnd], 16
    push ecx
    mov ecx, edi
    sub ecx, edx
    shr ecx, 2
    lea esi, [edi-4]
    add edi, 12
    std
    rep movsd
    cld
    pop ecx
    mov [edx+:Region.Base], ecx
    mov [edx+:Region.Size], eax
    mov dword ptr [edx+:Region.Protect], 1
    mov eax, 1
    pop edi
    pop esi
    ret

    InsertRegion.full:
        xor eax, eax
        pop edi
        pop esi
        ret


//------------------------------------------------------------------------------
RemoveRegion:                               // edx = region
    push esi
    push edi
    mov edi, edx
    lea esi, [edx+16]
    mov ecx, [:K.RegionsEnd]
    sub ecx, esi
    shr ecx, 2
    rep movsd
    sub dword ptr [:K.RegionsEnd], 16
    pop edi
    pop esi
    ret


//==============================================================================
// Allocating
//==============================================================================

NtAllocateVirtualMemory:                    // address of Base, ZeroBits, address of Size, Type, Protect
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 12                             // level, new bits, 1: this call reserved it
    call :KeRaiseIrqlToDpcLevel
    mov [ebp-16], eax
    mov dword ptr [ebp-24], 0
    mov ecx, [ebp+24]
    call :PteFromProtect
    mov [ebp-20], eax
    mov edi, $c0000045
    test eax, eax
    je :NtAllocateVirtualMemory.end

    mov edi, $c000000d
    test dword ptr [ebp+20], $00083000
    je :NtAllocateVirtualMemory.end

    mov eax, [ebp+8]
    mov ebx, [eax]
    mov eax, [ebp+16]
    mov esi, [eax]
    test esi, esi
    je :NtAllocateVirtualMemory.end
    cmp esi, $7fff0000
    jae :NtAllocateVirtualMemory.end
    cmp ebx, $7fff0000
    jae :NtAllocateVirtualMemory.end

    test ebx, ebx
    je :NtAllocateVirtualMemory.search

    add esi, ebx                            // from here on ebx to esi
    dec esi
    or esi, $0fff
    inc esi
    cmp esi, $7fff0000
    ja :NtAllocateVirtualMemory.end

    test dword ptr [ebp+20], $2000
    jne :NtAllocateVirtualMemory.fixed

    and ebx, $fffff000
    jmp :NtAllocateVirtualMemory.commit


    //--------------------------------------------------------------------------
    // Reserving
    //--------------------------------------------------------------------------
    NtAllocateVirtualMemory.fixed:
        and ebx, $ffff0000
        mov edi, $c0000018
        je :NtAllocateVirtualMemory.end

        mov ecx, ebx
        call :FindRegion
        test eax, eax
        jne :NtAllocateVirtualMemory.end
        cmp edx, [:K.RegionsEnd]
        je :NtAllocateVirtualMemory.insert
        cmp esi, [edx+:Region.Base]
        ja :NtAllocateVirtualMemory.end

        jmp :NtAllocateVirtualMemory.insert

    NtAllocateVirtualMemory.search:
        dec esi
        or esi, $0fff
        inc esi                  // size
        mov edi, $c0000017
        test dword ptr [ebp+20], $00100000
        jne :NtAllocateVirtualMemory.down

        mov ebx, $00010000
        mov edx, :Kernel.Regions

    NtAllocateVirtualMemory.up:
        mov ecx, $7fff0000
        cmp edx, [:K.RegionsEnd]
        je :NtAllocateVirtualMemory.last

        mov ecx, [edx+:Region.Base]

    NtAllocateVirtualMemory.last:
        mov eax, ebx
        add eax, esi
        cmp eax, ecx
        jbe :NtAllocateVirtualMemory.fits
        cmp edx, [:K.RegionsEnd]
        je :NtAllocateVirtualMemory.end

        mov ebx, ecx
        add ebx, [edx+:Region.Size]
        dec ebx
        or ebx, $ffff
        inc ebx
        add edx, 16
        jmp :NtAllocateVirtualMemory.up

    NtAllocateVirtualMemory.down:
        mov ecx, $7fff0000                  // end of the free range in front of edx
        mov edx, [:K.RegionsEnd]

    NtAllocateVirtualMemory.before:
        mov eax, $00010000                  // its start
        cmp edx, :Kernel.Regions
        je :NtAllocateVirtualMemory.first

        mov eax, [edx-16+:Region.Base]
        add eax, [edx-16+:Region.Size]

    NtAllocateVirtualMemory.first:
        mov ebx, ecx
        sub ebx, esi
        jb :NtAllocateVirtualMemory.lower

        and ebx, $ffff0000
        cmp ebx, eax
        jae :NtAllocateVirtualMemory.fits

    NtAllocateVirtualMemory.lower:
        cmp edx, :Kernel.Regions
        je :NtAllocateVirtualMemory.end

        sub edx, 16
        mov ecx, [edx+:Region.Base]
        jmp :NtAllocateVirtualMemory.before

    NtAllocateVirtualMemory.fits:
        add esi, ebx

    NtAllocateVirtualMemory.insert:
        push edx
        mov ecx, ebx
        mov eax, esi
        sub eax, ebx
        call :InsertRegion
        pop edx
        mov edi, $c0000017
        test eax, eax
        je :NtAllocateVirtualMemory.end

        mov eax, [ebp+24]
        mov [edx+:Region.Protect], eax
        mov eax, [edx+:Region.Size]
        add [:K.Reserved], eax
        mov dword ptr [ebp-24], 1


    //--------------------------------------------------------------------------
    // Committing
    //--------------------------------------------------------------------------
    NtAllocateVirtualMemory.commit:
        test dword ptr [ebp+20], $1000
        je :NtAllocateVirtualMemory.done

        mov edi, $c0000018
        mov ecx, ebx
        call :FindRegion
        test eax, eax
        je :NtAllocateVirtualMemory.end

        mov ecx, [eax+:Region.Base]
        add ecx, [eax+:Region.Size]
        cmp esi, ecx
        ja :NtAllocateVirtualMemory.end

        mov eax, esi                        // is there enough? With the page tables
        sub eax, ebx
        shr eax, 22
        lea edi, [eax+2]
        push ebx

    NtAllocateVirtualMemory.count:
        mov ecx, ebx
        call :ReadPte
        cmp eax, 1
        adc edi, 0
        add ebx, $1000
        cmp ebx, esi
        jne :NtAllocateVirtualMemory.count

        pop ebx
        mov eax, edi
        mov edi, $c0000017
        cmp eax, [:K.FreePages]
        ja :NtAllocateVirtualMemory.undo

        push ebx

    NtAllocateVirtualMemory.page:
        mov ecx, ebx
        call :GetPte
        mov edi, eax
        mov eax, [edi]
        test eax, eax
        jne :NtAllocateVirtualMemory.old

        mov dl, :Page.Virtual
        call :AllocatePage
        add dword ptr [:K.Committed], $1000
        test dword ptr [ebp+20], $00800000  // no need to clear it
        jne :NtAllocateVirtualMemory.old

        call :ClearPage

    NtAllocateVirtualMemory.old:
        and eax, $fffff000
        or eax, [ebp-20]
        mov [edi], eax
        invlpg [ebx]
        add ebx, $1000
        cmp ebx, esi
        jne :NtAllocateVirtualMemory.page

        pop ebx

    NtAllocateVirtualMemory.done:
        mov eax, [ebp+8]
        mov [eax], ebx
        sub esi, ebx
        mov eax, [ebp+16]
        mov [eax], esi
        xor edi, edi
        jmp :NtAllocateVirtualMemory.end

    NtAllocateVirtualMemory.undo:
        cmp dword ptr [ebp-24], 0
        je :NtAllocateVirtualMemory.end

        mov ecx, ebx
        call :FindRegion
        mov eax, [edx+:Region.Size]
        sub [:K.Reserved], eax
        call :RemoveRegion

    NtAllocateVirtualMemory.end:
        mov ecx, [ebp-16]
        call :KfLowerIrql
        mov eax, edi
        add esp, 12
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 20


//==============================================================================
// Freeing
//==============================================================================

NtFreeVirtualMemory:                        // address of Base, address of Size, Type: $4000 decommit, $8000 release
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 8                              // level, region
    call :KeRaiseIrqlToDpcLevel
    mov [ebp-16], eax
    mov edi, $c000000d
    mov eax, [ebp+16]
    cmp eax, $4000
    je :NtFreeVirtualMemory.find
    cmp eax, $8000
    jne :NtFreeVirtualMemory.end

    NtFreeVirtualMemory.find:
        mov eax, [ebp+8]
        mov ebx, [eax]
        mov ecx, ebx
        call :FindRegion
        mov edi, $c00000a0
        test eax, eax
        je :NtFreeVirtualMemory.end

        mov [ebp-20], edx
        mov ecx, [edx+:Region.Base]
        add ecx, [edx+:Region.Size]
        mov eax, [ebp+12]
        mov esi, [eax]
        test esi, esi
        jne :NtFreeVirtualMemory.part

        mov esi, ecx                        // no size: all of it
        mov edi, $c000009f
        and ebx, $fffff000
        cmp ebx, [edx+:Region.Base]
        jne :NtFreeVirtualMemory.end

        jmp :NtFreeVirtualMemory.pages

    NtFreeVirtualMemory.part:
        mov edi, $c000001a
        cmp esi, ecx
        ja :NtFreeVirtualMemory.end

        add esi, ebx
        dec esi
        or esi, $0fff
        inc esi
        and ebx, $fffff000
        cmp esi, ecx
        ja :NtFreeVirtualMemory.end

    NtFreeVirtualMemory.pages:
        mov eax, [ebp+8]
        mov [eax], ebx
        mov ecx, esi
        sub ecx, ebx
        mov eax, [ebp+12]
        mov [eax], ecx
        push ebx

    NtFreeVirtualMemory.next:
        mov ecx, ebx
        call :ReadPte
        test eax, eax
        je :NtFreeVirtualMemory.skip

        and eax, $fffff000
        call :FreePage
        mov eax, ebx
        shr eax, 12
        mov dword ptr [eax*4+$c0000000], 0
        invlpg [ebx]
        sub dword ptr [:K.Committed], $1000

    NtFreeVirtualMemory.skip:
        add ebx, $1000
        cmp ebx, esi
        jne :NtFreeVirtualMemory.next

        pop ebx
        xor edi, edi
        cmp dword ptr [ebp+16], $4000
        je :NtFreeVirtualMemory.end


    //--------------------------------------------------------------------------
    // Out of the region: all, its start, its end or a part between
    //--------------------------------------------------------------------------
    mov eax, esi
    sub eax, ebx
    sub [:K.Reserved], eax
    mov edx, [ebp-20]
    mov ecx, [edx+:Region.Base]
    add ecx, [edx+:Region.Size]             // its end
    cmp ebx, [edx+:Region.Base]
    jne :NtFreeVirtualMemory.behind
    cmp esi, ecx
    jne :NtFreeVirtualMemory.start

    call :RemoveRegion
    jmp :NtFreeVirtualMemory.tables

    NtFreeVirtualMemory.start:
        mov [edx+:Region.Base], esi
        sub ecx, esi
        mov [edx+:Region.Size], ecx
        jmp :NtFreeVirtualMemory.tables

    NtFreeVirtualMemory.behind:
        mov eax, ebx
        sub eax, [edx+:Region.Base]
        mov [edx+:Region.Size], eax
        sub ecx, esi
        je :NtFreeVirtualMemory.tables

        mov eax, ecx
        mov ecx, esi
        push dword ptr [edx+:Region.Protect]
        add edx, 16
        call :InsertRegion
        pop ecx
        test eax, eax
        je :NtFreeVirtualMemory.tables      // the table is full: the rest is lost until the console restarts

        mov [edx+:Region.Protect], ecx

    NtFreeVirtualMemory.tables:             // page tables that are empty now
        mov ecx, ebx
        shr ecx, 22
        dec esi
        shr esi, 22

    NtFreeVirtualMemory.table:
        mov eax, [ecx*4+$c0300000]
        test al, 1
        je :NtFreeVirtualMemory.kept

        push ecx
        push edi
        mov edi, ecx
        shl edi, 12
        add edi, $c0000000
        mov ecx, 1024
        xor eax, eax
        repe scasd
        pop edi
        pop ecx
        jne :NtFreeVirtualMemory.kept

        mov eax, [ecx*4+$c0300000]
        mov dword ptr [ecx*4+$c0300000], 0
        and eax, $fffff000
        call :FreePage

    NtFreeVirtualMemory.kept:
        inc ecx
        cmp ecx, esi
        jbe :NtFreeVirtualMemory.table

        mov eax, cr3
        mov cr3, eax

    NtFreeVirtualMemory.end:
        mov ecx, [ebp-16]
        call :KfLowerIrql
        mov eax, edi
        add esp, 8
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 12


//==============================================================================
// Protection and questions
//==============================================================================

NtProtectVirtualMemory:                     // address of Base, address of Size, Protect, address for the old one
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov ecx, [ebp+16]
    call :PteFromProtect
    push eax
    mov edi, $c0000045
    test eax, eax
    je :NtProtectVirtualMemory.end

    mov eax, [ebp+8]
    mov ebx, [eax]
    mov eax, [ebp+12]
    mov esi, [eax]
    mov edi, $c000000d
    test esi, esi
    je :NtProtectVirtualMemory.end

    add esi, ebx
    dec esi
    or esi, $0fff
    inc esi
    and ebx, $fffff000
    mov edi, $c0000018
    mov ecx, ebx
    call :FindRegion
    test eax, eax
    je :NtProtectVirtualMemory.end

    mov ecx, [eax+:Region.Base]
    add ecx, [eax+:Region.Size]
    cmp esi, ecx
    ja :NtProtectVirtualMemory.end

    mov edi, $c000002d
    mov ecx, ebx

    NtProtectVirtualMemory.check:
        call :ReadPte
        test eax, eax
        je :NtProtectVirtualMemory.end

        add ecx, $1000
        cmp ecx, esi
        jne :NtProtectVirtualMemory.check

    mov ecx, ebx
    call :ReadPte
    call :ProtectFromPte
    mov ecx, [ebp+20]
    mov [ecx], eax
    mov eax, [ebp+8]
    mov [eax], ebx
    mov edx, esi
    sub edx, ebx
    mov eax, [ebp+12]
    mov [eax], edx
    shr edx, 12
    mov ecx, ebx
    mov eax, [esp]
    call :ProtectPages
    xor edi, edi

    NtProtectVirtualMemory.end:
        pop eax
        pop ecx
        call :KfLowerIrql
        mov eax, edi
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 16


//------------------------------------------------------------------------------
// Base, Information: base, base of the region, its protection, size, state
// ($1000 committed, $2000 reserved, $10000 free), protection, type
//------------------------------------------------------------------------------
NtQueryVirtualMemory:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ebx, [ebp+8]
    mov esi, [ebp+12]
    mov eax, $c000000d
    cmp ebx, $7fff0000
    jae :NtQueryVirtualMemory.failed

    call :KeRaiseIrqlToDpcLevel
    push eax
    and ebx, $fffff000
    mov [esi], ebx
    mov ecx, ebx
    call :FindRegion
    test eax, eax
    jne :NtQueryVirtualMemory.region

    mov ecx, $7fff0000                      // free, up to the next region
    cmp edx, [:K.RegionsEnd]
    je :NtQueryVirtualMemory.free

    mov ecx, [edx+:Region.Base]

    NtQueryVirtualMemory.free:
        sub ecx, ebx
        mov [esi+12], ecx
        xor eax, eax
        mov [esi+4], eax
        mov [esi+8], eax
        mov dword ptr [esi+16], $00010000
        mov dword ptr [esi+20], 1
        mov [esi+24], eax
        jmp :NtQueryVirtualMemory.end

    NtQueryVirtualMemory.region:
        mov ecx, [eax+:Region.Base]
        mov [esi+4], ecx
        mov edx, [eax+:Region.Protect]
        mov [esi+8], edx
        add ecx, [eax+:Region.Size]
        mov edi, ecx
        mov dword ptr [esi+24], $00020000
        mov ecx, ebx
        call :ReadPte
        mov dword ptr [esi+16], $2000
        mov dword ptr [esi+20], 0
        test eax, eax
        je :NtQueryVirtualMemory.next

        call :ProtectFromPte
        mov [esi+20], eax
        mov dword ptr [esi+16], $1000

    NtQueryVirtualMemory.next:              // as far as the pages are the same
        add ebx, $1000
        cmp ebx, edi
        je :NtQueryVirtualMemory.size

        mov ecx, ebx
        call :ReadPte
        test eax, eax
        je :NtQueryVirtualMemory.compare

        call :ProtectFromPte

    NtQueryVirtualMemory.compare:
        cmp eax, [esi+20]
        je :NtQueryVirtualMemory.next

    NtQueryVirtualMemory.size:
        sub ebx, [esi]
        mov [esi+12], ebx

    NtQueryVirtualMemory.end:
        pop ecx
        call :KfLowerIrql
        xor eax, eax

    NtQueryVirtualMemory.failed:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 8
