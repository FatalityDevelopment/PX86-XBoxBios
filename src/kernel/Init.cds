/*******************************************************************************
 Kernel - section INIT, the last one of the image

 Programs let the code segment end with the page where it starts, so no code may be behind it.
 ******************************************************************************/

processor x86

memalign quad

InitShow:                                   // Routine, Context. The system routine of the start animation
    test byte ptr [:K.Scratch], 4           // a short start: no animation
    jne :RunShow.end
    jmp :RunShow
    padding 13
