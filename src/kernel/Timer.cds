/*******************************************************************************
 Kernel - time and timers
 ******************************************************************************/

processor x86


//==============================================================================
// The clock: an interrupt every millisecond
//==============================================================================

//------------------------------------------------------------------------------
// 64 bit times have their upper half twice, and it is written first and last:
// who reads them has a good value when both are the same.
//------------------------------------------------------------------------------
TimerTick:                                  // interrupt handler
    inc dword ptr [:K.Ticks]
    mov ecx, :K.InterruptTime
    call :TimerTick.add
    mov ecx, :K.SystemTime
    call :TimerTick.add

    mov ecx, [:K.TimerList]
    cmp ecx, :K.TimerList
    je :TimerTick.quantum

    mov eax, [:K.InterruptTime]
    mov edx, [:K.InterruptTime+4]
    sub eax, [ecx-:Timer.Entry+:Timer.Due]
    sbb edx, [ecx-:Timer.Entry+:Timer.Due+4]
    jl :TimerTick.quantum

    mov dword ptr [:K.TimerDue], 1
    bts dword ptr [:K.Pending], 2

    TimerTick.quantum:
        mov eax, [:Pcr.Thread]
        cmp eax, [:Pcr.Idle]
        je :TimerTick.end

        sub dword ptr [eax+:Th.Quantum], 3
        jg :TimerTick.end

        mov dword ptr [:K.QuantumEnd], 1
        bts dword ptr [:K.Pending], 2

    TimerTick.end:
        ret

    TimerTick.add:
        mov eax, [ecx]
        mov edx, [ecx+4]
        add eax, 10000
        adc edx, 0
        mov [ecx+8], edx
        mov [ecx], eax
        mov [ecx+4], edx
        ret


//==============================================================================
// Reading and setting it
//==============================================================================

KeQueryInterruptTime:                       // gives edx:eax
    mov edx, [:K.InterruptTime+4]
    mov eax, [:K.InterruptTime]
    cmp edx, [:K.InterruptTime+8]
    jne :KeQueryInterruptTime

    ret


//------------------------------------------------------------------------------
KeQuerySystemTime:                          // Time
    mov edx, [:K.SystemTime+4]
    mov eax, [:K.SystemTime]
    cmp edx, [:K.SystemTime+8]
    jne :KeQuerySystemTime

    mov ecx, [esp+4]
    mov [ecx], eax
    mov [ecx+4], edx
    ret 4


//------------------------------------------------------------------------------
NtSetSystemTime:                            // Time, old time or 0
    mov ecx, [esp+8]
    test ecx, ecx
    je :NtSetSystemTime.set

    push ecx
    call :KeQuerySystemTime

    NtSetSystemTime.set:
        mov ecx, [esp+4]
        mov eax, [ecx]
        mov edx, [ecx+4]
        call :SetSystemTime
        xor eax, eax
        ret 8


//------------------------------------------------------------------------------
SetSystemTime:                              // edx:eax
    pushfd
    cli
    mov [:K.SystemTime+8], edx
    mov [:K.SystemTime], eax
    mov [:K.SystemTime+4], edx
    popfd
    ret


//------------------------------------------------------------------------------
// 3.375 MHz, made from the processor's 733.33 MHz: cycles * 81 / 17600
//------------------------------------------------------------------------------
KeQueryPerformanceCounter:                  // gives edx:eax
    push ebx
    rdtsc
    mov ecx, edx
    mov edx, 81
    mul edx
    imul ecx, ecx, 81
    add ecx, edx
    mov ebx, 17600
    push eax
    mov eax, ecx
    xor edx, edx
    div ebx
    mov ecx, eax
    pop eax
    div ebx
    mov edx, ecx
    pop ebx
    ret


//------------------------------------------------------------------------------
KeQueryPerformanceFrequency:                // gives edx:eax
    mov eax, 3375000
    xor edx, edx
    ret


//------------------------------------------------------------------------------
KeStallExecutionProcessor:                  // microseconds
    push ebx
    push esi
    mov eax, 733
    mul dword ptr [esp+12]
    mov ebx, eax
    mov esi, edx
    rdtsc
    add ebx, eax
    adc esi, edx

    KeStallExecutionProcessor.wait:
        rdtsc
        sub eax, ebx
        sbb edx, esi
        jl :KeStallExecutionProcessor.wait

    pop esi
    pop ebx
    ret 4


//==============================================================================
// The list of timers. All of this happens at level 2.
//==============================================================================

