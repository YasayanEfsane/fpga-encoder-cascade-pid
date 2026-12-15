<#
.SYNOPSIS
  Analyze rtl/ and tb/ with GHDL (VHDL-2008), then run every tb_* entity.
.EXAMPLE
  .\sim\run_all.ps1 [-Only tb_name] [-Wave] [-Generic NAME=VALUE[,...]]
  -Generic sets top-level generics of the one testbench -Only names, e.g.
  -Only tb_servo_closed_loop -Generic LOG_FILE=sim/log.csv (paths are relative
  to the repository root).
#>
param(
    [string]$Only,
    [switch]$Wave,
    [string[]]$Generic = @()
)
$ErrorActionPreference = 'Continue'  # native stderr must not abort (PS 5.1)
if ($Generic.Count -gt 0 -and -not $Only) {
    # GHDL rejects an override for a generic the entity does not declare.
    Write-Host '-Generic needs -Only <testbench>: the other testbenches do not have those generics.'
    exit 1
}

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
Push-Location $root   # restored by Pop-Location before every exit below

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
        Pop-Location
        exit 1
    }
    $pending = $failed
}

# A testbench is any entity named tb_* declared in tb/ (tb_*_pkg packages are not).
$tbs = @(Get-ChildItem (Join-Path $root 'tb') -Filter '*.vhd' -File -ErrorAction SilentlyContinue |
    ForEach-Object { Select-String -Path $_.FullName -Pattern '^\s*entity\s+(tb_\w+)\s+is' } |
    ForEach-Object { $_.Matches[0].Groups[1].Value.ToLower() } | Sort-Object -Unique)
if ($Only) { $tbs = @($tbs | Where-Object { $_ -eq $Only }) }
if ($tbs.Count -eq 0) { Write-Host "No testbench found$(if ($Only) { " named $Only" })."; Pop-Location; exit 1 }

$bad = 0
$results = @()
$suite = [System.Diagnostics.Stopwatch]::StartNew()
foreach ($tb in $tbs) {
    # -r elaborates and runs (the mcode backend produces no standalone executable).
    $runArgs = @('--assert-level=error')
    if ($Wave) { $runArgs += "--wave=sim/$tb.ghw" }
    foreach ($g in $Generic) { $runArgs += "-g$g" }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $ghdl -r --std=08 --workdir=sim/work $tb @runArgs
    $ok = ($LASTEXITCODE -eq 0)
    $sw.Stop()
    if ($ok) { Write-Host "PASS $tb" } else { Write-Host "FAIL $tb"; $bad++ }
    $results += [pscustomobject]@{ Name = $tb; Ok = $ok; Seconds = $sw.Elapsed.TotalSeconds }
}
$suite.Stop()

# Summary table (one line per testbench), with a decimal point on any locale.
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$ver = (& $ghdl --version 2>$null | Select-Object -First 1) -replace '\s*\[.*\]\s*$', ''
$line = '-' * 52
Write-Host ''
Write-Host $line
Write-Host (' {0}, VHDL-2008' -f $ver)
Write-Host $line
Write-Host (' {0,-28}{1,-8}{2,12}' -f 'Testbench', 'Result', 'Wall time')
Write-Host $line
foreach ($r in $results) {
    Write-Host (' {0,-28}' -f $r.Name) -NoNewline
    if ($r.Ok) { Write-Host ('{0,-8}' -f 'PASS') -ForegroundColor Green -NoNewline }
    else       { Write-Host ('{0,-8}' -f 'FAIL') -ForegroundColor Red -NoNewline }
    Write-Host ([string]::Format($inv, '{0,10:N1} s', $r.Seconds))
}
Write-Host $line
Write-Host ([string]::Format($inv, ' {0} of {1} testbenches passed in {2:N0} s',
                             ($results.Count - $bad), $results.Count, $suite.Elapsed.TotalSeconds))
Write-Host $line
Pop-Location
exit $(if ($bad) { 1 } else { 0 })
