/*******************************************************************************
 Kernel - the console, as programs ask for it: settings, system controller, screen
 ******************************************************************************/

processor x86

define Eeprom.Factory       $30             // sum of what follows up to $60
define Eeprom.User          $60             // sum of what follows up to $c0
define Eeprom.UserEnd       $c0
define Eeprom.Region        $58             // video standard

define Setting.Region       $0104           // of games: it is encrypted in the EEPROM


//==============================================================================
// Setup
//==============================================================================

//------------------------------------------------------------------------------
// Reads the EEPROM and what programs find without a call
//------------------------------------------------------------------------------
SetupConsole:
    call :ReadDiskKey
    mov al, [$fd000000]
    mov [:K.Hardware+4], al
    call PciRead($80000808)
    mov [:K.Hardware+5], al
    cmp al, $c0
    setb al                                 // 1: a hub inside the console has the controllers' ports
    movzx eax, al
    mov [:K.Hardware], eax
    call SmcRead(4)
    and eax, 7
    mov [:K.VideoCable], eax
    ret


//==============================================================================
// Settings
//==============================================================================

FindSetting:                                // eax = number. Gives eax = address or 0, ecx = size, edx = type. Changes them
    push esi
    mov esi, :SettingTable

    FindSetting.next:
        movzx ecx, word ptr [esi]
        cmp ecx, eax
        je :FindSetting.found

        add esi, 6
        cmp esi, :SettingTable.end
        jne :FindSetting.next

    xor eax, eax
    pop esi
    ret

    FindSetting.found:
        movzx edx, byte ptr [esi+2]
        movzx eax, word ptr [esi+4]
        movzx ecx, byte ptr [esi+3]
        test ecx, ecx
        jne :FindSetting.size

        mov ecx, 256

    FindSetting.size:
        add eax, :K.Eeprom
        cmp word ptr [esi], :Setting.Region
        jne :FindSetting.end

        mov eax, :K.DiskSecret+24

    FindSetting.end:
        pop esi
        ret


//------------------------------------------------------------------------------
ExQueryNonVolatileSetting:                  // Number, address for the type or 0, address, Size, address for the size or 0
    push esi
    push edi
    mov eax, [esp+12]
    call :FindSetting
    mov esi, eax
    mov eax, $c0000034
    test esi, esi
    je :ExQueryNonVolatileSetting.end

    mov eax, [esp+16]
    test eax, eax
    je :ExQueryNonVolatileSetting.size

    mov [eax], edx

    ExQueryNonVolatileSetting.size:
        mov eax, [esp+28]
        test eax, eax
        je :ExQueryNonVolatileSetting.room

        mov [eax], ecx

    ExQueryNonVolatileSetting.room:
        mov eax, $c0000023
        cmp [esp+24], ecx
        jb :ExQueryNonVolatileSetting.end

        mov edi, [esp+20]
        rep movsb
        xor eax, eax

    ExQueryNonVolatileSetting.end:
        pop edi
        pop esi
        ret 20


//------------------------------------------------------------------------------
ExSaveNonVolatileSetting:                   // Number, Type, address, Size: only those of the user
    push ebx
    push esi
    push edi
    mov eax, [esp+16]
    call :FindSetting
    mov edi, eax
    mov eax, $c0000034
    test edi, edi
    je :ExSaveNonVolatileSetting.end

    mov eax, $c0000022
    cmp edi, :K.EepromUser
    jb :ExSaveNonVolatileSetting.end

    mov eax, $c000000d
    cmp [esp+28], ecx
    ja :ExSaveNonVolatileSetting.end

    push ecx
    mov ecx, [esp+32]
    mov esi, [esp+28]
    rep movsb
    pop ecx

    xor eax, eax                            // sum: with the carry added again, all bits turned
    xor edx, edx
    mov ecx, :Eeprom.User+4

    ExSaveNonVolatileSetting.sum:
        add eax, [ecx+:K.Eeprom]
        adc edx, 0
        add ecx, 4
        cmp ecx, :Eeprom.UserEnd
        jne :ExSaveNonVolatileSetting.sum

    add eax, edx
    adc eax, 0
    not eax
    mov [:K.Eeprom+:Eeprom.User], eax

    call :KeRaiseIrqlToDpcLevel
    push eax
    xor edi, edi                            // edi = transfers that failed
    mov esi, :Eeprom.User

    ExSaveNonVolatileSetting.byte:
        call EepromRead(esi)
        movzx ebx, byte ptr [esi+:K.Eeprom]
        cmp eax, ebx
        je :ExSaveNonVolatileSetting.same

        call SmbTransfer($a8, esi, ebx)
        test eax, eax
        jns :ExSaveNonVolatileSetting.same

        inc edi

    ExSaveNonVolatileSetting.same:
        inc esi
        cmp esi, :Eeprom.UserEnd
        jne :ExSaveNonVolatileSetting.byte

    pop ecx
    call :KfLowerIrql
    xor eax, eax
    test edi, edi
    je :ExSaveNonVolatileSetting.end

    mov eax, $c0000185

    ExSaveNonVolatileSetting.end:
        pop edi
        pop esi
        pop ebx
        ret 16


