# PX86-XBoxBios

Original Xbox boot ROMs for [PX86](https://github.com/FatalityDevelopment/PX86), written in CodeDesigner source (`.cds`) for x86. They come with every PX86 download.

**Official PX86 website, news and announcements: [px86.net](https://px86.net/)**

| | |
| --- | --- |
| ![The orb lights up](assets/screenshots/orb.png) | ![Its lightning powers the logo](assets/screenshots/logo.png) |
| ![Nothing to start: the power fails](assets/screenshots/failure.png) | ![No dashboard installed](assets/screenshots/nodashboard.png) |

    powershell -File build.ps1                          # build\debug: the ROMs and their parts
    powershell -File build.ps1 -Configuration Release   # build\release: the ROMs, and a ZIP of them

| ROM | Size | PX86 setting |
| --- | --- | --- |
| `px86_xboxbios.bin` | 1 MB | BIOS |
| `px86_xboxmcpx.bin` | 512 bytes | MCPX Boot ROM |

The two belong together. They work with either MCPX revision.

The build needs [AsmBuilder](https://github.com/mbacker80/AsmBuilder), in a folder beside this one or named with `-Compiler path`. Of `build`, only the two ROMs in `build\release` are in the repository. The ZIP is the download of a release: both ROMs with a readme and the license.

## Boot sequence

1. The processor starts at `$fffffff0` in the boot ROM, in 16 bit mode. The boot ROM switches to 32 bit mode and jumps to the flash ROM.
2. The loader in the flash ROM turns the boot ROM off, copies the kernel to memory, turns on paging and starts the kernel at `$80010000`.
3. The kernel sets up interrupts, memory, threads and the PCI devices, answers the system controller, and turns on the timer and the screen.
4. The start animation runs: an orb of liquid flickers and lights up, its lightning pulls two metal rings up around it. The camera pulls away from the orb and shows the dark PX86 logo above it; the lightning climbs to the logo, whose metal lights up from the middle outwards. The arcs melt the metal where they hit: molten plasma drips to the floor, splashes, spreads into glowing puddles, and cools until it is gone.
5. Meanwhile the kernel unlocks the hard disk and loads `default.xbe` from the disc in the DVD drive, or else the dashboard, `xboxdash.xbe`, from volume C of the hard disk. When the animation has ended, lightning grabs the logo, the orb takes in everything on the screen and collapses into a flash, and the program starts. PX86's fast boot, or a console that is told to start short, leaves the animation out.
6. With neither a disc nor a dashboard the orb loses its power instead: its light flickers and goes out with a few last sparks, the rings fall to the ground, the logo goes dark, and the screen says "No dashboard installed". A disc that is put in then still starts.

## Start animation

The GPU draws it at 60 pictures a second. The liquid, the lightning, the light on the rings and the power in the logo are made while it runs. Its sound plays at 48 kHz.

`assets/src` has its pictures and sounds: high-voltage arcs, the steel rings that rattle and rush past, the plasma that drips and splashes, and the power that fails, timed to the pictures. `assets/bin` has them packed for the flash ROM.

## Folders

| Folder | Contents |
| --- | --- |
| `src/mcpx` | boot ROM |
| `src/flash` | flash ROM: loader and contents |
| `src/kernel` | kernel |
| `src/animation` | start animation |
| `assets` | pictures and sounds of the animation, and the screenshots |

## Kernel functions

Programs call the kernel by export number, with the numbers, arguments and structures of the Xbox kernel:

- threads with 32 priorities, suspending, alerts and APCs
- events, semaphores, mutants, critical sections, read/write locks, and waits for up to 64 objects
- timers, DPCs, interrupt levels and interrupt handlers
- contiguous, system and virtual memory, and a pool for small blocks
- objects and handles, with names, folders of names and symbolic links
- drivers inside a program: devices, request packets, queues, and file systems on their own sectors, such as memory cards
- completion ports, and reading and writing in scattered pages
- files and folders of the disc and the hard disk: opening, reading, with events and APCs, lists with masks, and symbolic links for drive letters
- on the hard disk also making, writing, resizing, renaming and deleting them, with times and attributes
- the volumes C, E, X, Y and Z of the hard disk (FATX), as file systems and as a whole, to format them
- SHA-1, HMAC, RC4, DES, triple DES, RSA and arithmetic with large numbers
- exceptions: handlers of a program for its own errors and those of the processor, and unwinding
- the settings in the EEPROM: reading all of them, saving those of the user
- display modes, the cable and what the television can do
- the DVD drive's tray and a program's own commands for the drive, devices on the SMBus, restarting and turning off, with a notice to the program
- sections of a program that are loaded and unloaded while it runs
- time and dates, strings in ANSI and Unicode, formatted text, lists and interlocked operations

The kernel is a PE image in memory, so PX86's debugger shows its functions, threads, waits and call stacks. When a program calls a function that is missing, or when an error stops the kernel, the screen shows what happened and the console's hardware and settings.

## Memory

| Address | |
| --- | --- |
| `$00010000` | virtual memory of programs |
| `$80000000` | the console's 64 MB of memory, with the kernel at `$80010000` |
| `$c0000000` | page tables |
| `$d0000000` | stacks and other system memory |
| `$f0000000` | the same 64 MB, as the GPU sees it |
| `$fd000000` | devices, and the flash ROM at the end |

## Original work

No code, pictures or sounds were copied from a console BIOS. The code is our own.

## Source style

- `//====` boxes divide a file into sections; a `//----` line starts each function, with its description.
- Code is indented 4 spaces under its label or brace, and sub-labels (`Name.part:`) once more.
- A blank line follows each branch.
- Variables are `define` tables in the `Layout.cds` of a folder.
- Exported functions take their arguments as programs pass them.
- Arguments of `fnc` functions are in the registers that a function names. It keeps those behind the `\`; other registers that it uses may change.
