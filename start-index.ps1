$ErrorActionPreference = 'Stop'

$backend = Join-Path $PSScriptRoot 'backend'
$api = 'http://127.0.0.1:3000/api/v1'
$flutter = Join-Path $PSScriptRoot 'build/flutter-sdk/bin/flutter.bat'
if (-not (Test-Path -LiteralPath $flutter -PathType Leaf)) {
    $flutter = (Get-Command flutter.bat -ErrorAction Stop).Source
}
$docker = (Get-Command docker.exe).Source
$node = (Get-Command node.exe).Source

function Get-Health([string]$Endpoint) {
    try {
        Invoke-RestMethod -Uri "$api/health/$Endpoint" -TimeoutSec 3
    } catch {
        return $null
    }
}

if (-not (Test-Path -LiteralPath (Join-Path $backend '.env') -PathType Leaf)) {
    throw 'The existing backend/.env is required.'
}

$dockerRunning = $false
try {
    & $docker info --format '{{.ServerVersion}}' 2>$null | Out-Null
    $dockerRunning = $LASTEXITCODE -eq 0
} catch {
    # Windows PowerShell can surface a failed native probe as an exception.
}
if (-not $dockerRunning) {
    & $docker desktop start --timeout 120
    if ($LASTEXITCODE -ne 0) { throw 'Docker Desktop could not start. Check its status and Docker access.' }
}

$apiProcess = $null
$logDirectory = Join-Path $PSScriptRoot 'build/index-startup'
Push-Location $backend
try {
    & $docker compose start --wait --wait-timeout 90 db mail
    if ($LASTEXITCODE -ne 0) { throw 'The existing PostgreSQL and Mailpit containers did not become healthy.' }

    if ((Get-Health 'live').status -ne 'ok') {
        & npm.cmd run build
        if ($LASTEXITCODE -ne 0) { throw 'The backend build failed.' }

        New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
        $apiProcess = Start-Process -FilePath $node -ArgumentList 'dist/main.js' `
            -WorkingDirectory $backend -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput (Join-Path $logDirectory 'backend.log') `
            -RedirectStandardError (Join-Path $logDirectory 'backend-error.log')
    }
} finally {
    Pop-Location
}

$deadline = (Get-Date).AddSeconds(60)
do {
    $health = Get-Health 'ready'
    if ($health.status -eq 'ready' -and $health.database -eq 'up') { break }
    if ($apiProcess -and $apiProcess.HasExited) {
        throw "NestJS exited during startup. Check logs in $logDirectory."
    }
    Start-Sleep -Seconds 1
} while ((Get-Date) -lt $deadline)
if ($health.status -ne 'ready' -or $health.database -ne 'up') {
    throw "The API did not become ready at $api/health/ready. Check the running backend and database configuration."
}

Write-Host "API ready at $api/health/ready"
Push-Location $PSScriptRoot
try {
    & $flutter run -d edge --no-pub --web-hostname=127.0.0.1 --web-port=8765 "--dart-define=INDEX_API_URL=$api/"
    if ($LASTEXITCODE -ne 0) { throw 'Flutter Web launch failed.' }
} finally {
    Pop-Location
}