//------------------------------------------------------------------------------
// Sector 3 of the hard disk: mark, how often it was turned on, time of the first use (8)
//------------------------------------------------------------------------------
ExReadWriteRefurbInfo:                      // address, Size: 16, 1: write. Gives the status
    push ebx
    push esi
    push edi
    mov ebx, $c000000d
    cmp dword ptr [esp+20], 16
    jne :ExReadWriteRefurbInfo.end

    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ebx, $c000000e
    cmp dword ptr [:K.DiskSectors], 0
    je :ExReadWriteRefurbInfo.leave

    mov ecx, 3
    call :GetBlock
    mov ebx, eax
    test ebx, ebx
    jne :ExReadWriteRefurbInfo.leave

    mov ecx, 4
    cmp byte ptr [esp+24], 0
    jne :ExReadWriteRefurbInfo.write

    mov edi, [esp+16]
    mov esi, edx
    cmp dword ptr [edx], $52465242
    je :ExReadWriteRefurbInfo.copy

    xor eax, eax
    rep stosd
    jmp :ExReadWriteRefurbInfo.leave

    ExReadWriteRefurbInfo.copy:
        rep movsd
        jmp :ExReadWriteRefurbInfo.leave

    ExReadWriteRefurbInfo.write:
        mov esi, [esp+16]
        mov edi, edx
        rep movsd
        mov dword ptr [edx], $52465242
        call :MarkBlock
        call :SaveBlocks
        mov ebx, eax

    ExReadWriteRefurbInfo.leave:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion

    ExReadWriteRefurbInfo.end:
        mov eax, ebx
        pop edi
        pop esi
        pop ebx
        ret 12


//==============================================================================
// Devices on the SMBus and PCI
//==============================================================================

HalReadSMBusValue:                          // Device, Register, 1: two bytes, address for the value. Gives the status
    push ebx
    push esi
    push edi
    movzx esi, byte ptr [esp+16]
    or esi, 1
    movzx edi, byte ptr [esp+20]
    call :KeRaiseIrqlToDpcLevel
    push eax
    call SmbTransfer(esi, edi, 0)
    test eax, eax
    js :HalReadSMBusValue.done
    cmp byte ptr [esp+28], 0
    je :HalReadSMBusValue.store

    push eax
    inc edi
    call SmbTransfer(esi, edi, 0)
    pop ecx
    test eax, eax
    js :HalReadSMBusValue.done

    shl eax, 8
    or eax, ecx

    HalReadSMBusValue.store:
        mov ecx, [esp+32]
        mov [ecx], eax
        xor eax, eax

    HalReadSMBusValue.done:
        mov ebx, eax

    //--------------------------------------
    SmbDone:                                // ebx = 0 or -1. The end of both functions
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        and eax, $c0000185
        pop edi
        pop esi
        pop ebx
        ret 16


//------------------------------------------------------------------------------
HalWriteSMBusValue:                         // Device, Register, 1: two bytes, Value. Gives the status
    push ebx
    push esi
    push edi
    call :KeRaiseIrqlToDpcLevel
    push eax
    movzx esi, byte ptr [esp+20]
    and esi, $fe
    movzx edi, byte ptr [esp+24]
    movzx ebx, byte ptr [esp+32]
    call SmbTransfer(esi, edi, ebx)
    test eax, eax
    js :HalWriteSMBusValue.done
    cmp byte ptr [esp+28], 0
    je :HalWriteSMBusValue.good

    inc edi
    movzx ebx, byte ptr [esp+33]
    call SmbTransfer(esi, edi, ebx)
    test eax, eax
    js :HalWriteSMBusValue.done

    HalWriteSMBusValue.good:
        xor eax, eax

    HalWriteSMBusValue.done:
        mov ebx, eax
        jmp :SmbDone


