<#
.SYNOPSIS
  Analyze rtl/ and tb/ with GHDL (VHDL-2008), then run every tb_* entity.
.EXAMPLE
  .\sim\run_all.ps1 [-Only tb_name] [-Wave]
#>
param(
    [string]$Only,
    [switch]$Wave
)
$ErrorActionPreference = 'Continue'  # native stderr must not abort (PS 5.1)

$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root 'sim/work'

# Locate ghdl: PATH first, then the WinGet install location.
$cmd = Get-Command ghdl -ErrorAction SilentlyContinue
if ($cmd) { $ghdl = $cmd.Source }
else {
    $hit = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\ghdl.ghdl.ucrt64.mcode_*\bin\ghdl.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $hit) { Write-Error 'ghdl not found on PATH or in the WinGet packages folder.'; exit 2 }
    $ghdl = $hit.FullName
}

# Start from an empty library: re-analyzing into a stale one can leave a unit
# that analyzed against an old dependency "obsoleted" (the retry loop below
# only re-runs files that failed).
if (Test-Path $work) { Remove-Item -Recurse -Force $work -ErrorAction Stop }
New-Item -ItemType Directory -Force $work | Out-Null
Set-Location $root

# Packages (*_pkg.vhd) first, then everything else; rtl before tb.
function Get-Ordered([string]$dir) {
    $all = @(Get-ChildItem (Join-Path $root $dir) -Filter *.vhd -File -ErrorAction SilentlyContinue | Sort-Object Name)
    @($all | Where-Object { $_.Name -like '*_pkg.vhd' }) + @($all | Where-Object { $_.Name -notlike '*_pkg.vhd' })
}
$files = @(Get-Ordered 'rtl') + @(Get-Ordered 'tb')

# Analyze; retry failed files while progress is made (entity-before-user ordering).
$pending = @($files)
while ($pending.Count -gt 0) {
    $failed = @(); $errs = @{}
    foreach ($f in $pending) {
        $out = & $ghdl -a --std=08 --workdir=sim/work $f.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { $failed += $f; $errs[$f.Name] = $out }
    }
    if ($failed.Count -eq $pending.Count) {
        foreach ($f in $failed) { Write-Host "ANALYSIS FAIL $($f.Name)"; $errs[$f.Name] | ForEach-Object { Write-Host "$_" } }
        exit 1
    }
    $pending = $failed
}

# A testbench is any entity named tb_* declared in tb/ (tb_*_pkg packages are not).
$tbs = @(Get-ChildItem (Join-Path $root 'tb') -Filter '*.vhd' -File -ErrorAction SilentlyContinue |
    ForEach-Object { Select-String -Path $_.FullName -Pattern '^\s*entity\s+(tb_\w+)\s+is' } |
    ForEach-Object { $_.Matches[0].Groups[1].Value.ToLower() } | Sort-Object -Unique)
if ($Only) { $tbs = @($tbs | Where-Object { $_ -eq $Only }) }
if ($tbs.Count -eq 0) { Write-Host "No testbench found$(if ($Only) { " named $Only" })."; exit 1 }

$bad = 0
foreach ($tb in $tbs) {
    # -r elaborates and runs (the mcode backend produces no standalone executable).
    $runArgs = @('--assert-level=error')
    if ($Wave) { $runArgs += "--wave=sim/$tb.ghw" }
    & $ghdl -r --std=08 --workdir=sim/work $tb @runArgs
    if ($LASTEXITCODE -eq 0) { Write-Host "PASS $tb" } else { Write-Host "FAIL $tb"; $bad++ }
}
exit $(if ($bad) { 1 } else { 0 })
