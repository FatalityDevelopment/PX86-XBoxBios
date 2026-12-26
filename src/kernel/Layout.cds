/*******************************************************************************
 Kernel - memory layout and structures

 $80010000  image header, code and constants (Kernel.bin, at most 192 KB)
 $80040000  variables (K.*) and the processor block (Pcr.*)
 $80041000  interrupt table, 256 of 8 bytes
 $80042000  regions of virtual memory, 256 of 16 bytes
 $80043000  handles, 1024 of 4 bytes
 $80044000  use of each page of memory, 16384 of 1 byte
 $80048000  pages of an allocation, at its first page, 16384 of 2 bytes
 $80050000  stack of the idle thread, 16 KB
 $80054000  stack for DPCs, 16 KB
 $80058000  end of the image
 $83000000  pictures and sound of the start animation, up to $8354e000
 $83eb4000  screen, 640 x 480 with 32 bit pixels
 $83fe0000  the GPU's own memory, to the end

 Functions here take their arguments in ecx, edx and eax, and keep ebx, esi, edi
 and ebp. Exported ones have the names and arguments that programs expect.
 ******************************************************************************/

processor x86

define Kernel.Variables     $80040000
define Kernel.Idt           $80041000
define Kernel.Regions       $80042000
define Kernel.RegionsEnd    $80043000
define Kernel.Handles       $80043000
define Kernel.PageUse       $80044000
define Kernel.PageCount     $80048000
define Kernel.IdleStack     $80050000
define Kernel.IdleStackEnd  $80054000
define Kernel.DpcStackEnd   $80058000
define Kernel.Screen        $83eb4000
define Kernel.ScreenPages   300
define Kernel.GpuMemory     $83fe0000