//------------------------------------------------------------------------------
HalReadSMCTrayState:                        // address for the state, address for the number of changes or 0. Gives the status
    push ebx
    call :KeRaiseIrqlToDpcLevel
    push eax
    call SmcRead(3)
    mov ebx, eax
    cmp ebx, [:K.TrayState]
    je :HalReadSMCTrayState.same

    mov [:K.TrayState], ebx
    inc dword ptr [:K.TrayChanges]

    HalReadSMCTrayState.same:
        pop ecx
        call :KfLowerIrql
        mov eax, $c0000185
        test ebx, ebx
        js :HalReadSMCTrayState.end

    and ebx, $70
    mov ecx, [esp+8]
    mov [ecx], ebx
    xor eax, eax
    mov ecx, [esp+12]
    test ecx, ecx
    je :HalReadSMCTrayState.end

    mov edx, [:K.TrayChanges]
    mov [ecx], edx

    HalReadSMCTrayState.end:
        pop ebx
        ret 8


//------------------------------------------------------------------------------
HalEnableSecureTrayEject:                   // The console does not start again when the tray opens
    push ebx
    call :KeRaiseIrqlToDpcLevel
    push eax
    call SmcWrite($19, 1)
    pop ecx
    call :KfLowerIrql
    pop ebx
    ret


//==============================================================================
// The end of a program
//==============================================================================

//------------------------------------------------------------------------------
// Registration: function, priority, room for a list entry. The highest priority comes first.
//------------------------------------------------------------------------------
HalRegisterShutdownNotification:            // Registration, 1: put it in, 0: take it out
    push esi
    call :KeRaiseIrqlToDpcLevel
    push eax
    mov esi, [esp+12]
    mov ecx, :K.Notify                      // entry in front of its place: next one
    cmp byte ptr [esp+16], 0
    je :HalRegisterShutdownNotification.look

    HalRegisterShutdownNotification.place:
        mov edx, [ecx]
        test edx, edx
        je :HalRegisterShutdownNotification.put

        mov eax, [edx-4]
        cmp eax, [esi+4]
        jl :HalRegisterShutdownNotification.put

        mov ecx, edx
        jmp :HalRegisterShutdownNotification.place

    HalRegisterShutdownNotification.put:
        mov [esi+8], edx
        lea eax, [esi+8]
        mov [ecx], eax
        jmp :HalRegisterShutdownNotification.end

    HalRegisterShutdownNotification.look:
        mov edx, [ecx]
        test edx, edx
        je :HalRegisterShutdownNotification.end

        lea eax, [esi+8]
        cmp eax, edx
        mov eax, ecx
        mov ecx, edx
        jne :HalRegisterShutdownNotification.look

        mov edx, [edx]
        mov [eax], edx

    HalRegisterShutdownNotification.end:
        pop ecx
        call :KfLowerIrql
        pop esi
        ret 8


//------------------------------------------------------------------------------
NotifyAll:                                  // Tells everybody that the console restarts or goes off
    push ebx
    push esi
    mov dword ptr [:K.GoingDown], 1

    NotifyAll.next:
        mov esi, [:K.Notify]
        test esi, esi
        je :NotifyAll.end

        mov eax, [esi]
        mov [:K.Notify], eax
        lea eax, [esi-8]
        push eax
        call dword ptr [esi-8]
        jmp :NotifyAll.next

    NotifyAll.end:
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
HalInitiateShutdown:                        // Turns the console off
    call :NotifyAll
    cli
    call SmcWrite(2, $80)
    jmp :Halt


//------------------------------------------------------------------------------
HalIsResetOrShutdownPending:
    mov eax, [:K.GoingDown]
    ret


//==============================================================================
// Screen
//==============================================================================

AvGetSavedDataAddress:                      // Picture that stays from the program before, or 0
    mov eax, [:K.SavedPicture]
    ret


//------------------------------------------------------------------------------
AvSetSavedDataAddress:                      // Address
    mov eax, [esp+4]
    mov [:K.SavedPicture], eax
    ret 4


//------------------------------------------------------------------------------
// 6: what can the television do? Cable, video standard and rates, the user's choice. The
// others have no effect on this encoder, and 0 is the answer to their questions.
//------------------------------------------------------------------------------
AvSendTVEncoderOption:                      // GPU, Option, Value, address for the answer or 0
    xor eax, eax
    cmp dword ptr [esp+8], 6
    jne :AvSendTVEncoderOption.answer

    mov eax, [:K.VideoCable]
    movzx eax, byte ptr [eax+:CableTypes]
    or eax, [:K.Eeprom+:Eeprom.Region]
    mov ecx, [:K.Eeprom+$94]
    and ecx, $005f0000
    or eax, ecx

    AvSendTVEncoderOption.answer:
        mov ecx, [esp+16]
        test ecx, ecx
        je :AvSendTVEncoderOption.end

        mov [ecx], eax

    AvSendTVEncoderOption.end:
        ret 16


