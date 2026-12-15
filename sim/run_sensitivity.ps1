<#
.SYNOPSIS
  Parameter-sensitivity runs of the closed-loop test.
.DESCRIPTION
  Runs tb_servo_closed_loop once per case below, each with one motor_model
  parameter changed through the testbench's *_PCT generics (percent of the
  nominal value); the gains stay as tuned for the nominal motor, except in
  the last two cases, which retune the acceleration loop for half the
  inertia. The cases run in parallel and each writes
    sim/sens/<case>.csv   the per-sample log (as for the report figures)
    sim/sens/<case>.txt   the testbench's notes and any failed checks
  Unlike run_all.ps1, the runs keep GHDL's default assert level, so a failed
  check is recorded and the remaining test phases still run.
  docs/report/make_sensitivity.py turns the logs into the report's table and
  figure. About two and a half minutes with ten or more cores.
.PARAMETER Only
  Run only these cases (names from the list below).
.EXAMPLE
  .\sim\run_sensitivity.ps1
.EXAMPLE
  .\sim\run_sensitivity.ps1 -Only nominal, J50
#>
param([string[]]$Only)
$ErrorActionPreference = 'Continue'   # native stderr must not abort (PS 5.1)
$root = Split-Path -Parent $PSScriptRoot

# case name -> generic overrides
$cases = [ordered]@{
    nominal = @()
    J50     = @('J_PCT=50')
    J200    = @('J_PCT=200')
    J400    = @('J_PCT=400')
    B1000   = @('B_PCT=1000')
    KM80    = @('KM_PCT=80')
    R150    = @('R_PCT=150')
    V80     = @('VSUP_PCT=80')
    # half the inertia again, with the acceleration loop retuned: Kp_acc and
    # Ki_acc both halved, then Kp_acc alone
    J50K50  = @('J_PCT=50', 'KPACC_PCT=50', 'KIACC_PCT=50')
    J50KP50 = @('J_PCT=50', 'KPACC_PCT=50')
}
if ($Only) {
    $unknown = @($Only | Where-Object { -not $cases.Contains($_) })
    if ($unknown) { Write-Error "unknown case(s): $($unknown -join ', ')"; exit 2 }
    foreach ($k in @($cases.Keys)) { if ($Only -notcontains $k) { $cases.Remove($k) } }
}

# Analyze rtl/ and tb/ into sim/work: run_all.ps1 does that, then runs only
# tb_servo_pkg (a few milliseconds of simulation).
& (Join-Path $PSScriptRoot 'run_all.ps1') -Only tb_servo_pkg | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host 'Analysis failed; run .\sim\run_all.ps1 to see why.'; exit 1 }

# Locate ghdl as run_all.ps1 does.
$cmd = Get-Command ghdl -ErrorAction SilentlyContinue
if ($cmd) { $ghdl = $cmd.Source }
else {
    $hit = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\ghdl.ghdl.ucrt64.mcode_*\bin\ghdl.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $hit) { Write-Error 'ghdl not found on PATH or in the WinGet packages folder.'; exit 2 }
    $ghdl = $hit.FullName
}

$out = Join-Path $root 'sim/sens'
New-Item -ItemType Directory -Force $out | Out-Null
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$procs = [ordered]@{}
foreach ($k in $cases.Keys) {
    $a = @('-r', '--std=08', '--workdir=sim/work', 'tb_servo_closed_loop', "-gLOG_FILE=sim/sens/$k.csv")
    $a += @($cases[$k] | ForEach-Object { "-g$_" })
    $procs[$k] = Start-Process -FilePath $ghdl -ArgumentList $a -WorkingDirectory $root -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $out "$k.out") -RedirectStandardError (Join-Path $out "$k.err")
}
$bad = 0
foreach ($k in $procs.Keys) {
    $p = $procs[$k]
    $p.WaitForExit()
    # one text file per case: the testbench's report lines (GHDL writes them to stderr)
    $txt = Join-Path $out "$k.txt"
    Get-Content (Join-Path $out "$k.err"), (Join-Path $out "$k.out") | Set-Content -Encoding utf8 $txt
    Remove-Item (Join-Path $out "$k.err"), (Join-Path $out "$k.out")
    $fails = @(Select-String -Path $txt -Pattern '\(report error\)').Count
    $ok = [bool](Select-String -Path $txt -Pattern 'all checks passed' -Quiet)
    if (-not $ok) { $bad++ }
    Write-Host ('{0,-8} {1,-36} {2}' -f $k, ($cases[$k] -join ' '), $(if ($ok) { 'all checks passed' } else { "$fails check(s) failed" }))
}
$sw.Stop()
Write-Host ('{0} cases in {1:N0} s; logs in sim/sens' -f $cases.Count, $sw.Elapsed.TotalSeconds)
exit 0