//------------------------------------------------------------------------------
// Variables
//------------------------------------------------------------------------------
define K.Ticks              $80040000       // KeTickCount: milliseconds since the timer started
define K.Frames             $80040004       // vertical blanks
define K.CursorX            $80040008
define K.CursorY            $8004000c
define K.Left               $80040010       // where a new line starts
define K.Color              $80040014
define K.Scale              $80040018       // size of a font pixel
define K.BusErrors          $8004001c       // SMBus transfers that failed
define K.TableLimit         $80040028       // for lidt and lgdt: limit and address
define K.TableBase          $8004002a
define K.Irq                $80040040       // the kernel's own handlers of the 16 interrupt lines
define K.Digits             $80040080       // room for a number as text
define K.Pending            $80040400       // interrupts that wait for a lower level: a bit for each level
define K.DpcList            $80040408
define K.DpcActive          $80040410
define K.QuantumEnd         $80040414
define K.TimerDue           $80040418
define K.ReadySummary       $8004041c       // a bit for each priority that has threads in K.Ready
define K.TimerList          $80040420       // by the time they are due
define K.InterruptTime      $80040430       // KeInterruptTime: low, high, high again. 100 ns since start
define K.SystemTime         $80040440       // KeSystemTime: 100 ns since 1601
define K.ReapList           $80040450       // threads that ended
define K.ReapDpc            $80040458
define K.ThreadId           $80040478
define K.FreePages          $8004047c
define K.PageHint           $80040480       // neither it nor a page above it is free
define K.Committed          $80040484       // bytes of virtual memory
define K.Reserved           $80040488
define K.PoolPages          $8004048c
define K.StackPages         $80040490
define K.Pool               $800404a0       // free blocks of 16, 32 ... 2048 bytes
define K.ThreadNotify       $800404c0       // up to 8 functions
define K.SystemProcess      $80040500
define K.TitleProcess       $80040520
define K.IdleProcess        $80040540
define K.IdleThread         $80040580
define K.Ready              $80040700       // 32 lists
define K.Interrupts         $80040800       // interrupt objects of the 16 lines
define K.BugCheck           $80040840       // KiBugCheckData: code and 4 values
define K.HandleHint         $80040854       // no handle below it is free
define K.RegionsEnd         $80040858       // end of the used part of Kernel.Regions
define K.SystemHint         $8004085c       // no system address below it is free
define K.FrameEvent         $80040860       // set after each vertical blank
define K.FrameDpc           $80040870       // sets it
define K.ShowThread         $8004088c       // handle of the start animation's thread
define K.Stopped            $80040890       // 1: the screen shows why the kernel stopped
define K.Launch             $80040894       // Launch.None, .Loaded or .Missing
define K.LaunchThread       $80040898       // handle of the launcher, then of the program's first thread
define K.Scratch            $8004089c       // of the SMC at the start. 4: a short start, without the animation
define K.ShowEnd            $800408a0       // event: the start animation has ended
define K.DriveEvent         $800408b0       // the drive has finished a command
define K.DriveDpc           $800408c0       // sets it
define K.DriveLock          $800408e0       // critical section
define K.DriveList          $80040900       // address and size of each page of a transfer
define K.DrivePacket        $80040990       // command for the drive
define K.DriveSense         $800409a0       // its answer
define K.SectorData         $800409c0       // address of the sector that was read last,
define K.SectorNumber       $800409c4       //   and its number or -1
define K.DiscSectors        $800409c8
define K.DiscRoot           $800409cc       // sector of the first folder, or 0
define K.DiscRootSize       $800409d0
define K.Links              $800409d4       // first of the links, or 0
define K.DiscTime           $800409d8       // when the disc was made
define K.Found              $800409e0       // file that FindFile found: sector, size, attributes
define K.Steps              $800409ec
define K.ImageFile          $800409f0       // handle of the program's file
define K.Entry              $800409f4       // address of its first code
define K.LaunchStatus       $800409f8       // status and bytes of a transfer
define K.LaunchData         $80040a00       // what a program leaves for the next one, or 0
define K.FoundVolume        $80040a04       // of K.Found: its volume of the hard disk, or 0 for the disc
define K.FoundSector        $80040a08       //   sector of its entry, 0 for the first folder
define K.FoundPlace         $80040a0c       //   place of the entry there, -1 for the volume itself
define K.FoundParent        $80040a10       //   first cluster of the folder it is in
define K.NewName            $80040a14       // name that FindFile looked for last
define K.NewLength          $80040a18
define K.ScanCluster        $80040a1c       // place in a folder of the hard disk: cluster,
define K.ScanIndex          $80040a20       //   entry in it,
define K.ScanSector         $80040a24       //   and where that is
define K.ScanPlace          $80040a28
define K.Files              $80040a2c       // first of the open files of the hard disk, or 0
define K.DiskSectors        $80040a30       // 0: there is no hard disk
define K.BlockData          $80040a34       // address of 8 blocks of 4 KB
define K.BlockClock         $80040a38
define K.BlockTags          $80040a40       // first sector of each block, or -1
define K.BlockChanged       $80040a60       // 1: has to be written
define K.BlockUse           $80040a80       // K.BlockClock when it was used last
define K.DiskModel          $80040aa0       // names of the hard disk, as strings
define K.DiskSerial         $80040aa8
define K.DiskModelText      $80040ab0
define K.DiskSerialText     $80040adc
define K.DiskPassword       $80040b00
define K.DiskSecret         $80040b50       // 28 bytes of them, decrypted: with the key
define K.DiskKey            $80040b58
define K.Times              $80040b70       // of a file: made, used, written, changed
define K.Unit               $80040b90       // bytes that a file takes at least, - 1
define K.ReadOnly           $80040b94       // 1: it is on a disc
define K.EntryName          $80040b98       // entry of a folder: address of its name, length,
define K.EntryLength        $80040b9c
define K.EntrySize          $80040ba0
define K.EntryAttributes    $80040ba4
define K.Fields             $80040bb0       // a date, 16 bytes
define K.EntryCopy          $80040bc0       // 64 bytes
define K.Volumes            $80040c00       // 6 of Vol.Size bytes
define K.Hardware           $80040d00       // XboxHardwareInfo: flags, revisions of the GPU and the bridge
define K.VideoCable         $80040d08       // HalBootSMCVideoMode
define K.TrayState          $80040d0c       // of the DVD drive, and how often it has changed
define K.TrayChanges        $80040d10
define K.Notify             $80040d14       // first registration of HalRegisterShutdownNotification, or 0
define K.GoingDown          $80040d18       // 1: the console restarts or goes off
define K.SavedPicture       $80040d1c
define K.CachePages         $80040d20
define K.Names              $80040d24       // first of the names of objects, see Names.cds
define K.DeviceVolumes      $80040d28       // volumes of programs' devices, see Device.cds
define K.Eeprom             $80040e00       // 256 bytes
define K.EepromUser         $80040e60       //   what the user can change


//------------------------------------------------------------------------------
// Processor block. Segment fs starts at it.
//------------------------------------------------------------------------------
define Pcr                  $80040100
define Pcr.StackBase        $80040104
define Pcr.StackLimit       $80040108
define Pcr.TibSelf          $80040118
define Pcr.Self             $8004011c
define Pcr.Prcb             $80040120
define Pcr.Irql             $80040124
define Pcr.Thread           $80040128
define Pcr.Next             $8004012c       // thread that takes over next, or 0
define Pcr.Idle             $80040130


//------------------------------------------------------------------------------
// Objects that threads wait for begin with these
//------------------------------------------------------------------------------
define Obj.Type             $00             // 0 1 event, 2 mutant, 5 semaphore, 6 thread, 8 9 timer
define Obj.Size             $02             // in words of 4 bytes
define Obj.Inserted         $03             // timer: is in the list
define Obj.Signal           $04
define Obj.Waiting          $08             // list of wait blocks

