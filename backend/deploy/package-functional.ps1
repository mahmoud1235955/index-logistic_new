param(
    [Parameter(Mandatory = $true)][string]$Revision,
    [string]$WebRoot = 'build/functional-verification-web',
    [string]$Archive = 'build/index-functional-bundle.tar.gz'
)

$ErrorActionPreference = 'Stop'
$repository = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $repository
try {
    $site = (Resolve-Path $WebRoot).Path
    if (!(Test-Path (Join-Path $site 'index.html')) -or !(Test-Path (Join-Path $site 'main.dart.js'))) {
        throw 'The Flutter release directory is incomplete.'
    }
    if ((Test-Path $Archive) -or (Test-Path "$Archive.sha256")) { throw 'Archive destination already exists.' }
    $archivePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Archive)
    $pack = Join-Path $repository ('build/functional-package-' + [guid]::NewGuid().ToString('N'))
    if ($Revision -notmatch '^[0-9a-f]{40}$') { throw 'Supply the full source commit hash.' }
    New-Item -ItemType Directory -Path $pack | Out-Null
    $files = @(
        'backend/src', 'backend/prisma',
        'backend/.dockerignore', 'backend/Dockerfile', 'backend/package.json', 'backend/package-lock.json',
        'backend/prisma.config.ts', 'backend/tsconfig.json', 'backend/compose.functional.yaml',
        'backend/deploy/staging-nginx.conf', 'backend/deploy/seed-functional.cjs', 'backend/deploy/functional-stage.sh',
        'backend/deploy/verify-functional.cjs', 'backend/deploy/verify-functional-registration.cjs'
    )
    $sources = Join-Path $pack 'source.tar'
    git archive --format=tar --prefix=src/ "--output=$sources" $Revision -- @files
    if ($LASTEXITCODE -ne 0) { throw 'Unable to archive committed backend sources.' }
    tar.exe -xf $sources -C $pack
    if ($LASTEXITCODE -ne 0) { throw 'Unable to extract committed backend sources.' }
    foreach ($script in Get-ChildItem -LiteralPath (Join-Path $pack 'src') -Filter '*.sh' -Recurse -File) {
        if ([Array]::IndexOf([IO.File]::ReadAllBytes($script.FullName), [byte]13) -ge 0) {
            throw "Shell script contains carriage returns: $($script.Name)"
        }
    }
    [IO.File]::WriteAllText((Join-Path $pack 'source-revision.txt'), "$Revision`n")
    Copy-Item -LiteralPath $site -Destination (Join-Path $pack 'web') -Recurse
    tar.exe -czf $archivePath -C $pack source-revision.txt src web
    if ($LASTEXITCODE -ne 0) { throw 'Archive creation failed.' }
    $hash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText("$archivePath.sha256", "$hash  $([IO.Path]::GetFileName($archivePath))`n")
    Get-Content "$archivePath.sha256"
} finally {
    Pop-Location
}
