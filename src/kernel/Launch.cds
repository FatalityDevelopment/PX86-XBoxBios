/*******************************************************************************
 Kernel - starting a program

 A thread loads default.xbe from the disc while the start animation runs, or the dashboard,
 xboxdash.xbe, from the hard disk. Without both the screen says so, and it waits for a disc.
 The program starts when the animation has ended.
 ******************************************************************************/

processor x86

define Program.Base         $00010000
define Program.HeaderPart   $1000           // that is read first

define Program.Headers      $0108           // header: size of all headers
define Program.Size         $010c           // size of the program in memory
define Program.Certificate  $0118           // its address
define Program.Sections     $011c           // their number, address of their headers
define Program.Entry        $0128
define Program.Stack        $0130
define Program.Imports      $0158

define Section.Flags        $00             // header of a section. 2: is loaded at the start
define Section.Address      $04
define Section.Size         $08
define Section.File         $0c             // place and size in the file
define Section.FileSize     $10
define Section.Users        $18
define Section.FirstPage    $1c             // addresses of the numbers of users of its first
define Section.LastPage     $20             // and last page, which others can share
define Section.HeaderSize   $38

define SystemLength         28              // of the name of the volume
define DeviceTextSizes      $001b001a       // of the whole path: length, and with the 0 behind it
define SystemTextSizes      $002a0029

define Launch.None          0               // K.Launch
define Launch.Loaded        1               // a program waits for the end of the animation
define Launch.Missing       2               // neither a disc nor a dashboard, until now
define Missing.Place        $83f40280       // Kernel.Screen: of the message, 160 to the right, 224 down


//==============================================================================
// Thread
//==============================================================================

RunLauncher:                                // Context
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    call :SetupConsole
    call :SetupDisk
    call :SetupDevices
    push :K.DriveLock
    call :RtlLeaveCriticalSectionAndRegion
    push :Name.Device
    push :Name.CdRom
    call :IoCreateSymbolicLink

    RunLauncher.look:
        mov ebx, :Name.Device
        mov dword ptr [:XeImageFileName], :DeviceTextSizes
        mov dword ptr [:XeImageFileName+4], :DeviceText
        call :LoadProgram
        test eax, eax
        je :RunLauncher.loaded

        mov ebx, :Name.System
        mov dword ptr [:XeImageFileName], :SystemTextSizes
        mov dword ptr [:XeImageFileName+4], :SystemText
        call :LoadProgram
        test eax, eax
        je :RunLauncher.loaded

        cmp dword ptr [:K.Launch], :Launch.None
        jne :RunLauncher.wait

        mov dword ptr [:K.Launch], :Launch.Missing
        cmp dword ptr [:K.ShowEnd+4], 0     // the animation shows it, if there is one
        je :RunLauncher.wait

        call ShowMissing()

    RunLauncher.wait:
        push :Time.Look
        push 0
        push 0
        call :KeDelayExecutionThread
        jmp :RunLauncher.look

    RunLauncher.loaded:
        push ebx                            // D: is where the program is
        push :Name.D
        call :IoCreateSymbolicLink
        cmp dword ptr [:K.Launch], :Launch.Missing
        jne :RunLauncher.start

        call FillRectangle(0, 0, 640, 480, 0)   // the message goes

    RunLauncher.start:
        mov dword ptr [:K.Launch], :Launch.Loaded
        push 0
        push 0
        push 0
        push 0
        push :K.ShowEnd
        call :KeWaitForSingleObject
        call ReleaseVideo()

    mov edi, :Kernel.PageUse+$3eb4          // Kernel.Screen: the program frees the picture when it has its own
    mov al, :Page.Contiguous
    mov ecx, :Kernel.ScreenPages
    rep stosb
    mov word ptr [:Kernel.PageCount+$7d68], :Kernel.ScreenPages
    mov dword ptr [:K.SavedPicture], :Kernel.Screen

    mov ecx, [:Pcr.Thread]                  // the new thread belongs to the program
    mov dword ptr [ecx+:Th.Process], :K.TitleProcess
    push 0
    push 0
    push 0
    push 0
    push dword ptr [:K.Entry]
    push 0
    push 0
    push dword ptr [:Program.Base+:Program.Stack]
    push 0
    push :K.LaunchThread
    call :PsCreateSystemThreadEx
    mov ecx, [:Pcr.Thread]
    mov dword ptr [ecx+:Th.Process], :K.SystemProcess
    push eax
    call :PsTerminateSystemThread


