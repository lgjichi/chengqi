# Builds the ChengQi MoonBit core, tests it, and refreshes the browser bundle.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$moonHome = Join-Path $env:LOCALAPPDATA "Programs\moonbit"
$moonExe = Join-Path $moonHome "bin\moon.exe"
if (Test-Path -LiteralPath $moonExe) {
  $env:MOON_HOME = $moonHome
  $env:PATH = (Join-Path $moonHome "bin") + ";" + $env:PATH
}
moon check --target js
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
moon test --target js
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
moon build --target js
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$bundle = Join-Path $root "_build\js\debug\build\src\jsapi\jsapi.js"
$destDir = Join-Path $root "web\vendor"
New-Item -ItemType Directory -Force -Path $destDir | Out-Null
Copy-Item -LiteralPath $bundle -Destination (Join-Path $destDir "chengqi.js") -Force
Write-Output "browser bundle: web/vendor/chengqi.js"
