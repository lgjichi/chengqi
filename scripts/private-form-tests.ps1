# Synthetic tests only. Never open the real .private CSV.
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot 'private-form.ps1'
. $scriptPath

$root = Join-Path ([System.IO.Path]::GetTempPath()) ('private-form-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$secret = 'FAKEVALUE-zz-99001'
$other = 'OTHERVALUE-zz-99002'
$moonUrl = 'https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg'
$agentUrl = 'https://www.taiyi.top/competition-details?id=4fb6ad2c-bc98-11f1-8bb8-02420a000047'

function Write-Dummy([string]$Name, [string]$Body) {
    $path = Join-Path $root $Name
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $Body, $utf8)
    return $path
}

function Assert-Clean([string]$Name, $Lines) {
    $text = (@($Lines) | ForEach-Object { [string]$_ }) -join "`n"
    if ($text.Contains($secret) -or $text.Contains($other)) {
        $script:failures.Add($Name + ':stdout-contained-dummy')
    }
}

function Assert-Equal([string]$Name, $Actual, $Expected) {
    $left = (@($Actual) | ForEach-Object { [string]$_ }) -join "`n"
    $right = (@($Expected) | ForEach-Object { [string]$_ }) -join "`n"
    if ($left -ne $right) {
        $script:failures.Add($Name)
    }
}

$rows = @(
    'field,label,value,used_by,note'
    'full_name,n,' + $secret + ',,'
    'email,e,person@example.test,,'
    'phone,p,13800000000,,'
    'national_id,i,' + $other + ',,'
    'bank_account,b,6222000000000000,,'
    'bank_branch,br,branch-dummy,,'
    'moonbit_participation,mp,no,,'
    'province_city_address,a,region-dummy,,'
)
$csv = Write-Dummy 'ok.csv' (($rows -join "`n") + "`n")

$status = @(Invoke-PrivateForm -Action Status -CsvPath $csv)
Assert-Clean 'status' $status
Assert-Equal 'status-lines' $status @(
    'key=full_name present=true'
    'key=email present=true'
    'key=phone present=true'
    'key=national_id present=true'
    'key=bank_account present=true'
    'key=bank_branch present=true'
    'key=moonbit_participation present=true'
    'key=province_city_address present=true'
)
if ($script:PrivateFormExit -ne 0) { $failures.Add('status-exit') }

$clip = @{ Text = 'keep-user-clip' }
$read = { $clip.Text }
$write = {
    param($Incoming)
    if ($null -eq $Incoming) { $clip.Text = '' } else { $clip.Text = [string]$Incoming }
}

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field national_id -Destination moonbit -TargetUrl $moonUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'copy-denied' $copied
Assert-Equal 'national-id-empty-used-by' $copied @('COPIED:national_id destination=moonbit')
if ($clip.Text -ne $other) { $failures.Add('national-id-clipboard') }

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field national_id -Destination highyou -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'highyou' $copied
Assert-Equal 'highyou-refused' $copied @('ERROR:insecure-destination')

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field province_city_address -Destination moonbit -TargetUrl $moonUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'address-not-moonbit' $copied @('ERROR:field-not-allowed')

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field moonbit_participation -Destination agentic-os -TargetUrl $agentUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'participation-not-agentic' $copied @('ERROR:field-not-allowed')

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field bank_account -Destination agentic-os -TargetUrl $agentUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'bank-not-agentic' $copied @('ERROR:field-not-allowed')

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field full_name -Destination moonbit -TargetUrl $moonUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'copy-name' $copied
Assert-Equal 'copy-name' $copied @('COPIED:full_name destination=moonbit')
if ($clip.Text -ne $secret) { $failures.Add('copy-name-clipboard') }
if ($script:PrivateFormExit -ne 0) { $failures.Add('copy-name-exit') }

