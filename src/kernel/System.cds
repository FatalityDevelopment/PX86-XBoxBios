/*******************************************************************************
 Kernel - what was found in the console, for the screen that shows an error
 ******************************************************************************/

processor x86


//==============================================================================
// Screen
//==============================================================================

fnc ShowSystem(void) \eax,ebx,ecx,edx,esi
{
    mov dword ptr [:K.Scale], 5
    mov dword ptr [:K.Color], :Color.Title
    call MoveTo(40, 40)
    call Print(:Text.Title)
    call FillRectangle(40, 92, 560, 2, :Color.Line)

    mov dword ptr [:K.Scale], 2
    call MoveTo(40, 120)

    call ShowName(:Text.Bridge)
    call PciRead($80000808)
    movzx eax, al
    call PrintNumber(eax, 16, 2)

    call ShowName(:Text.Gpu)
    mov eax, [$fd000000]
    call PrintNumber(eax, 16, 8)

    call ShowName(:Text.Smc)                // three letters, one at each read
    call SmcWrite(1, 0)
    mov ebx, 3

    ShowSystem.smc:
        call SmcRead(1)
        call PrintChar(eax)
        dec ebx
        jne :ShowSystem.smc

    call ShowName(:Text.Video)
    call EepromRead($59)                    // of the video standard at $58
    mov esi, :Text.VideoNone
    cmp eax, 4
    ja :ShowSystem.video

    mov esi, [eax*4+:VideoNames]

    ShowSystem.video:
        call Print(esi)

    call ShowName(:Text.Cable)
    call SmcRead(4)
    and eax, 7
    mov esi, [eax*4+:CableNames]
    call Print(esi)

    call ShowName(:Text.Tray)
    call SmcRead(3)
    mov esi, :Text.TrayDisc
    cmp eax, $60
    je :ShowSystem.tray

    mov esi, :Text.TrayEmpty
    cmp eax, $40
    je :ShowSystem.tray

    mov esi, :Text.TrayOpen

    ShowSystem.tray:
        call Print(esi)

    call ShowName(:Text.Uptime)
    call ShowUptime()
}


//------------------------------------------------------------------------------
// Starts a line with a name. What follows is printed behind it.
//------------------------------------------------------------------------------
fnc ShowName(x86 esi) \eax
{
    mov dword ptr [:K.Color], :Color.Name
    call PrintChar($0a)
    call Print(esi)
    mov dword ptr [:K.CursorX], 280
    mov dword ptr [:K.Color], :Color.Text
}


//------------------------------------------------------------------------------
// Hours, minutes and seconds since the start
//------------------------------------------------------------------------------
fnc ShowUptime(void) \eax,ebx,ecx,edx,esi
{
    mov eax, [:K.Ticks]
    xor edx, edx
    mov ecx, 1000
    div ecx
    xor edx, edx
    mov ecx, 60
    div ecx
    push edx                                // seconds
    xor edx, edx
    div ecx
    push edx                                // minutes
    call PrintNumber(eax, 10, 2)
    call PrintChar($3a)
    pop eax
    call PrintNumber(eax, 10, 2)
    call PrintChar($3a)
    pop eax
    call PrintNumber(eax, 10, 2)
}


//==============================================================================
// Texts
//==============================================================================

memalign quad

VideoNames:
    .word :Text.VideoNone
    .word :Text.VideoNtscM
    .word :Text.VideoNtscJ
    .word :Text.VideoPalI
    .word :Text.VideoPalM

CableNames:
    .word :Text.CableScart
    .word :Text.CableHdtv
    .word :Text.CableVga
    .word :Text.CableRfu
    .word :Text.CableSVideo
    .word :Text.CableUnknown
    .word :Text.CableStandard
    .word :Text.CableNone

string Text.Title "PX86 Xbox BIOS"
string Text.Bridge "MCPX revision"
string Text.Gpu "GPU"
string Text.Smc "SMC version"
string Text.Video "Video standard"
string Text.Cable "Video cable"
string Text.Tray "DVD drive"
string Text.Uptime "Uptime"
string Text.VideoNone "Not set"
string Text.VideoNtscM "NTSC-M"
string Text.VideoNtscJ "NTSC-J"
string Text.VideoPalI "PAL-I"
string Text.VideoPalM "PAL-M"
string Text.CableScart "SCART"
string Text.CableHdtv "HDTV"
string Text.CableVga "VGA"
string Text.CableRfu "RFU"
string Text.CableSVideo "S-Video"
string Text.CableUnknown "Unknown"
string Text.CableStandard "Standard"
string Text.CableNone "None"
string Text.TrayDisc "Disc"
string Text.TrayEmpty "No disc"
string Text.TrayOpen "Open"
