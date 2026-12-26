/*******************************************************************************
 Kernel - PCI devices: where their registers are, and which interrupt they use
 ******************************************************************************/

processor x86


//==============================================================================
// Configuration space
//==============================================================================

fnc PciWrite(x86 eax, x86 ecx) \edx                     // address, value
{
    mov dx, :Port.PciAddress
    out dx, eax
    mov dx, :Port.PciData
    mov eax, ecx
    out dx, eax
}


//------------------------------------------------------------------------------
fnc PciRead(x86 eax) \edx                               // address
{
    mov dx, :Port.PciAddress
    out dx, eax
    mov dx, :Port.PciData
    in eax, dx
}


//==============================================================================
// Setup
//==============================================================================

fnc SetupPci(void) \esi,ecx
{
    mov esi, :PciTable

    SetupPci.next:
        mov eax, [esi]
        test eax, eax
        je :SetupPci.end

        mov ecx, [esi+4]
        call PciWrite(eax, ecx)
        add esi, 8
        jmp :SetupPci.next

    SetupPci.end:
}


//------------------------------------------------------------------------------
// Pairs of address and value, up to an address of 0. A device's command
// register comes last: 1 = ports, 2 = memory, 4 = may read and write memory itself.
//------------------------------------------------------------------------------
PciTable:
    .word $80000810, $00008001              // LPC bridge: power management ports, up to revision B2
    .word $80000884, $00008001              //   and from C3 on
    .word $80000804, $00000003

    .word $80000914, $0000c001              // SMBus
    .word $80000918, $0000c201
    .word $80000904, $00000001

    .word $80001010, $fed00000              // USB, ports 1 and 2
    .word $80001004, $00000006
    .word $80001810, $fed08000              // USB, ports 3 and 4
    .word $80001804, $00000006

    .word $80002010, $fef00000              // network
    .word $80002014, $0000e001
    .word $80002004, $00000007

    .word $80002810, $fe800000              // sound processor
    .word $80002804, $00000006

    .word $80003010, $0000d001              // sound output
    .word $80003014, $0000d201
    .word $80003018, $fec00000
    .word $80003004, $00000007

    .word $80004820, $0000ff61              // hard disk and DVD drive
    .word $80004804, $00000005

    .word $8000f018, $00010100              // AGP bridge: the GPU's bus is 1
    .word $8000f020, $fdf0fd00
    .word $8000f024, $f7f0f000
    .word $8000f004, $00000007

    .word $80010010, $fd000000              // GPU: registers, memory
    .word $80010014, $f0000008
    .word $80010004, $00000007
    .word 0, 0
