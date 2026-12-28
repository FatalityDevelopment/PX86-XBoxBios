# Compiles the sources into the two ROMs of an Xbox with AsmBuilder.
#
#   build.ps1                          build\debug: the ROMs, and what they are made of
#   build.ps1 -Configuration Release   build\release: the ROMs, and the ZIP to download with them
#
# In build\debug the parts are in folders with the names of those in src that they come from, with their label maps.
param([ValidateSet('Debug', 'Release')][string]$Configuration = 'Debug', [string]$Compiler = '')
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'src'; $out = Join-Path $PSScriptRoot "build\$($Configuration.ToLower())"
if (!$Compiler) { $Compiler = Join-Path $PSScriptRoot '..\AsmBuilder\bin\Release\AsmBuilder.exe' }
if (!(Test-Path $Compiler)) { throw "AsmBuilder is not at $Compiler. Name its place with -Compiler" }
$Compiler = (Resolve-Path $Compiler).Path

# A Release build makes its parts in a temporary folder
$parts = if ($Configuration -eq 'Release') { Join-Path ([IO.Path]::GetTempPath()) "px86_xboxbios_$([Guid]::NewGuid().ToString('N'))" } else { $out }
foreach ($folder in 'mcpx', 'kernel', 'flash', 'assets') { New-Item -ItemType Directory -Force "$parts\$folder" | Out-Null }
Copy-Item (Join-Path $PSScriptRoot 'assets\bin\*.bin') "$parts\assets"
New-Item -ItemType Directory -Force $out | Out-Null

function Build([string[]]$Options, [string]$Folder, [string[]]$Files) {
    & $Compiler -q -cpu x86 @Options @($Files | ForEach-Object { Join-Path "$src\$Folder" "$_.cds" })
    if ($LASTEXITCODE) { throw "$Folder did not compile" }
}
Push-Location $parts   # the resource paths in Flash.cds start here
try {
    Build @('-o', 'mcpx\Mcpx.bin', '-base', '0xFFFFFE00', '-size', '0x200', '-map', 'mcpx\Mcpx.map') 'mcpx' @('Mcpx')
    Build @('-o', 'kernel\Kernel.bin', '-base', '0x80010000', '-map', 'kernel\Kernel.map') 'kernel' @('Layout', 'Header', 'Kernel', 'Interrupt', 'Irql', 'Schedule', 'Wait', 'Sync', 'Timer', 'Apc', 'Thread', 'Memory', 'Virtual', 'Object', 'Names', 'Queue', 'Device', 'Rtl', 'Text', 'Pci', 'Smc', 'Video', 'Print', 'System', 'Stop', 'Exception', 'Console', 'Font', 'Drive', 'Crypt', 'Cipher', 'Small', 'Disk', 'Fatx', 'Path', 'File', 'Launch', '..\animation\Files', '..\animation\Layout', '..\animation\Floats', '..\animation\Numbers', '..\animation\Unpack', '..\animation\Sound', '..\animation\Gpu', '..\animation\Draw', '..\animation\Liquid', '..\animation\Bolts', '..\animation\Lightning', '..\animation\Rings', '..\animation\Orb', '..\animation\Lights', '..\animation\Plasma', '..\animation\Scene', 'Export', 'Init')
    $size = (Get-Item 'kernel\Kernel.bin').Length
    if ($size -gt 0x30000) { throw "The kernel has $size bytes and runs into its variables" }
    Build @('-o', "$out\px86_xboxbios.bin", '-base', '0xFFF00000', '-size', '0x100000', '-map', 'flash\Flash.map') 'flash' @('Flash')
    Copy-Item 'mcpx\Mcpx.bin' "$out\px86_xboxmcpx.bin"
}
finally {
    Pop-Location
    if ($parts -ne $out) { Remove-Item -Recurse -Force $parts }
}
if ($Configuration -eq 'Release') {
    # The download: the two ROMs, a readme and the license. The same files always make the same ZIP
    $readme = @'
PX86 Xbox BIOS

An original Xbox BIOS and MCPX boot ROM, written for the PX86 Emulator.
They belong together: use both or neither.
They have not been tested extensively, so compatibility may vary.

FILES
  px86_xboxbios.bin   the BIOS, 1 MB
  px86_xboxmcpx.bin   the MCPX boot ROM, 512 bytes
  LICENSE.txt         the GNU General Public License, version 3

USE
  PX86 comes with these files already. To replace them, close PX86 and copy
  both .bin files into Devices\Consoles\Xbox\BIOS in the PX86 folder.

SOURCE
  https://github.com/FatalityDevelopment/PX86-XBoxBios
  You may share and change it under the terms in LICENSE.txt. No warranty.
'@
    # The date in the ZIP: when the ROMs were last committed, or now if there is a new one
    $date = [DateTimeOffset]::Now
    if ((Test-Path "$PSScriptRoot\.git") -and !(git -C $PSScriptRoot status --porcelain -- build/release)) {
        $committed = git -C $PSScriptRoot log -1 --format=%cI -- build/release
        if ($committed) { $date = [DateTimeOffset]$committed }
    }
    Add-Type -AssemblyName System.IO.Compression
    $file = [IO.File]::Create("$out\px86_xboxbios.zip"); $zip = New-Object IO.Compression.ZipArchive $file, 'Create'
    function Add([string]$Name, [byte[]]$Data) {
        $entry = $zip.CreateEntry($Name, 'Optimal'); $entry.LastWriteTime = $date
        $to = $entry.Open(); $to.Write($Data, 0, $Data.Length); $to.Dispose()
    }
    function Lines([string]$Text) { [Text.Encoding]::ASCII.GetBytes(($Text -replace "`r`n", "`n" -replace "`n", "`r`n")) }
    try {
        Add 'px86_xboxbios.bin' ([IO.File]::ReadAllBytes("$out\px86_xboxbios.bin"))
        Add 'px86_xboxmcpx.bin' ([IO.File]::ReadAllBytes("$out\px86_xboxmcpx.bin"))
        Add 'README.txt' (Lines $readme)
        Add 'LICENSE.txt' (Lines ([IO.File]::ReadAllText("$PSScriptRoot\LICENSE")))
    }
    finally { $zip.Dispose(); $file.Dispose() }
}
"kernel, $size bytes"
foreach ($rom in 'px86_xboxbios.bin', 'px86_xboxmcpx.bin') { "$($out.Substring($PSScriptRoot.Length + 1))\$rom, $((Get-Item "$out\$rom").Length) bytes" }
