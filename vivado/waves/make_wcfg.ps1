# Regenerates the waveform views vivado/waves/<top>.wcfg with the Vivado simulator,
# from views.tcl. Works on a copy of the sources in an ASCII-only folder, because
# the Vivado tools crash on non-ASCII paths (e.g. "Masaüstü").
#   .\vivado\waves\make_wcfg.ps1 [-Vivado C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat]
param([string]$Vivado = '')
$ErrorActionPreference = 'Continue'  # native stderr must not abort (PS 5.1); failures are checked below
$here = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $here)

if (-not $Vivado) {
    $cmd = Get-Command vivado.bat -ErrorAction SilentlyContinue
    if ($cmd) { $Vivado = $cmd.Source }
    else {
        $Vivado = Get-ChildItem 'C:\AMDDesignTools\*\Vivado\bin\vivado.bat', 'C:\Xilinx\Vivado\*\bin\vivado.bat' -ErrorAction SilentlyContinue |
                  Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
}
if (-not $Vivado -or -not (Test-Path $Vivado)) { throw 'vivado.bat not found; pass -Vivado <path>' }
$bin = Split-Path -Parent $Vivado

$work = Join-Path $env:TEMP 'servo_waves'
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item (Join-Path $root 'rtl\*.vhd'), (Join-Path $root 'tb\*.vhd'), (Join-Path $here 'views.tcl') $work

# Analysis order: packages, then each entity before its users.
$rtl = 'servo_pkg', 'enc_input_filter', 'quad_decoder', 'sample_tick', 'motion_estimator',
       'pid_core', 'cascade_controller', 'pwm_gen', 'servo_top'
$tb  = @('tb_util_pkg', 'motor_model') + @(Get-ChildItem (Join-Path $root 'tb') -Filter *.vhd |
       ForEach-Object { $_.BaseName } | Where-Object { $_ -notin 'tb_util_pkg', 'motor_model' } | Sort-Object)
$files = @($rtl + $tb | ForEach-Object { "$_.vhd" })

Push-Location $work
try {
    & (Join-Path $bin 'xvhdl.bat') --2008 --nolog @files *> xvhdl.txt
    if ($LASTEXITCODE -ne 0) { Get-Content xvhdl.txt | Select-String 'ERROR'; throw 'xvhdl failed' }
    foreach ($top in 'demo_encoder', 'demo_pwm', 'tb_servo_closed_loop') {
        # Same snapshot name as a project simulation, so the view's wdb reference matches.
        & (Join-Path $bin 'xelab.bat') --nolog --debug typical --relax "work.$top" -s "${top}_behav" *> "xelab_$top.txt"
        if ($LASTEXITCODE -ne 0) { Get-Content "xelab_$top.txt" | Select-String 'ERROR'; throw "xelab $top failed" }
        $env:WAVE_VIEW = $top
        $env:WAVE_OUT  = (Join-Path $work "$top.wcfg") -replace '\\', '/'
        & (Join-Path $bin 'xsim.bat') "${top}_behav" --nolog -tclbatch views.tcl *> "xsim_$top.txt"
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$top.wcfg")) {
            Get-Content "xsim_$top.txt" | Select-String 'ERROR'; throw "xsim view $top failed"
        }
        Copy-Item "$top.wcfg" (Join-Path $here "$top.wcfg") -Force
        Write-Host "wrote vivado\waves\$top.wcfg"
    }
} finally { Pop-Location }
