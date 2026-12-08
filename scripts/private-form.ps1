param(
    [string]$Action = 'Status',
    [string]$CsvPath = '',
    [string]$Field = '',
    [string]$Destination = '',
    [string]$ExpectedField = '',
    [string]$TargetUrl = '',
    [scriptblock]$ReadClipboard,
    [scriptblock]$WriteClipboard
)

$script:PrivateFormExit = 1

function Invoke-PrivateForm {
    param(
        [string]$Action = 'Status',
        [string]$CsvPath = '',
        [string]$Field = '',
        [string]$Destination = '',
        [string]$ExpectedField = '',
        [string]$TargetUrl = '',
        [scriptblock]$ReadClipboard,
        [scriptblock]$WriteClipboard
    )

    $ErrorActionPreference = 'Stop'
    $WarningPreference = 'SilentlyContinue'
    $InformationPreference = 'SilentlyContinue'
    $VerbosePreference = 'SilentlyContinue'
    $DebugPreference = 'SilentlyContinue'
    $ProgressPreference = 'SilentlyContinue'
    $script:PrivateFormExit = 1

    function Emit([string]$Message, [int]$Code) {
        $script:PrivateFormExit = $Code
        Write-Output $Message
    }

    function Drop-CaughtError {
        if ($Error.Count -gt 0) {
            $Error.RemoveAt(0)
        }
    }

    function Parse-CsvDocument([string]$Text) {
        $rows = New-Object System.Collections.Generic.List[object]
        $cells = New-Object System.Collections.Generic.List[string]
        $current = New-Object System.Text.StringBuilder
        $quoted = $false
        $length = $Text.Length
        for ($index = 0; $index -lt $length; $index++) {
            $char = $Text[$index]
            if ($quoted) {
                if ($char -eq '"') {
                    $next = $index + 1
                    if ($next -lt $length -and $Text[$next] -eq '"') {
                        [void]$current.Append('"')
                        $index++
                        continue
                    }
                    $quoted = $false
                    continue
                }
                [void]$current.Append($char)
                continue
            }
            if ($char -eq '"') {
                $quoted = $true
                continue
            }
            if ($char -eq ',') {
                $cells.Add($current.ToString())
                [void]$current.Clear()
                continue
            }
            if ($char -eq "`r") {
                continue
            }
            if ($char -eq "`n") {
                $cells.Add($current.ToString())
                [void]$current.Clear()
                $rows.Add($cells.ToArray())
                $cells = New-Object System.Collections.Generic.List[string]
                continue
            }
            [void]$current.Append($char)
        }
        if ($quoted) {
            return $null
        }
        if ($current.Length -gt 0 -or $cells.Count -gt 0) {
            $cells.Add($current.ToString())
            $rows.Add($cells.ToArray())
        }
        return $rows
    }

    function Get-FieldRule([string]$Name) {
        switch ($Name) {
            'full_name' { return @('moonbit', 'agentic-os') }
            'email' { return @('moonbit', 'agentic-os') }
            'phone' { return @('moonbit', 'agentic-os') }
            'national_id' { return @('moonbit') }
            'bank_account' { return @('moonbit') }
            'bank_branch' { return @('moonbit') }
            'moonbit_participation' { return @('moonbit') }
            'province_city_address' { return @('agentic-os') }
            default { return $null }
        }
    }

    function Get-UsedByDestination([string]$Token) {
        $normalized = $Token.Trim().ToLowerInvariant()
        switch ($normalized) {
            'moonbit' { return 'moonbit' }
            'agentic-os' { return 'agentic-os' }
            'highyou' { return 'highyou' }
            default { return '' }
        }
    }

    function Read-PrivateTable([string]$Path) {
        if ([string]::IsNullOrWhiteSpace($Path)) {
            $root = Split-Path -Parent $PSScriptRoot
            if ([string]::IsNullOrWhiteSpace($root)) {
                $root = Split-Path -Parent $PSCommandPath
            }
            $Path = Join-Path $root '.private\报名敏感资料.csv'
        }
        try {
            $utf8 = New-Object System.Text.UTF8Encoding $false
            $text = [System.IO.File]::ReadAllText($Path, $utf8)
        } catch {
            Drop-CaughtError
            return @{ Ok = $false; Error = 'bad-csv' }
        }
        if ([string]::IsNullOrWhiteSpace($text)) {
            return @{ Ok = $false; Error = 'bad-csv' }
        }
        $parsed = Parse-CsvDocument $text
        if ($null -eq $parsed -or $parsed.Count -eq 0) {
            return @{ Ok = $false; Error = 'bad-csv' }
        }
        $expected = @('field', 'label', 'value', 'used_by', 'note')
        $header = @($parsed[0])
        if ($header.Count -ne $expected.Count) {
            return @{ Ok = $false; Error = 'schema' }
        }
        for ($column = 0; $column -lt $expected.Count; $column++) {
            if ($header[$column] -ne $expected[$column]) {
                return @{ Ok = $false; Error = 'schema' }
            }
        }
        $records = New-Object System.Collections.Generic.List[object]
        $seen = @{}
        for ($rowIndex = 1; $rowIndex -lt $parsed.Count; $rowIndex++) {
            $row = @($parsed[$rowIndex])
            $blank = $true
            foreach ($cell in $row) {
                if (-not [string]::IsNullOrWhiteSpace([string]$cell)) {
                    $blank = $false
                    break
                }
            }
            if ($blank) {
                continue
            }
            if ($row.Count -ne $expected.Count) {
                return @{ Ok = $false; Error = 'schema' }
            }
            $fieldKey = [string]$row[0]
            if ([string]::IsNullOrWhiteSpace($fieldKey)) {
                return @{ Ok = $false; Error = 'unknown-field' }
            }
            $denied = @('password', 'passwd', 'pwd', '密码', 'verification_code', 'otp', 'api_key')
            if ($denied -contains $fieldKey.ToLowerInvariant() -or $fieldKey -eq '密码') {
                return @{ Ok = $false; Error = 'password-denied' }
            }
            $rule = Get-FieldRule $fieldKey
            if ($null -eq $rule) {
                return @{ Ok = $false; Error = 'unknown-field' }
            }
            if ($seen.ContainsKey($fieldKey.ToLowerInvariant())) {
                return @{ Ok = $false; Error = 'duplicate-key' }
            }
            $seen[$fieldKey.ToLowerInvariant()] = $true
            $used = New-Object System.Collections.Generic.List[string]
            $usedText = [string]$row[3]
            $usedUncertain = $false
            if (-not [string]::IsNullOrWhiteSpace($usedText)) {
                $parts = $usedText.Split(@(',', ';', '|'))
                foreach ($part in $parts) {
                    if ([string]::IsNullOrWhiteSpace($part)) {
                        continue
                    }
                    $mapped = Get-UsedByDestination $part
                    if ([string]::IsNullOrWhiteSpace($mapped)) {
                        $usedUncertain = $true
                        break
                    }
                    if (-not $used.Contains($mapped)) {
                        $used.Add($mapped)
                    }
                }
            }
            $records.Add([pscustomobject]@{
                Key = $fieldKey
                Value = [string]$row[2]
                Allowed = @($rule)
                UsedBy = @($used.ToArray())
                UsedUncertain = $usedUncertain
            })
        }
        return @{ Ok = $true; Rows = @($records.ToArray()) }
    }

    function Find-Record($Rows, [string]$Name) {
        foreach ($record in $Rows) {
            if ($record.Key -eq $Name) {
                return $record
            }
        }
        return $null
    }

    function Set-PrivateClipboard([string]$Text, [bool]$Clear) {
        try {
            if ($WriteClipboard) {
                if ($Clear) {
                    & $WriteClipboard $null
                } else {
                    & $WriteClipboard $Text
                }
                return $true
            }
            if ($Clear) {
                Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
                [System.Windows.Forms.Clipboard]::Clear()
                return $true
            }
            Set-Clipboard -Value $Text
            return $true
        } catch {
            Drop-CaughtError
            return $false
        }
    }

    function Get-PrivateClipboard {
        try {
            if ($ReadClipboard) {
                return [string](& $ReadClipboard)
            }
            return [string](Get-Clipboard -Raw -ErrorAction Stop)
        } catch {
            Drop-CaughtError
            return $null
        }
    }

    $actionName = $Action.Trim().ToLowerInvariant()
    if ($actionName -notin @('status', 'copy', 'clear')) {
        Emit 'ERROR:bad-action' 1
        return
    }
    if ($actionName -eq 'copy' -and [string]::IsNullOrWhiteSpace($Field)) {
        Emit 'ERROR:missing-field' 1
        return
    }
    if ($actionName -eq 'copy' -and [string]::IsNullOrWhiteSpace($Destination)) {
        Emit 'ERROR:missing-destination' 1
        return
    }
    if ($actionName -eq 'clear' -and [string]::IsNullOrWhiteSpace($ExpectedField)) {
        Emit 'ERROR:missing-expected-field' 1
        return
    }

    $loaded = Read-PrivateTable $CsvPath
    if (-not $loaded.Ok) {
        Emit ("ERROR:" + $loaded.Error) 1
        return
    }

    if ($actionName -eq 'status') {
        foreach ($record in $loaded.Rows) {
            $present = -not [string]::IsNullOrWhiteSpace($record.Value)
            $flag = 'false'
            if ($present) {
                $flag = 'true'
            }
            Emit ("key={0} present={1}" -f $record.Key, $flag) 0
        }
        if ($loaded.Rows.Count -eq 0) {
            $script:PrivateFormExit = 0
        }
        return
    }

    $lookupName = $Field
    if ($actionName -eq 'clear') {
        $lookupName = $ExpectedField
    }
    $record = Find-Record $loaded.Rows $lookupName
    if ($null -eq $record) {
        Emit 'ERROR:missing-field' 1
        return
    }

    if ($actionName -eq 'copy') {
        $destinationName = $Destination.Trim().ToLowerInvariant()
        if ($destinationName -eq 'highyou') {
            Emit 'ERROR:insecure-destination' 1
            return
        }
        if ($destinationName -notin @('moonbit', 'agentic-os')) {
            Emit 'ERROR:unknown-destination' 1
            return
        }
        $moonUrl = 'https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg'
        $agentUrls = @(
            'https://www.taiyi.top/'
            'https://www.taiyi.top/competition-details?id=4fb6ad2c-bc98-11f1-8bb8-02420a000047'
        )
        $urlOk = $false
        if ($destinationName -eq 'moonbit' -and $TargetUrl -eq $moonUrl) {
            $urlOk = $true
        }
        if ($destinationName -eq 'agentic-os' -and $agentUrls -contains $TargetUrl) {
            $urlOk = $true
        }
        if (-not $urlOk) {
            Emit 'ERROR:target-url' 1
            return
        }
        if ($destinationName -notin @($record.Allowed)) {
            Emit 'ERROR:field-not-allowed' 1
            return
        }
        if ($record.UsedUncertain) {
            Emit 'ERROR:uncertain-used-by' 1
            return
        }
        if ($record.UsedBy.Count -gt 0 -and $destinationName -notin @($record.UsedBy)) {
            Emit 'ERROR:field-not-allowed' 1
            return
        }
        if ([string]::IsNullOrWhiteSpace($record.Value)) {
            Emit 'ERROR:empty-value' 1
            return
        }
        if (-not (Set-PrivateClipboard $record.Value $false)) {
            Emit 'ERROR:clipboard' 1
            return
        }
        Emit ("COPIED:{0} destination={1}" -f $record.Key, $destinationName) 0
        return
    }

    if ([string]::IsNullOrWhiteSpace($record.Value)) {
        Emit ("SKIPPED:{0}" -f $record.Key) 0
        return
    }
    $clipboardValue = Get-PrivateClipboard
    if ($null -eq $clipboardValue) {
        Emit 'ERROR:clipboard' 1
        return
    }
    if (-not $clipboardValue.Equals($record.Value, [System.StringComparison]::Ordinal)) {
        Emit ("SKIPPED:{0}" -f $record.Key) 0
        return
    }
    if (-not (Set-PrivateClipboard '' $true)) {
        Emit 'ERROR:clipboard' 1
        return
    }
    Emit ("CLEARED:{0}" -f $record.Key) 0
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-PrivateForm -Action $Action -CsvPath $CsvPath -Field $Field -Destination $Destination -ExpectedField $ExpectedField -TargetUrl $TargetUrl -ReadClipboard $ReadClipboard -WriteClipboard $WriteClipboard
    exit $script:PrivateFormExit
}