//------------------------------------------------------------------------------
// Bits 8 to 15 of a mode say how large the picture is
//------------------------------------------------------------------------------
AvSetDisplayMode:                           // GPU, Step, Mode, Format, bytes of a line, Picture. Gives 0: it is done
    push ebx
    push esi
    push edi
    movzx eax, byte ptr [esp+25]
    cmp eax, $11
    jb :AvSetDisplayMode.known

    xor eax, eax

    AvSetDisplayMode.known:
        movzx eax, byte ptr [eax+:ModeSizes]
        lea esi, [eax+:SizeTable]

    call :KeRaiseIrqlToDpcLevel
    push eax
    movzx ebx, byte ptr [esi+8]             // clock
    call EncoderWrite($9c, ebx)
    movzx ebx, byte ptr [esi+9]
    call EncoderWrite($9e, ebx)
    movzx ebx, byte ptr [esi+10]
    call EncoderWrite($a0, ebx)
    pop ecx
    call :KfLowerIrql

    movzx eax, word ptr [esi+2]             // lines
    movzx ecx, word ptr [esi+6]
    mov edi, $fd680800
    mov edx, 10
    call :SetTiming
    movzx eax, word ptr [esi]               // pixels of a line
    movzx ecx, word ptr [esi+4]
    mov edi, $fd680820
    mov edx, 16
    call :SetTiming

    mov ebx, [esp+32]                       // bytes of a line / 8, in three registers
    shr ebx, 3
    mov ah, bl
    mov al, $13
    mov [$fd6013d4], ax
    mov ecx, ebx
    shr ecx, 3
    and ecx, $e0
    mov ah, cl
    mov al, $19
    mov [$fd6013d4], ax
    mov ecx, ebx
    shr ecx, 6
    and ecx, $20
    mov ah, cl
    mov al, $25
    mov [$fd6013d4], ax

    mov eax, [esp+28]                       // 2: pixels of 16 bits, 3: 32 bits
    mov ecx, 2
    cmp eax, $10
    je :AvSetDisplayMode.depth
    cmp eax, $11
    je :AvSetDisplayMode.depth
    cmp eax, $1c
    je :AvSetDisplayMode.depth

    inc ecx

    AvSetDisplayMode.depth:
        mov ah, cl
        mov al, $28
        mov [$fd6013d4], ax
        mov eax, [esp+36]
        and eax, $03ffffff
        mov [$fd600800], eax
        xor eax, eax
        pop edi
        pop esi
        pop ebx
        ret 24


//------------------------------------------------------------------------------
SetTiming:                                  // edi = first register, eax = shown, ecx = all, edx = up to the sync. Changes eax, ecx
    dec eax
    dec ecx
    mov [edi], eax
    mov [edi+4], ecx
    mov [edi+8], eax
    mov dword ptr [edi+$14], 0
    mov [edi+$18], eax
    add eax, edx
    mov [edi+$0c], eax
    add eax, 2
    mov [edi+$10], eax
    ret


//==============================================================================
// Small ones
//==============================================================================

DbgPrint:                                   // Text and values: nobody is there to read them
    xor eax, eax
    ret


//------------------------------------------------------------------------------
FscSetCacheSize:                            // Pages. Files have a cache of their own size
    mov eax, [esp+4]
    mov [:K.CachePages], eax
    xor eax, eax
    ret 4


//------------------------------------------------------------------------------
FscGetCacheSize:
    mov eax, [:K.CachePages]
    ret


//------------------------------------------------------------------------------
XcVerifyPKCS1Signature:                     // Sum, Key, Signature. Gives 1: it is good
    mov eax, 1
    ret 12


//------------------------------------------------------------------------------
RtlUpcaseUnicodeChar:                       // Character
    movzx eax, word ptr [esp+4]
    cmp eax, $ff
    ja :RtlUpcaseUnicodeChar.end
    jne :RtlUpcaseUnicodeChar.accent

    mov eax, $0178
    jmp :RtlUpcaseUnicodeChar.end

    RtlUpcaseUnicodeChar.accent:
        cmp eax, $e0
        jb :RtlUpcaseUnicodeChar.letter
        cmp eax, $f7
        je :RtlUpcaseUnicodeChar.end

        sub eax, $20
        jmp :RtlUpcaseUnicodeChar.end

    RtlUpcaseUnicodeChar.letter:
        call :LargeLetter

    RtlUpcaseUnicodeChar.end:
        ret 4