define Mutant.Entry         $10
define Mutant.Owner         $18
define Mutant.Abandoned     $1c
define Semaphore.Limit      $10
define Timer.Due            $10
define Timer.Entry          $18
define Timer.Dpc            $20
define Timer.Period         $24

define Block.Thread         $08             // wait block, $18 bytes
define Block.Object         $0c
define Block.Next           $10
define Block.Key            $14
define Block.Type           $16             // 0: waits for all, 1: for any


//------------------------------------------------------------------------------
// Thread, $140 bytes
//------------------------------------------------------------------------------
define Th.Mutants           $10
define Th.StackBase         $1c
define Th.StackLimit        $20
define Th.KernelStack       $24
define Th.Tls               $28
define Th.State             $2c             // 1 ready, 2 running, 3 next, 4 ended, 5 waiting
define Th.Alerted           $2d
define Th.Alertable         $2f
define Th.Saturation        $31
define Th.Priority          $32
define Th.KernelApcs        $34
define Th.UserApcs          $3c
define Th.Process           $44
define Th.ApcInProgress     $48
define Th.KernelApcPending  $49
define Th.UserApcPending    $4a
define Th.ApcQueueable      $4b
define Th.Switches          $4c
define Th.WaitStatus        $50
define Th.WaitIrql          $54
define Th.WaitMode          $55
define Th.WaitNext          $56
define Th.WaitReason        $57
define Th.WaitBlocks        $58
define Th.Entry             $5c             // in a list of K.Ready
define Th.WaitTime          $64
define Th.ApcDisable        $68
define Th.Quantum           $6c
define Th.BasePriority      $70
define Th.DisableBoost      $73
define Th.SuspendCount      $75
define Th.Terminated        $77
define Th.Timer             $88
define Th.TimerBlock        $b0
define Th.SuspendApc        $c8
define Th.SuspendSemaphore  $f0
define Th.ListEntry         $104
define Th.CreateTime        $110
define Th.ExitTime          $118
define Th.ExitStatus        $120
define Th.ReapEntry         $124
define Th.Id                $12c
define Th.Start             $130
define Th.Irps              $134            // requests of its own

define Process.Threads      $08
define Process.StackCount   $10
define Process.Quantum      $14
define Process.Priority     $18


//------------------------------------------------------------------------------
// DPC, APC and interrupt object
//------------------------------------------------------------------------------
define Dpc.Inserted         $02
define Dpc.Entry            $04
define Dpc.Routine          $0c
define Dpc.Context          $10
define Dpc.Argument1        $14
define Dpc.Argument2        $18

define Apc.Mode             $02
define Apc.Inserted         $03
define Apc.Thread           $04
define Apc.Entry            $08
define Apc.KernelRoutine    $10
define Apc.RundownRoutine   $14
define Apc.NormalRoutine    $18
define Apc.Context          $1c
define Apc.Argument1        $20
define Apc.Argument2        $24

define Int.Routine          $00
define Int.Context          $04
define Int.Line             $08
define Int.Irql             $0c
define Int.Connected        $10
define Int.Mode             $14


//------------------------------------------------------------------------------
// Memory
//------------------------------------------------------------------------------
define Page.Fixed           $01             // use of a page. 0: free
define Page.Contiguous      $02
define Page.System          $03
define Page.Table           $04
define Page.Virtual         $05
define Page.Stack           $06
define Page.Pool            $10             // to $17: pool blocks of 16 to 2048 bytes

define Pte.End              $200            // last page of an allocation
define Pte.Used             $400
define Pte.Guard            $800
define Pte.Normal           $463            // can be read and written

define Region.Base          $00             // sorted by it
define Region.Size          $04
define Region.Protect       $08


//------------------------------------------------------------------------------
// Object types, $1c bytes, and the timer that has a handle
//------------------------------------------------------------------------------
define Type.Close           $08
define Type.Delete          $0c
define Type.Default         $14             // where the part to wait for is

define HTimer.Dpc           $28
define HTimer.Apc           $44
define HTimer.Thread        $6c             // that gets the APC, or 0


//------------------------------------------------------------------------------
// In front of each object that has a handle
//------------------------------------------------------------------------------
define Header.Pointers      -$10
define Header.Handles       -$0c
define Header.Type          -$08
define Header.Flags         -$04


//------------------------------------------------------------------------------
// Ports, as Pci.cds places them
//------------------------------------------------------------------------------
define Port.PciAddress      $0cf8
define Port.PciData         $0cfc
define Port.SmbStatus       $c000
define Port.SmbControl      $c002
define Port.SmbAddress      $c004
define Port.SmbData         $c006
define Port.SmbCommand      $c008


//------------------------------------------------------------------------------
// Colors
//------------------------------------------------------------------------------
define Color.Back           $000a0f0a
define Color.Title          $0092d42a
define Color.Line           $00355a12
define Color.Name           $00809080
define Color.Text           $00e4ece0
define Color.Fault          $00ff6048