//------------------------------------------------------------------------------
// Says that there is nothing to start, when the start is short and has no animation
//------------------------------------------------------------------------------
fnc ShowMissing(void) \eax,ebx,ecx,edx,esi,edi
{
    push :Show.MessageSize
    call :ExAllocatePool
    test eax, eax
    je :ShowMissing.end

    mov ebx, eax
    call UnpackColors(:File.Message, ebx)
    mov esi, ebx
    mov edi, :Missing.Place
    mov edx, 32

    ShowMissing.line:
        mov ecx, 320
        rep movsd
        add edi, 1280
        dec edx
        jne :ShowMissing.line

    push ebx
    call :ExFreePool

    ShowMissing.end:
}


//==============================================================================
// Loading
//==============================================================================

LoadProgram:                                // Gives the status
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 8                              // address and size of memory
    push $40
    push 1
    push :K.LaunchStatus
    push :Attributes.Image
    push $80000000
    push :K.ImageFile
    call :NtOpenFile
    test eax, eax
    js :LoadProgram.end

    push :Program.HeaderPart
    call :ExAllocatePool
    mov ebx, eax
    mov esi, $c0000017
    test ebx, ebx
    je :LoadProgram.close

    push 0
    push :Program.HeaderPart
    push ebx
    call :RtlFillMemory
    push :Time.Zero
    push :Program.HeaderPart
    push ebx
    push :K.LaunchStatus
    push 0
    push 0
    push 0
    push dword ptr [:K.ImageFile]
    call :NtReadFile
    mov esi, eax
    test esi, esi
    js :LoadProgram.free

    mov esi, $c000007b                      // not a program
    cmp dword ptr [ebx], $48454258          // XBEH
    jne :LoadProgram.free
    cmp dword ptr [ebx+$104], :Program.Base
    jne :LoadProgram.free

    mov edi, [ebx+:Program.Headers]
    cmp edi, :Program.Imports+$20
    jb :LoadProgram.free

    mov eax, [ebx+:Program.Size]
    cmp eax, edi
    jb :LoadProgram.free

    mov dword ptr [ebp-20], :Program.Base   // room for all of it, and memory for the headers
    mov [ebp-16], eax
    push $40
    push $2000
    lea eax, [ebp-16]
    push eax
    push 0
    lea eax, [ebp-20]
    push eax
    call :NtAllocateVirtualMemory
    mov esi, eax
    test esi, esi
    js :LoadProgram.free

    mov [ebp-16], edi
    push $40
    push $1000
    lea eax, [ebp-16]
    push eax
    push 0
    lea eax, [ebp-20]
    push eax
    call :NtAllocateVirtualMemory
    mov esi, eax
    test esi, esi
    js :LoadProgram.release

    push :Time.Zero
    push edi
    push :Program.Base
    push :K.LaunchStatus
    push 0
    push 0
    push 0
    push dword ptr [:K.ImageFile]
    call :NtReadFile
    mov esi, eax
    test esi, esi
    js :LoadProgram.release

    call :MakeTitleKeys
    call :LoadSections
    mov esi, eax
    test esi, esi
    js :LoadProgram.release

    call :LinkImports
    mov esi, eax
    test esi, esi
    jns :LoadProgram.free                   // the file stays open for the other sections

    LoadProgram.release:
        mov dword ptr [ebp-20], :Program.Base
        mov dword ptr [ebp-16], 0
        push $8000
        lea eax, [ebp-16]
        push eax
        lea eax, [ebp-20]
        push eax
        call :NtFreeVirtualMemory

    LoadProgram.free:
        push ebx
        call :ExFreePool
        test esi, esi
        jns :LoadProgram.done

    LoadProgram.close:
        push dword ptr [:K.ImageFile]
        call :NtClose

    LoadProgram.done:
        mov eax, esi

    LoadProgram.end:
        add esp, 8
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret


