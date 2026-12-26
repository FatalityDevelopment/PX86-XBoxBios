# Compiles the sources into the two ROMs of an Xbox with AsmBuilder.
#
#   build.ps1                          build\debug: the ROMs, and what they are made of
#   build.ps1 -Configuration Release   build\release: the ROMs, nothing else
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
"kernel, $size bytes"
foreach ($rom in 'px86_xboxbios.bin', 'px86_xboxmcpx.bin') { "$($out.Substring($PSScriptRoot.Length + 1))\$rom, $((Get-Item "$out\$rom").Length) bytes" }
