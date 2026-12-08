# Portable local llama.cpp server. Binds 127.0.0.1 only. No admin, firewall, or startup changes.
# There is no API key. Do not send secrets or personal data to this local endpoint.
param(
    [Parameter(Position = 0)]
    [ValidateSet('start', 'status', 'stop', 'verify')]
    [string]$Command = 'status'
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$Root = Split-Path -Parent $PSScriptRoot
$Work = Join-Path $Root '.work\local-ai'
$Runtime = Join-Path $Work 'runtime'
$Models = Join-Path $Work 'models'
$State = Join-Path $Work 'state'
$Logs = Join-Path $Work 'logs'
$PidFile = Join-Path $State 'server.pid'
$MetaFile = Join-Path $State 'runtime.json'

$LlamaTag = 'b13077'
$LlamaAsset = 'llama-b13077-bin-win-cpu-x64.zip'
$LlamaSha256 = '19dacdc381efc6791e5100e12ffa7708591a4c2ef22fac3149d135e0e036df26'
$LlamaUrl = "https://github.com/ggml-org/llama.cpp/releases/download/$LlamaTag/$LlamaAsset"
$ServerExe = Join-Path $Runtime 'llama-server.exe'

$ModelFile = 'Qwen3-0.6B-Q8_0.gguf'
$ModelRepo = 'Qwen/Qwen3-0.6B-GGUF'
$ModelRevision = 'main'
$ModelSha256 = '9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031'
$ModelLicense = 'apache-2.0'
$ModelUrl = "https://huggingface.co/$ModelRepo/resolve/$ModelRevision/$ModelFile"
$ModelPath = Join-Path $Models $ModelFile

$HostName = '127.0.0.1'
$Port = 18181
$Context = 4096
$Logical = [Math]::Max(1, [int](Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors)
$Threads = [Math]::Max(2, [Math]::Min(8, [int][Math]::Floor($Logical / 2)))

function Ensure-Dirs {
    foreach ($dir in @($Runtime, $Models, $State, $Logs)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
}

function Write-Meta {
    $meta = [ordered]@{
        llamaTag = $LlamaTag
        llamaAsset = $LlamaAsset
        llamaSha256 = $LlamaSha256
        llamaUrl = $LlamaUrl
        modelFile = $ModelFile
        modelRepo = $ModelRepo
        modelRevision = $ModelRevision
        modelSha256 = $ModelSha256
        modelLicense = $ModelLicense
        modelUrl = $ModelUrl
        host = $HostName
        port = $Port
        context = $Context
        threads = $Threads
        recordedAt = (Get-Date).ToString('o')
    }
    ($meta | ConvertTo-Json) | Set-Content -LiteralPath $MetaFile -Encoding utf8
}

function Assert-Sha256([string]$Path, [string]$Expected) {
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) {
        throw "SHA256 mismatch for $Path expected $Expected actual $actual"
    }
    return $actual
}

function Get-File([string]$Url, [string]$Destination, [string]$Expected) {
    if ((Test-Path -LiteralPath $Destination) -and ((Get-Item -LiteralPath $Destination).Length -gt 0)) {
        try { return Assert-Sha256 $Destination $Expected } catch { Remove-Item -LiteralPath $Destination -Force }
    }
    $part = "$Destination.partial"
    if ((Test-Path -LiteralPath $part) -and ((Get-Item -LiteralPath $part).Length -eq 0)) {
        Remove-Item -LiteralPath $part -Force
    }
    $curl = Get-Command curl.exe -ErrorAction Stop
    & $curl.Source --fail --location --retry 5 --retry-all-errors --continue-at - --output $part $Url
    if ($LASTEXITCODE -ne 0) { throw "download failed for $Url exit $LASTEXITCODE" }
    $hash = Assert-Sha256 $part $Expected
    Move-Item -LiteralPath $part -Destination $Destination -Force
    return $hash
}

function Install-Runtime {
    Ensure-Dirs
    if (-not (Test-Path -LiteralPath $ServerExe)) {
        $zip = Join-Path $Runtime $LlamaAsset
        Get-File $LlamaUrl $zip $LlamaSha256 | Out-Null
        Expand-Archive -LiteralPath $zip -DestinationPath $Runtime -Force
        if (-not (Test-Path -LiteralPath $ServerExe)) {
            $found = Get-ChildItem -LiteralPath $Runtime -Filter 'llama-server.exe' -Recurse | Select-Object -First 1
            if (-not $found) { throw 'llama-server.exe was not found in the official CPU archive' }
            Copy-Item -LiteralPath $found.FullName -Destination $ServerExe -Force
            $dllDir = Split-Path -Parent $found.FullName
            Get-ChildItem -LiteralPath $dllDir -Filter '*.dll' | ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Runtime $_.Name) -Force
            }
        }
    }
    Get-File $ModelUrl $ModelPath $ModelSha256 | Out-Null
    Write-Meta
}

function Read-Pid {
    if (-not (Test-Path -LiteralPath $PidFile)) { return $null }
    $text = (Get-Content -LiteralPath $PidFile -Raw).Trim()
    if ($text -notmatch '^\d+$') { return $null }
    return [int]$text
}