$cleared = @(Invoke-PrivateForm -Action Clear -CsvPath $csv -ExpectedField full_name -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'clear-match' $cleared
Assert-Equal 'clear-match' $cleared @('CLEARED:full_name')
if ($clip.Text -ne '') { $failures.Add('clear-match-clipboard') }

$clip.Text = 'unrelated-user-text'
$skipped = @(Invoke-PrivateForm -Action Clear -CsvPath $csv -ExpectedField email -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'clear-skip' $skipped
Assert-Equal 'clear-skip' $skipped @('SKIPPED:email')
if ($clip.Text -ne 'unrelated-user-text') { $failures.Add('clear-skip-clipboard') }

$copied = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field province_city_address -Destination agentic-os -TargetUrl $agentUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Clean 'copy-address' $copied
Assert-Equal 'copy-address' $copied @('COPIED:province_city_address destination=agentic-os')
if ($clip.Text -ne 'region-dummy') { $failures.Add('copy-address-clipboard') }

$unknown = Write-Dummy 'unknown.csv' "field,label,value,used_by,note`nlegal_name,n,zzz,moonbit,note`n"
$badField = @(Invoke-PrivateForm -Action Status -CsvPath $unknown)
Assert-Equal 'unknown-field' $badField @('ERROR:unknown-field')

$dup = Write-Dummy 'dup.csv' "field,label,value,used_by,note`nemail,e,a@example.test,moonbit,n`nemail,e,b@example.test,moonbit,n`n"
$dupOut = @(Invoke-PrivateForm -Action Status -CsvPath $dup)
Assert-Equal 'duplicate' $dupOut @('ERROR:duplicate-key')

$schema = Write-Dummy 'schema.csv' "field,label,secret,used_by,note`nemail,e,a@example.test,moonbit,n`n"
$schemaOut = @(Invoke-PrivateForm -Action Status -CsvPath $schema)
Assert-Equal 'schema' $schemaOut @('ERROR:schema')

$broken = Write-Dummy 'broken.csv' "field,label,value,used_by,note`n`"email,e,a@example.test,moonbit,n`n"
$brokenOut = @(Invoke-PrivateForm -Action Status -CsvPath $broken)
Assert-Equal 'broken' $brokenOut @('ERROR:bad-csv')

$password = Write-Dummy 'password.csv' "field,label,value,used_by,note`npassword,p,nope,moonbit,n`n"
$passwordOut = @(Invoke-PrivateForm -Action Status -CsvPath $password)
Assert-Equal 'password' $passwordOut @('ERROR:password-denied')

$unsure = Write-Dummy 'unsure.csv' "field,label,value,used_by,note`nphone,p,13900000000,unknown-contest,n`n"
$unsureOut = @(Invoke-PrivateForm -Action Copy -CsvPath $unsure -Field phone -Destination agentic-os -TargetUrl $agentUrl -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'uncertain-used-by' $unsureOut @('ERROR:uncertain-used-by')

$missingDest = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field email -Destination elsewhere -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'unknown-destination' $missingDest @('ERROR:unknown-destination')

$badUrl = @(Invoke-PrivateForm -Action Copy -CsvPath $csv -Field email -Destination moonbit -TargetUrl 'https://example.invalid/form' -ReadClipboard $read -WriteClipboard $write)
Assert-Equal 'bad-url' $badUrl @('ERROR:target-url')

$resolved = [System.IO.Path]::GetFullPath($root)
$tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
$tempRoot = $tempRoot.TrimEnd([char[]]@('\', '/')) + [System.IO.Path]::DirectorySeparatorChar
$leaf = [System.IO.Path]::GetFileName($resolved)
$underTemp = $resolved.StartsWith($tempRoot, [System.StringComparison]::OrdinalIgnoreCase)
if ($underTemp -and $leaf.StartsWith('private-form-tests-') -and $leaf.Length -eq 51) {
    Remove-Item -LiteralPath $resolved -Recurse -Force
} else {
    $failures.Add('refusing-delete')
}
if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Output ('FAIL:' + $_) }
    exit 1
}
Write-Output 'PASS'
exit 0