//------------------------------------------------------------------------------
// Times of waits and timers: negative ones count from now, others are dates
//------------------------------------------------------------------------------
DueTime:                                    // ecx = address of the time. Gives edx:eax, on the clock of K.InterruptTime
    push ebx
    push esi
    mov ebx, [ecx]
    mov esi, [ecx+4]
    call :KeQueryInterruptTime
    test esi, esi
    jns :DueTime.date

    sub eax, ebx
    sbb edx, esi
    jmp :DueTime.end

    DueTime.date:
        sub esp, 8
        push eax
        push edx
        lea eax, [esp+8]
        push eax
        call :KeQuerySystemTime
        pop edx
        pop eax
        add eax, ebx
        adc edx, esi
        sub eax, [esp]
        sbb edx, [esp+4]
        add esp, 8

    DueTime.end:
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
InsertTimer:                                // ecx = timer, edx:eax = time it is due
    push ebx
    mov [ecx+:Timer.Due], eax
    mov [ecx+:Timer.Due+4], edx
    mov byte ptr [ecx+:Obj.Inserted], 1
    mov ebx, :K.TimerList

    InsertTimer.next:                       // from the end: most are due last
        mov ebx, [ebx+4]
        cmp ebx, :K.TimerList
        je :InsertTimer.found

        mov eax, [ecx+:Timer.Due]
        mov edx, [ecx+:Timer.Due+4]
        sub eax, [ebx-:Timer.Entry+:Timer.Due]
        sbb edx, [ebx-:Timer.Entry+:Timer.Due+4]
        jl :InsertTimer.next

    InsertTimer.found:
        lea edx, [ecx+:Timer.Entry]
        mov ecx, ebx
        pushfd
        cli                                 // the timer interrupt looks at the list
        call :InsertHead
        popfd
        pop ebx
        ret


//------------------------------------------------------------------------------
RemoveTimer:                                // ecx = timer that is in the list
    mov byte ptr [ecx+:Obj.Inserted], 0
    add ecx, :Timer.Entry
    pushfd
    cli
    call :Unlink
    popfd
    ret


//------------------------------------------------------------------------------
ExpireTimers:
    push ebx
    mov dword ptr [:K.TimerDue], 0

    ExpireTimers.next:
        mov ebx, [:K.TimerList]
        cmp ebx, :K.TimerList
        je :ExpireTimers.end

        sub ebx, :Timer.Entry
        call :KeQueryInterruptTime
        sub eax, [ebx+:Timer.Due]
        sbb edx, [ebx+:Timer.Due+4]
        jl :ExpireTimers.end

        mov ecx, ebx
        call :RemoveTimer
        mov dword ptr [ebx+:Obj.Signal], 1
        mov eax, [ebx+:Timer.Period]
        test eax, eax
        je :ExpireTimers.signal

        mov edx, 10000                      // again after that many milliseconds
        mul edx
        add eax, [ebx+:Timer.Due]
        adc edx, [ebx+:Timer.Due+4]
        mov ecx, ebx
        call :InsertTimer

    ExpireTimers.signal:
        push dword ptr [ebx+:Timer.Dpc]     // the wait may be over before this returns, and the timer gone
        mov ecx, ebx
        call :WaitTest
        pop ecx
        test ecx, ecx
        je :ExpireTimers.next

        push dword ptr [:K.SystemTime+4]
        push dword ptr [:K.SystemTime]
        push ecx
        call :KeInsertQueueDpc
        jmp :ExpireTimers.next

    ExpireTimers.end:
        pop ebx
        ret


//==============================================================================
// Timers of programs
//==============================================================================

KeInitializeTimerEx:                        // Timer, Type
    mov ecx, [esp+4]
    movzx eax, byte ptr [esp+8]
    add eax, $000a0008
    mov [ecx], eax
    xor eax, eax
    mov [ecx+:Obj.Signal], eax
    mov [ecx+:Timer.Due], eax
    mov [ecx+:Timer.Due+4], eax
    mov [ecx+:Timer.Dpc], eax
    mov [ecx+:Timer.Period], eax
    add ecx, :Obj.Waiting
    call :InitList
    ret 8


//------------------------------------------------------------------------------
KeSetTimer:                                 // Timer, Time (8), Dpc
    lea ecx, [esp+4]
    push dword ptr [ecx+12]
    push 0
    push dword ptr [ecx+8]
    push dword ptr [ecx+4]
    push dword ptr [ecx]
    call :KeSetTimerEx
    ret 16