function Get-ServerProcess {
    $id = Read-Pid
    if (-not $id) { return $null }
    $proc = Get-Process -Id $id -ErrorAction SilentlyContinue
    if (-not $proc) { return $null }
    if ($proc.ProcessName -notmatch 'llama-server') { return $null }
    $owned = Get-CimInstance Win32_Process -Filter "ProcessId=$id"
    $exe = [string]$owned.ExecutablePath
    if ([string]::IsNullOrWhiteSpace($exe)) { return $null }
    if (-not [string]::Equals([IO.Path]::GetFullPath($exe), [IO.Path]::GetFullPath($ServerExe), [StringComparison]::OrdinalIgnoreCase)) { return $null }
    return $proc
}

function Start-Server {
    Install-Runtime
    $existing = Get-ServerProcess
    if ($existing) {
        Write-Output "running pid=$($existing.Id) url=http://${HostName}:$Port/v1 model=$ModelFile"
        return
    }
    if (Test-Path -LiteralPath $PidFile) { Remove-Item -LiteralPath $PidFile -Force }
    $outLog = Join-Path $Logs 'server.out.log'
    $errLog = Join-Path $Logs 'server.err.log'
    $serverArgs = @(
        '-m', (Quote-WinArg $ModelPath),
        '--host', $HostName,
        '--port', "$Port",
        '-c', "$Context",
        '-t', "$Threads",
        '-tb', "$Threads",
        '--no-webui',
        '--cors-origins', 'http://127.0.0.1:58181,http://localhost:58181',
        '-a', (Quote-WinArg $ModelFile)
    ) -join ' '
    $proc = Start-Process -FilePath $ServerExe -ArgumentList $serverArgs -WorkingDirectory $Runtime `
        -WindowStyle Hidden -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    Set-Content -LiteralPath $PidFile -Value $proc.Id -Encoding ascii
    $deadline = (Get-Date).AddSeconds(90)
    do {
        Start-Sleep -Milliseconds 400
        try {
            $health = Invoke-WebRequest -Uri "http://${HostName}:$Port/health" -UseBasicParsing -TimeoutSec 2
            if ($health.StatusCode -eq 200) { break }
        } catch { }
        if ($proc.HasExited) { throw "llama-server exited with code $($proc.ExitCode). See $errLog" }
    } while ((Get-Date) -lt $deadline)
    if ((Get-Date) -ge $deadline) { throw 'llama-server did not become healthy within 90 seconds' }
    Write-Output "started pid=$($proc.Id) url=http://${HostName}:$Port/v1 model=$ModelFile threads=$Threads"
}

function Stop-Server {
    $proc = Get-ServerProcess
    if (-not $proc) {
        if (Test-Path -LiteralPath $PidFile) { Remove-Item -LiteralPath $PidFile -Force }
        Write-Output 'stopped'
        return
    }
    Stop-Process -Id $proc.Id -Force
    Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
    Write-Output "stopped pid=$($proc.Id)"
}

function Show-Status {
    $proc = Get-ServerProcess
    if ($proc) {
        Write-Output "running pid=$($proc.Id) url=http://${HostName}:$Port/v1 model=$ModelFile"
    } else {
        Write-Output 'stopped'
    }
}

function Quote-WinArg([string]$Value) {
    if ($null -eq $Value) { return '""' }
    $escaped = $Value.Replace('\', '\\').Replace('"', '\"')
    return '"' + $escaped + '"'
}
function Invoke-Verify {
    Start-Server | Out-Null
    $body = @{
        model = $ModelFile
        temperature = 0
        max_tokens = 80
        chat_template_kwargs = @{ enable_thinking = $false }
        messages = @(
            @{ role = 'system'; content = 'Return only JSON matching the schema. Use the supplied demo values and invent nothing else.' }
            @{ role = 'user'; content = 'Demo item: name=sample-lantern, count=3, ready=true. Reply in Chinese field text only for note.' }
        )
        response_format = @{
            type = 'json_schema'
            json_schema = @{
                name = 'demo_item'
                strict = $true
                schema = @{
                    type = 'object'
                    additionalProperties = $false
                    properties = @{
                        name = @{ type = 'string' }
                        count = @{ type = 'integer' }
                        ready = @{ type = 'boolean' }
                        note = @{ type = 'string' }
                    }
                    required = @('name', 'count', 'ready', 'note')
                }
            }
        }
    } | ConvertTo-Json -Depth 12
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $response = Invoke-WebRequest -Uri "http://${HostName}:$Port/v1/chat/completions" -Method Post `
        -ContentType 'application/json; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) `
        -UseBasicParsing -TimeoutSec 120
    $watch.Stop()
    $parsed = $response.Content | ConvertFrom-Json
    $text = [string]$parsed.choices[0].message.content
    $item = $text | ConvertFrom-Json
    if ($item.name -ne 'sample-lantern' -or [int]$item.count -ne 3 -or [bool]$item.ready -ne $true) {
        throw "structured demo response did not preserve the fake input: $text"
    }
    $summary = @{
        pid = (Read-Pid)
        url = "http://${HostName}:$Port/v1"
        model = $parsed.model
        elapsedMs = [int]$watch.ElapsedMilliseconds
        content = $text
    }
    $summary | ConvertTo-Json -Compress
}

switch ($Command) {
    'start' { Start-Server }
    'status' { Show-Status }
    'stop' { Stop-Server }
    'verify' { Invoke-Verify }
}


