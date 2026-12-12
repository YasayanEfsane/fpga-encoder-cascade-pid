# Runs vivado/build.tcl on a copy of the sources in an ASCII-only folder and copies the
# reports back to vivado/build/. Vivado crashes on non-ASCII paths (e.g. "Masaüstü").
#   .\vivado\run_vivado.ps1 [-Part xc7a35tcpg236-1] [-Vivado C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat]
param(
    [string]$Part = 'xc7a35tcpg236-1',
    [string]$Vivado = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if (-not $Vivado) {
    $cmd = Get-Command vivado.bat -ErrorAction SilentlyContinue
    if ($cmd) { $Vivado = $cmd.Source }
    else {
        $Vivado = Get-ChildItem 'C:\AMDDesignTools\*\Vivado\bin\vivado.bat', 'C:\Xilinx\Vivado\*\bin\vivado.bat' -ErrorAction SilentlyContinue |
                  Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
}
if (-not $Vivado -or -not (Test-Path $Vivado)) { throw 'vivado.bat not found; pass -Vivado <path>' }

$work = Join-Path $env:TEMP 'servo_vivado'
if (Test-Path $work) { Remove-Item -Recurse -Force $work -ErrorAction Stop }
New-Item -ItemType Directory -Force (Join-Path $work 'rtl'), (Join-Path $work 'vivado') | Out-Null
Copy-Item (Join-Path $root 'rtl\*.vhd') (Join-Path $work 'rtl')
Copy-Item (Join-Path $root 'vivado\build.tcl'), (Join-Path $root 'vivado\timing.xdc') (Join-Path $work 'vivado')

Push-Location $work
try {
    & $Vivado -mode batch -nojournal -log vivado.log -source vivado\build.tcl -tclargs $Part *> console.txt
    $rc = $LASTEXITCODE
} finally { Pop-Location }

$out = Join-Path $root 'vivado\build'
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item (Join-Path $work 'vivado\build\*.rpt') $out -ErrorAction SilentlyContinue
Copy-Item (Join-Path $work 'vivado.log') $out -ErrorAction SilentlyContinue
Select-String -Path (Join-Path $work 'console.txt') -Pattern '^RESULT|^ERROR|CRITICAL WARNING' | ForEach-Object { $_.Line }
if ($rc -ne 0) { Write-Host "Vivado exited with code $rc (see $work\console.txt)"; exit 1 }
Write-Host "Reports: $out"
