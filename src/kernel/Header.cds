/*******************************************************************************
 Kernel - image header: a PE file as it is in memory

 The loader finds the first code in it, programs find the exported functions. PX86 finds the
 thread of the start animation by the section INIT, and leaves it out for its fast boot. Its
 debugger knows this kernel by the mark in front of the PE header.
 ******************************************************************************/

processor x86

address $80010000


//==============================================================================
// Headers
//==============================================================================

ImageHeader:
    .half $5a4d                             // MZ
    padding $1e

ImageHeader.debugger:                       // how PX86's debugger knows this kernel
    .word $36385850                         // PX86
    .word :SwitchTo.back-$80010000          // where a thread goes on that is not running
    .half 12, 16                            // from its esp: ebp, address of the caller
    padding $10
    .word :ImageHeader.pe-$80010000

ImageHeader.pe:
    .word $00004550                         // PE
    .half $014c, 3                          // 80386, 3 sections
    .word 0, 0, 0
    .half $00e0, $010e

    .half $010b, 0                          // code, data, code of the start
    .word $00030000, $00018000, 0
    .word :Start-$80010000, $00001000, $00030000
    .word $80010000, $20, $20               // address, alignments
    .half 5, 0, 5, 0, 5, 0
    .word 0, $00048000, $00000400, 0        // size of all, of the headers
    .half 1, 0
    .word $00040000, $00001000, 0, 0, 0
    .word 16                                // tables: only the exports
    .word :Exports-$80010000, $620
    padding 120

    .byte $50, $58, $38, $36, $43, $4f, $44, $45 // PX86CODE
    .word :InitShow-$80010400, $00000400, :InitShow-$80010400, $00000400, 0, 0, 0
    .word $68000020

    .byte $50, $58, $38, $36, $44, $41, $54, $41 // PX86DATA: variables, tables and stacks
    .word $00018000, $00030000, 0, 0, 0, 0, 0
    .word $c8000080

    .byte $49, $4e, $49, $54, 0, 0, 0, 0    // INIT: only needed at the start
    .word $00000020, :InitShow-$80010000, $00000020, :InitShow-$80010000, 0, 0, 0
    .word $62000020


address $80010400