//------------------------------------------------------------------------------
KeSetTimerEx:                               // Timer, Time (8), Period, Dpc. Gives 1 if it was running
    push ebx
    push esi
    push edi
    mov ebx, [esp+16]
    call :KeRaiseIrqlToDpcLevel
    mov esi, eax
    movzx edi, byte ptr [ebx+:Obj.Inserted]
    test edi, edi
    je :KeSetTimerEx.set

    mov ecx, ebx
    call :RemoveTimer

    KeSetTimerEx.set:
        mov dword ptr [ebx+:Obj.Signal], 0
        mov eax, [esp+28]
        mov [ebx+:Timer.Period], eax
        mov eax, [esp+32]
        mov [ebx+:Timer.Dpc], eax
        lea ecx, [esp+20]
        call :DueTime
        mov ecx, ebx
        call :InsertTimer
        call :KeQueryInterruptTime          // due already?
        sub eax, [ebx+:Timer.Due]
        sbb edx, [ebx+:Timer.Due+4]
        jl :KeSetTimerEx.end

        mov dword ptr [:K.TimerDue], 1
        bts dword ptr [:K.Pending], 2

    KeSetTimerEx.end:
        mov ecx, esi
        call :KfLowerIrql
        mov eax, edi
        pop edi
        pop esi
        pop ebx
        ret 20


//------------------------------------------------------------------------------
KeCancelTimer:                              // Timer. Gives 1 if it was running
    push ebx
    call :KeRaiseIrqlToDpcLevel
    mov ecx, [esp+8]
    movzx ebx, byte ptr [ecx+:Obj.Inserted]
    push eax
    test ebx, ebx
    je :KeCancelTimer.end

    call :RemoveTimer

    KeCancelTimer.end:
        pop ecx
        call :KfLowerIrql
        mov eax, ebx
        pop ebx
        ret 4


//==============================================================================
// Dates. Fields are 8 halfwords: year, month, day, hour, minute, second,
// millisecond, day of the week from Sunday on.
//==============================================================================

RtlTimeFieldsToTime:                        // Fields, Time. Gives 0 if there is no such date
    push ebx
    push esi
    push edi
    mov esi, [esp+16]
    movzx eax, word ptr [esi]
    cmp eax, 1601
    jb :RtlTimeFieldsToTime.failed

    movzx ecx, word ptr [esi+2]
    dec ecx
    cmp ecx, 11
    ja :RtlTimeFieldsToTime.failed

    call :MonthLength                       // of year eax, month ecx from 0 on
    movzx edi, word ptr [esi+4]
    dec edi
    cmp edi, edx
    jae :RtlTimeFieldsToTime.failed
    cmp word ptr [esi+6], 23
    ja :RtlTimeFieldsToTime.failed
    cmp word ptr [esi+8], 59
    ja :RtlTimeFieldsToTime.failed
    cmp word ptr [esi+10], 59
    ja :RtlTimeFieldsToTime.failed
    cmp word ptr [esi+12], 999
    ja :RtlTimeFieldsToTime.failed

    RtlTimeFieldsToTime.month:              // days of the months before
        dec ecx
        js :RtlTimeFieldsToTime.year

        call :MonthLength
        add edi, edx
        jmp :RtlTimeFieldsToTime.month

    RtlTimeFieldsToTime.year:
        dec eax
        call :DaysOfYears
        add edi, eax
        sub edi, 584388                     // up to 1601

    movzx eax, word ptr [esi+6]
    imul eax, eax, 60
    movzx ecx, word ptr [esi+8]
    add eax, ecx
    imul eax, eax, 60
    movzx ecx, word ptr [esi+10]
    add eax, ecx
    imul eax, eax, 1000
    movzx ecx, word ptr [esi+12]
    add ecx, eax                            // milliseconds of the day
    mov eax, 86400000
    mul edi
    add eax, ecx
    adc edx, 0
    imul ecx, edx, 10000
    mov edx, 10000
    mul edx
    add edx, ecx
    mov ecx, [esp+20]
    mov [ecx], eax
    mov [ecx+4], edx
    mov eax, 1
    jmp :RtlTimeFieldsToTime.end

    RtlTimeFieldsToTime.failed:
        xor eax, eax

    RtlTimeFieldsToTime.end:
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
RtlTimeToTimeFields:                        // Time, Fields
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [esp+20]
    mov esi, [esp+24]
    mov ebx, 10000                          // milliseconds
    mov eax, [ecx+4]
    xor edx, edx
    div ebx
    mov edi, eax
    mov eax, [ecx]
    div ebx
    mov ebx, 86400000
    mov edx, edi
    div ebx                                 // days, and the rest of the day
    mov edi, eax
    mov eax, edx
    xor edx, edx
    mov ebx, 1000
    div ebx
    mov [esi+12], dx
    xor edx, edx
    mov ebx, 60
    div ebx
    mov [esi+10], dx
    xor edx, edx
    div ebx
    mov [esi+8], dx
    mov [esi+6], ax

    lea eax, [edi+1]                        // 1601 began with a Monday
    xor edx, edx
    mov ebx, 7
    div ebx
    mov [esi+14], dx

    lea eax, [edi+584388]
    mov edi, eax
    mov ebx, 400
    mul ebx
    mov ebx, 146097
    div ebx                                 // about the number of whole years, never too small by more than 1
    inc eax
    mov ebp, eax

    RtlTimeToTimeFields.year:
        mov eax, ebp
        call :DaysOfYears
        cmp eax, edi
        jbe :RtlTimeToTimeFields.found

        dec ebp
        jmp :RtlTimeToTimeFields.year

    RtlTimeToTimeFields.found:
        sub edi, eax
        lea eax, [ebp+1]
        mov [esi], ax
        xor ecx, ecx

    RtlTimeToTimeFields.month:
        call :MonthLength
        cmp edi, edx
        jb :RtlTimeToTimeFields.end

        sub edi, edx
        inc ecx
        jmp :RtlTimeToTimeFields.month

    RtlTimeToTimeFields.end:
        inc ecx
        mov [esi+2], cx
        inc edi
        mov [esi+4], di
        pop ebp
        pop edi
        pop esi
        pop ebx
        ret 8