//------------------------------------------------------------------------------
// The keys that a program signs its files with, from those in its certificate. There is no
// secret one in between, so files of another console do not fit.
//------------------------------------------------------------------------------
MakeTitleKeys:                              // Changes eax, ecx, edx
    push ebx
    push esi
    push edi
    sub esp, 20
    mov ebx, [:Program.Base+:Program.Certificate]
    mov eax, [:Program.Base+:Program.Headers]
    sub eax, $01d0
    jb :MakeTitleKeys.end

    lea ecx, [ebx-:Program.Base]            // all of it in the headers?
    cmp ecx, eax
    ja :MakeTitleKeys.end

    add ebx, $b0                            // 18 keys: network, files, 16 others for files
    mov edi, :XboxLANKey
    mov esi, 18

    MakeTitleKeys.next:
        mov eax, esp
        push eax
        push 0
        push 0
        push 16
        push ebx
        push 16
        push :XboxEEPROMKey
        call :XcHMAC
        push esi
        lea esi, [esp+4]
        mov ecx, 4
        rep movsd
        pop esi
        add ebx, 16
        dec esi
        jne :MakeTitleKeys.next

    MakeTitleKeys.end:
        add esp, 20
        pop edi
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
LoadSections:                               // those that the program wants at its start. Gives the status
    push ebx
    push esi
    mov ebx, [:Program.Base+:Program.Sections]
    mov esi, [:Program.Base+:Program.Sections+4]
    xor eax, eax

    LoadSections.next:
        test ebx, ebx
        je :LoadSections.end
        test dword ptr [esi+:Section.Flags], 2
        je :LoadSections.skip

        push esi
        call :XeLoadSection
        test eax, eax
        js :LoadSections.end

    LoadSections.skip:
        add esi, :Section.HeaderSize
        dec ebx
        jmp :LoadSections.next

    LoadSections.end:
        pop esi
        pop ebx
        ret


//------------------------------------------------------------------------------
// The addresses of the entry and of the list of imports are mixed with numbers, others for
// programs of developers. An import is the number of a kernel function + $80000000.
//------------------------------------------------------------------------------
LinkImports:                                // Gives the status
    mov eax, [:Program.Base+:Program.Entry]
    mov edx, eax
    xor eax, $a8fc57ab
    call :InProgram
    jb :LinkImports.entry

    mov eax, edx
    xor eax, $94859d4b
    call :InProgram
    jae :LinkImports.wrong

    LinkImports.entry:
        mov [:K.Entry], eax
        mov eax, [:Program.Base+:Program.Imports]
        mov edx, eax
        xor eax, $5b6d40b6
        call :InProgram
        jb :LinkImports.list

    mov eax, edx
    xor eax, $efb1f152
    call :InProgram
    jae :LinkImports.wrong

    LinkImports.list:
        mov ecx, [eax]
        test ecx, ecx
        je :LinkImports.end

        and ecx, $7fffffff
        dec ecx
        cmp ecx, 378
        jae :LinkImports.wrong

        mov edx, [ecx*4+:Exports.table]
        add edx, $80010000
        mov [eax], edx
        add eax, 4
        jmp :LinkImports.list

    LinkImports.end:
        xor eax, eax
        ret

    LinkImports.wrong:
        mov eax, $c000007b
        ret


//------------------------------------------------------------------------------
InProgram:                                  // eax = address. The carry flag is set if there is something. Changes ecx
    push eax
    mov ecx, eax
    push edx
    call :ReadPte
    pop edx
    mov ecx, eax
    pop eax
    cmp eax, $00010158                      // behind the header
    jb :InProgram.no
    cmp eax, $7fff0000
    jae :InProgram.no

    neg ecx                                 // carry unless it was 0
    ret

    InProgram.no:
        clc
        ret


//==============================================================================
// Sections
//==============================================================================

XeLoadSection:                              // Section. Gives the status
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 8                              // address and size of memory
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    xor esi, esi
    mov ebx, [ebp+8]
    inc dword ptr [ebx+:Section.Users]
    cmp dword ptr [ebx+:Section.Users], 1
    jne :XeLoadSection.end

    mov eax, [ebx+:Section.Address]
    mov [ebp-20], eax
    mov eax, [ebx+:Section.Size]
    mov [ebp-16], eax
    test eax, eax
    je :XeLoadSection.share

    push $40
    push $1000
    lea eax, [ebp-16]
    push eax
    push 0
    lea eax, [ebp-20]
    push eax
    call :NtAllocateVirtualMemory
    mov esi, eax
    test esi, esi
    js :XeLoadSection.failed

    mov edi, [ebx+:Section.FileSize]        // edi = bytes from the file, the rest is 0
    cmp edi, [ebx+:Section.Size]
    jbe :XeLoadSection.read

    mov edi, [ebx+:Section.Size]

    XeLoadSection.read:
        mov eax, [ebx+:Section.File]
        mov [ebp-20], eax
        mov dword ptr [ebp-16], 0
        lea eax, [ebp-20]
        push eax
        push edi
        push dword ptr [ebx+:Section.Address]
        push :K.LaunchStatus
        push 0
        push 0
        push 0
        push dword ptr [:K.ImageFile]
        call :NtReadFile
        mov esi, eax
        test esi, esi
        js :XeLoadSection.failed

    mov esi, $c000007b
    cmp edi, [:K.LaunchStatus+4]            // was all of it there?
    jne :XeLoadSection.failed

    xor esi, esi
    mov ecx, [ebx+:Section.Size]
    sub ecx, edi
    add edi, [ebx+:Section.Address]
    xor eax, eax
    rep stosb

    XeLoadSection.share:
        mov eax, [ebx+:Section.FirstPage]
        inc word ptr [eax]
        mov eax, [ebx+:Section.LastPage]
        inc word ptr [eax]
        jmp :XeLoadSection.end

    XeLoadSection.failed:
        dec dword ptr [ebx+:Section.Users]

    XeLoadSection.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov eax, esi
        add esp, 8
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 4


