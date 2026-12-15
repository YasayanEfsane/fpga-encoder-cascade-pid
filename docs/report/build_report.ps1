<#
.SYNOPSIS
  Builds the Word reports: FPGA_Servo_Raporu_TR.docx and FPGA_Servo_Report_EN.docx.
.DESCRIPTION
  1. node build_report.js writes both .docx files from report_tr.js and
     report_en.js (run "npm install" in this folder once, for the docx package).
     Figures come from figures/tr and figures/en (make_figures.ps1); screenshots
     from screenshots/. A screenshot that is missing becomes a placeholder box.
  2. Unless -NoWord is given, Microsoft Word (through COM, invisible) fills in
     the table of contents and page numbers, saves each file, and exports a PDF
     copy to render/ for checking. Word must be installed; files you have open
     in Word are not touched (a separate Word instance is used and closed).
  -Only ai builds the AI usage document, FPGA_Servo_YZ_Kullanim_Raporu.docx, from
  report_ai.js. It is never built otherwise, because its user pastes prompt
  screenshots into the .docx; rebuilding it needs -Force and loses them.
.EXAMPLE
  .\docs\report\build_report.ps1 [-Only tr|en|ai] [-NoWord] [-Force]
#>
param([ValidateSet('tr', 'en', 'ai', '')][string]$Only = '', [switch]$NoWord, [switch]$Force)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $aiDoc = 'FPGA_Servo_YZ_Kullanim_Raporu.docx'
    if ($Only -eq 'ai' -and (Test-Path $aiDoc) -and -not $Force) {
        throw "$aiDoc already exists and may hold pasted screenshots; rebuilding would erase them. Add -Force to rebuild anyway."
    }
    if (-not (Test-Path node_modules\docx)) {
        Write-Host 'Installing the docx package (npm install) ...'
        npm install --no-fund --no-audit
        if ($LASTEXITCODE -ne 0) { throw 'npm install failed' }
    }
    node build_report.js $Only
    if ($LASTEXITCODE -ne 0) { throw 'build_report.js failed' }
    if ($NoWord) { return }

    $files = @()
    if ($Only -eq 'ai') { $files += $aiDoc }
    else {
        if ($Only -ne 'en') { $files += 'FPGA_Servo_Raporu_TR.docx' }
        if ($Only -ne 'tr') { $files += 'FPGA_Servo_Report_EN.docx' }
    }
    New-Item -ItemType Directory -Force render | Out-Null
    $word = New-Object -ComObject Word.Application
    try {
        $word.Visible = $false
        $word.DisplayAlerts = 0
        foreach ($f in $files) {
            $full = Join-Path $PSScriptRoot $f
            $doc = $word.Documents.Open($full, $false, $false, $false)
            try {
                foreach ($toc in $doc.TablesOfContents) { $toc.Update() }
                [void]$doc.Fields.Update()
                $doc.Save()
                $pages = $doc.ComputeStatistics(2)          # 2 = wdStatisticPages
                [string]$pdf = Join-Path $PSScriptRoot ('render\' + [IO.Path]::GetFileNameWithoutExtension($f) + '.pdf')
                # SaveAs2 to PDF (17 = wdFormatPDF); ExportAsFixedFormat can hang when called from PowerShell
                $doc.SaveAs2([ref]$pdf, [ref]17)
                Write-Host "$f : $pages pages; PDF copy in render\"
            } finally { $doc.Close([ref]0) }
        }
    } finally {
        $word.Quit()
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($word)
    }
} finally { Pop-Location }
