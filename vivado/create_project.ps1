# Creates (or re-creates) the Vivado GUI project vivado/proj/servo.xpr.
# Vivado 2026.2 crashes on non-ASCII paths such as the "Masaustu" (u-umlaut) in this
# repository's path, so the project is built and opened through an ASCII junction
# to the repository, C:\FPGA by default. The script makes the junction if it is
# missing (no administrator rights needed), then runs vivado/create_project.tcl
# through it.
#   .\vivado\create_project.ps1 [-NoRun] [-Junction C:\FPGA] [-Vivado <vivado.bat>]
# Without -NoRun it also runs synthesis and implementation (a few minutes).
# Then open <Junction>\vivado\proj\servo.xpr in Vivado (File > Open Project).
# The project is re-created from scratch, so close Vivado first.
param(
    [string]$Junction = 'C:\FPGA',
    [switch]$NoRun,
    [string]$Vivado = ''
)
$ErrorActionPreference = 'Stop'
if ($Junction -match '[^\x00-\x7F]') { throw "-Junction must be an ASCII-only path: $Junction" }

# The folder a path really is: follows a junction or link at its last component.
function Get-RealPath([string]$p) {
    $i = Get-Item -LiteralPath $p -Force
    if ($i.LinkType) {
        $t = @($i.Target)[0]
        # A symbolic link may store a relative target; junctions are always absolute.
        if (-not [IO.Path]::IsPathRooted($t)) { $t = Join-Path (Split-Path -Parent $i.FullName) $t }
        return [IO.Path]::GetFullPath($t).TrimEnd('\')
    }
    $i.FullName.TrimEnd('\')
}
$root = Get-RealPath (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if (Test-Path -LiteralPath $Junction) {
    if ((Get-RealPath $Junction) -ne $root) {
        throw "$Junction exists but is not a junction to $root; pass another -Junction."
    }
} else {
    New-Item -ItemType Junction -Path $Junction -Target $root | Out-Null
    Write-Host "Created junction $Junction -> $root"
}

if (-not $Vivado) {
    $cmd = Get-Command vivado.bat -ErrorAction SilentlyContinue
    if ($cmd) { $Vivado = $cmd.Source }
    else {
        $Vivado = Get-ChildItem 'C:\AMDDesignTools\*\Vivado\bin\vivado.bat', 'C:\Xilinx\Vivado\*\bin\vivado.bat' -ErrorAction SilentlyContinue |
                  Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
}
if (-not $Vivado -or -not (Test-Path $Vivado)) { throw 'vivado.bat not found; pass -Vivado <path>' }
if (Get-Process vivado -ErrorAction SilentlyContinue) {
    throw 'Vivado is running. Close it first: the project is re-created from scratch.'
}

New-Item -ItemType Directory -Force (Join-Path $Junction 'vivado\build') | Out-Null
$log = 'vivado/build/create_project.log'
$vargs = @('-mode', 'batch', '-nojournal', '-log', $log, '-source', 'vivado/create_project.tcl')
if (-not $NoRun) { $vargs += @('-tclargs', 'run') }
Write-Host "Running Vivado in $Junction$(if (-not $NoRun) { ' (synthesis + implementation take a few minutes)' })..."
Push-Location $Junction
try {
    $ErrorActionPreference = 'Continue'   # native stderr must not abort (PS 5.1)
    & $Vivado @vargs *> $null
    $rc = $LASTEXITCODE
} finally { Pop-Location }
Select-String -Path (Join-Path $Junction $log) -Pattern '^RESULT|^ERROR|^CRITICAL WARNING' | ForEach-Object { $_.Line }
if ($rc -ne 0) { Write-Host "Vivado failed (exit code $rc); see $Junction\vivado\build\create_project.log"; exit 1 }
Write-Host "Done. Open $Junction\vivado\proj\servo.xpr in Vivado (File > Open Project)."