//------------------------------------------------------------------------------
XeUnloadSection:                            // Section. Gives the status
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 8                              // address and size of memory
    push :K.DriveLock
    call :RtlEnterCriticalSectionAndRegion
    mov ebx, [ebp+8]
    mov esi, $c000000d
    cmp dword ptr [ebx+:Section.Users], 0
    je :XeUnloadSection.end

    xor esi, esi
    dec dword ptr [ebx+:Section.Users]
    jne :XeUnloadSection.end

    mov ecx, [ebx+:Section.FirstPage]
    mov edx, [ebx+:Section.LastPage]
    dec word ptr [ecx]
    dec word ptr [edx]
    mov eax, [ebx+:Section.Address]         // eax to edi: pages that nobody else needs
    mov edi, eax
    add edi, [ebx+:Section.Size]
    dec edi
    or edi, $0fff
    inc edi
    and eax, $fffff000
    cmp word ptr [ecx], 0
    je :XeUnloadSection.last

    add eax, $1000

    XeUnloadSection.last:
        cmp word ptr [edx], 0
        je :XeUnloadSection.free

    sub edi, $1000

    XeUnloadSection.free:
        sub edi, eax
        jle :XeUnloadSection.end

    mov [ebp-20], eax
    mov [ebp-16], edi
    push $4000
    lea eax, [ebp-16]
    push eax
    lea eax, [ebp-20]
    push eax
    call :NtFreeVirtualMemory

    XeUnloadSection.end:
        push :K.DriveLock
        call :RtlLeaveCriticalSectionAndRegion
        mov eax, esi
        add esp, 8
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret 4


//==============================================================================
// The end of a program
//==============================================================================

HalReturnToFirmware:                        // Way. Restarts the console, whatever it is
    call :NotifyAll
    cli
    mov ecx, 2
    mov ebx, 1
    call :SmcWrite
    jmp :Halt


//==============================================================================
// Names
//==============================================================================

memalign quad

Time.Look:
    .word -5000000, -1                      // half a second

Time.Zero:
    .word 0, 0

Attributes.Image:
    .word 0, :XeImageFileName, $40

XeImageFileName:
    .half 26, 27
    .word :DeviceText

Name.Device:
    .half :DeviceLength, :DeviceLength
    .word :DeviceText

Name.System:
    .half :SystemLength, :SystemLength
    .word :SystemText

Name.D:
    .half 2, 2
    .word :Text.D

Name.CdRom:
    .half 7, 7
    .word :Text.CdRom

DeviceText:                                 // \Device\CdRom0\default.xbe
    .byte $5c, $44, $65, $76, $69, $63, $65, $5c, $43, $64, $52, $6f, $6d, $30
    .byte $5c, $64, $65, $66, $61, $75, $6c, $74, $2e, $78, $62, $65, 0

SystemText:                                 // \Device\Harddisk0\Partition2\xboxdash.xbe
    .byte $5c, $44, $65, $76, $69, $63, $65, $5c, $48, $61, $72, $64, $64, $69, $73, $6b, $30
    .byte $5c, $50, $61, $72, $74, $69, $74, $69, $6f, $6e, $32
    .byte $5c, $78, $62, $6f, $78, $64, $61, $73, $68, $2e, $78, $62, $65, 0

string Text.D "D:"
string Text.CdRom "CdRom0:"
