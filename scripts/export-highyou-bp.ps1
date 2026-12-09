# Export the allowlisted ChengQi plan from DOCX to PDF.
# Quit only a Word process created by this script.
param(
    [Parameter(Mandatory = $true)][string]$DocxPath,
    [Parameter(Mandatory = $true)][string]$PdfPath
)

$ErrorActionPreference = 'Stop'
if (-not ('ChengQiWordNative' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class ChengQiWordNative {
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
}
"@
}

function Get-WinWordPids {
    @(Get-Process -Name WINWORD -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.Id })
}

$DocxPath = [System.IO.Path]::GetFullPath($DocxPath)
$PdfPath = [System.IO.Path]::GetFullPath($PdfPath)
$Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$Work = Join-Path (Join-Path (Join-Path $Root '.work') 'paperwork') 'highyou-bp'
$AllowedDocx = [System.IO.Path]::GetFullPath((Join-Path $Work 'chengqi-highyou-plan.docx'))
$AllowedPdf = [System.IO.Path]::GetFullPath((Join-Path $Work 'chengqi-highyou-plan.pdf'))
if (-not ($DocxPath.Equals($AllowedDocx, [System.StringComparison]::OrdinalIgnoreCase) -and $PdfPath.Equals($AllowedPdf, [System.StringComparison]::OrdinalIgnoreCase))) {
    throw 'refusing a path outside the final plan'
}
if (-not (Test-Path -LiteralPath $DocxPath)) { throw 'allowlisted DOCX is missing' }
if (Test-Path -LiteralPath $PdfPath) { Remove-Item -LiteralPath $PdfPath -Force }

$before = Get-WinWordPids
$word = $null
$doc = $null
$owned = $false
$closed = $false
$previousSecurity = $null
$previousAlerts = $null
try {
    $word = New-Object -ComObject Word.Application
    Start-Sleep -Milliseconds 700
    $processId = [uint32]0
    $hwnd = [IntPtr]::Zero
    try { $hwnd = [IntPtr]$word.Hwnd } catch { $hwnd = [IntPtr]::Zero }
    if ($hwnd -ne [IntPtr]::Zero) {
        [void][ChengQiWordNative]::GetWindowThreadProcessId($hwnd, [ref]$processId)
        $owned = $before -notcontains [int]$processId
    } else {
        $after = @(Get-WinWordPids)
        $created = @($after | Where-Object { $before -notcontains $_ })
        if ($created.Count -eq 1) {
            $processId = [uint32]$created[0]
            $owned = $true
        } else {
            throw "cannot identify the Word process created for export: $($created -join ',')"
        }
    }
    Write-Output "word_pid=$processId owned=$owned"
    $previousSecurity = $word.AutomationSecurity
    $previousAlerts = $word.DisplayAlerts
    if ($owned) { $word.Visible = $false }
    $word.AutomationSecurity = 3
    $word.DisplayAlerts = 0
    $doc = $word.Documents.Open($DocxPath, $false, $false, $false)
    foreach ($field in $doc.Fields) { [void]$field.Update() }
    foreach ($section in $doc.Sections) {
        foreach ($index in 1, 2) {
            [void]$section.Headers.Item($index).Range.Fields.Update()
            [void]$section.Footers.Item($index).Range.Fields.Update()
        }
    }
    $doc.ExportAsFixedFormat($PdfPath, 17, $false, 0, 0, 1, 1, 0, $true, $true, 0, $true, $true, $false)
    $doc.Save()
    $doc.Close($false)
    $closed = $true
    if (-not (Test-Path -LiteralPath $PdfPath)) { throw 'Word did not create the PDF' }
    Write-Output "pdf_bytes=$((Get-Item -LiteralPath $PdfPath).Length)"
}
finally {
    if (-not $closed -and $null -ne $doc) { try { $doc.Close($false) } catch { } }
    if ($null -ne $word) {
        if ($owned) { try { $word.Quit() } catch { } }
        else {
            try { if ($null -ne $previousSecurity) { $word.AutomationSecurity = $previousSecurity } } catch { }
            try { if ($null -ne $previousAlerts) { $word.DisplayAlerts = $previousAlerts } } catch { }
        }
        try { [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($word) } catch { }
    }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
}