//------------------------------------------------------------------------------
DaysOfYears:                                // eax = years, counted from year 1. Changes ebx, edx
    push ecx
    mov ecx, eax
    imul ecx, ecx, 365
    xor edx, edx
    mov ebx, 4
    div ebx
    add ecx, eax
    xor edx, edx
    mov ebx, 25
    div ebx
    sub ecx, eax
    xor edx, edx
    mov ebx, 4
    div ebx
    add eax, ecx
    pop ecx
    ret


//------------------------------------------------------------------------------
MonthLength:                                // eax = year, ecx = month from 0 on. Gives edx, changes ebx
    movzx edx, byte ptr [ecx+:MonthLengths]
    cmp ecx, 1
    jne :MonthLength.end
    test al, 3
    jne :MonthLength.end

    push eax
    xor edx, edx
    mov ebx, 100
    div ebx
    mov ebx, edx
    mov edx, 29
    test ebx, ebx
    jne :MonthLength.leap
    test al, 3
    je :MonthLength.leap

    dec edx

    MonthLength.leap:
        pop eax

    MonthLength.end:
        ret


MonthLengths:
    .byte 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31

memalign quad


//==============================================================================
// The date that the battery keeps
//==============================================================================

SetupClock:
    push ebx
    push esi
    sub esp, 24                             // fields (16), time (8)
    mov ecx, $0b
    call :ClockRead
    mov bl, al                              // bit 2: binary numbers, bit 1: 24 hours

    SetupClock.busy:                        // not while it changes
        mov ecx, $0a
        call :ClockRead
        test al, $80
        jne :SetupClock.busy

    mov ecx, $00
    call :ClockNumber
    mov [esp+10], ax
    mov esi, eax
    mov ecx, $02
    call :ClockNumber
    mov [esp+8], ax
    mov ecx, $04
    call :ClockRead
    mov bh, al
    and al, $7f
    call :ClockDecode
    test bl, 2
    jne :SetupClock.hour

    cmp eax, 12                             // 12 AM is 0, 12 PM is 12
    jne :SetupClock.half

    xor eax, eax

    SetupClock.half:
        test bh, $80
        je :SetupClock.hour

        add eax, 12

    SetupClock.hour:
        mov [esp+6], ax

    mov ecx, $07
    call :ClockNumber
    mov [esp+4], ax
    mov ecx, $08
    call :ClockNumber
    mov [esp+2], ax
    mov ecx, $7f                            // century
    call :ClockNumber
    imul eax, eax, 100
    mov [esp], ax
    mov ecx, $09
    call :ClockNumber
    add [esp], ax
    mov word ptr [esp+12], 0
    mov ecx, $00
    call :ClockNumber
    cmp eax, esi                            // the second went on in between: again
    jne :SetupClock.busy

    mov eax, esp
    lea ecx, [esp+16]
    push ecx
    push eax
    call :RtlTimeFieldsToTime
    test eax, eax
    jne :SetupClock.set

    mov dword ptr [esp+16], $77fa4000       // no good date: 2001-11-15
    mov dword ptr [esp+20], $01c16d68

    SetupClock.set:
        mov eax, [esp+16]
        mov edx, [esp+20]
        call :SetSystemTime
        add esp, 24
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
ClockRead:                                  // ecx = register. Gives eax
    mov al, cl
    out $70, al
    xor eax, eax
    in al, $71
    ret


//------------------------------------------------------------------------------
ClockNumber:                                // ecx = register
    call :ClockRead


//------------------------------------------------------------------------------
ClockDecode:                                // eax = number as the clock has it. Changes edx
    test bl, 4
    jne :ClockDecode.end

    mov edx, eax
    shr edx, 4
    and eax, $0f
    lea edx, [edx+edx*4]
    lea eax, [eax+edx*2]

    ClockDecode.end:
        ret
