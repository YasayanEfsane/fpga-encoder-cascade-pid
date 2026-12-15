<#
.SYNOPSIS
  Regenerates the report figures in docs/report/figures.
.DESCRIPTION
  1. Runs tb_servo_closed_loop with LOG_FILE=sim/closed_loop.csv (about two
     minutes with GHDL) unless that log already exists; -Rerun forces a new run.
  2. Plots it with make_figures.py (Python 3 with numpy and matplotlib), together
     with vivado/build/utilization_hier.rpt from vivado/run_vivado.ps1, if present,
     three times:
       docs/report/figures/      English, each figure with its own title
       docs/report/figures/en/   English, no titles (for the Word report)
       docs/report/figures/tr/   Turkish, no titles (for the Word report)
  3. Draws fig_sensitivity.png with make_sensitivity.py into the same three
     folders, from the logs of sim/run_sensitivity.ps1 in sim/sens (skipped,
     with a note, when they are missing; that script is not rerun here).
.EXAMPLE
  .\docs\report\make_figures.ps1 [-Rerun]
#>
param([switch]$Rerun)
$ErrorActionPreference = 'Continue'   # native stderr must not abort (PS 5.1)
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$csv = 'sim/closed_loop.csv'

Push-Location $root
try {
    if ($Rerun -or -not (Test-Path $csv)) {
        & (Join-Path $root 'sim\run_all.ps1') -Only tb_servo_closed_loop -Generic "LOG_FILE=$csv"
        if ($LASTEXITCODE -ne 0) { Write-Host 'The closed-loop test failed; no figures made.'; exit 1 }
    }
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
    if (-not $py) { Write-Host 'Python 3 not found on PATH.'; exit 2 }
    $env:PYTHONIOENCODING = 'utf-8'
    $sets = @(
        @('--out', 'docs/report/figures'),
        @('--out', 'docs/report/figures/en', '--bare'),
        @('--out', 'docs/report/figures/tr', '--lang', 'tr'))
    $script = Join-Path $PSScriptRoot 'make_figures.py'
    $common = @('--csv', $csv, '--util', 'vivado/build/utilization_hier.rpt')
    foreach ($set in $sets) {
        & $py.Source -I $script @common @set
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    if (Test-Path 'sim/sens/nominal.csv') {
        $script = Join-Path $PSScriptRoot 'make_sensitivity.py'
        foreach ($set in $sets) {
            & $py.Source -I $script --dir sim/sens @set
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    } else {
        Write-Host 'skipped fig_sensitivity.png (no logs in sim/sens; run .\sim\run_sensitivity.ps1 first)'
    }
    exit 0
} finally { Pop-Location }