//------------------------------------------------------------------------------
RtlUnicodeStringToAnsiString:               // String for it, Unicode string, 1: allocate room. Gives the status
    push ebx
    push esi
    push edi
    mov esi, [esp+20]
    mov edi, [esp+16]
    movzx ebx, word ptr [esi]
    shr ebx, 1                              // ebx = letters
    cmp byte ptr [esp+24], 0
    je :RtlUnicodeStringToAnsiString.room

    lea eax, [ebx+1]
    mov [edi+2], ax
    push eax
    call :ExAllocatePool
    mov [edi+4], eax
    test eax, eax
    mov eax, $c0000017
    je :RtlUnicodeStringToAnsiString.end

    RtlUnicodeStringToAnsiString.room:
        xor edx, edx                        // edx = status
        movzx eax, word ptr [edi+2]
        cmp ebx, eax
        jb :RtlUnicodeStringToAnsiString.copy

        mov edx, $80000005                  // as much as there is room for
        mov ebx, eax
        test ebx, ebx
        je :RtlUnicodeStringToAnsiString.status

        dec ebx

    RtlUnicodeStringToAnsiString.copy:
        mov [edi], bx
        mov esi, [esi+4]
        mov edi, [edi+4]
        mov ecx, ebx
        test ecx, ecx
        je :RtlUnicodeStringToAnsiString.last

    RtlUnicodeStringToAnsiString.letter:
        lodsw
        cmp ax, $ff
        jbe :RtlUnicodeStringToAnsiString.put

        mov al, $3f                         // ?

    RtlUnicodeStringToAnsiString.put:
        stosb
        dec ecx
        jne :RtlUnicodeStringToAnsiString.letter

    RtlUnicodeStringToAnsiString.last:
        mov byte ptr [edi], 0

    RtlUnicodeStringToAnsiString.status:
        mov eax, edx

    RtlUnicodeStringToAnsiString.end:
        pop edi
        pop esi
        pop ebx
        ret 12


//------------------------------------------------------------------------------
RtlFreeAnsiString:                          // String
    mov ecx, [esp+4]
    mov eax, [ecx+4]
    mov dword ptr [ecx], 0
    mov dword ptr [ecx+4], 0
    test eax, eax
    je :RtlFreeAnsiString.end

    push eax
    call :ExFreePool

    RtlFreeAnsiString.end:
        ret 4


memalign quad

XePublicKeyData:                            // no key: XcVerifyPKCS1Signature does not need one
    padding 284

SettingTable:                               // number; type: 4 a word, 3 bytes; size; place in the EEPROM
    .half $0000, $0404, $64                 // time zone: minutes
    .half $0001, $0403, $68                 //   name, begin and minutes of the normal time
    .half $0002, $0404, $78
    .half $0003, $0404, $88
    .half $0004, $0403, $6c                 //   and of the summer time
    .half $0005, $0404, $7c
    .half $0006, $0404, $8c
    .half $0007, $0404, $90                 // language
    .half $0008, $0404, $94                 // video, audio
    .half $0009, $0404, $98
    .half $000a, $0404, $9c                 // for parents: games, password, films
    .half $000b, $0404, $a0
    .half $000c, $0404, $a4
    .half $000d, $0404, $a8                 // network: address, names, gateway, mask
    .half $000e, $0404, $ac
    .half $000f, $0404, $b0
    .half $0010, $0404, $b4
    .half $0011, $0404, $b8                 // others
    .half $0012, $0404, $bc                 // region of DVD films
    .half $00ff, $6003, $60                 // all of the user
    .half $0100, $0c03, $34                 // serial number
    .half $0101, $0603, $40                 // network address of the hardware
    .half $0102, $1003, $48                 // key for online services
    .half $0103, $0404, $58                 // video standard
    .half :Setting.Region, $0404, 0
    .half $ffff, $0003, 0                   // all
SettingTable.end:

CableTypes:                                 // from what the system controller says
    .byte 3, 4, 5, 2, 6, 0, 1, 0

ModeSizes:                                  // for bits 8 to 15 of a mode: place in SizeTable
    .byte 0, 0, 12, 0, 12, 24, 36, 0, 12, 0, 48, 0, 60, 0, 0, 0, 24

memalign quad

SizeTable:                                  // width, height, with what is not shown; clock: 13.5 MHz * it / $60000
    .half 640, 480, 780, 525, $e8ba, $000a
    .half 720, 480, 858, 525, $0000, $000c
    .half 640, 576, 780, 625, $d555, $000a
    .half 720, 576, 864, 625, $0000, $000c
    .half 1280, 720, 1650, 750, $0000, $0021
    .half 1920, 1080, 2200, 1125, $0000, $0021
