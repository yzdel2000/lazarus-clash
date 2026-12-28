#requires -Version 5.0
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$project = Join-Path $root 'src\lazarus-clash.lpi'
$version = '1.0.0'
$releaseName = "lazarus-clash-v$version-win64"
$buildDir = Join-Path $root 'build'
$exe = Join-Path $buildDir 'lazarus-clash.exe'
$unitDir = Join-Path $buildDir 'lib\win64-x86_64'
$releaseZip = Join-Path $buildDir "$releaseName.zip"

$lazbuild = $env:LAZBUILD
if (-not $lazbuild) {
    $candidates = @(
        'C:\lazarus\lazbuild.exe',
        (Join-Path $env:ProgramFiles 'Lazarus\lazbuild.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Lazarus\lazbuild.exe')
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c)) { $lazbuild = $c; break }
    }
}
if (-not $lazbuild) {
    throw 'lazbuild.exe not found. Install Lazarus or set the LAZBUILD environment variable.'
}

$lazDir = Split-Path -Parent $lazbuild
$stripCandidates = @(
    (Join-Path $lazDir 'fpc\3.2.2\bin\x86_64-win64\strip.exe')
)
$strip = $stripCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

if (Get-Process -Name 'lazarus-clash' -ErrorAction SilentlyContinue) {
    throw 'lazarus-clash.exe is currently running. Close it before building.'
}

foreach ($dir in @($buildDir, $unitDir)) {
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
}

Write-Host "Building $project ..."
& $lazbuild $project
if ($LASTEXITCODE -ne 0) {
    throw "lazbuild failed with exit code $LASTEXITCODE"
}

if ($strip) {
    Write-Host "Stripping debug symbols with $strip ..."
    & $strip --strip-all $exe
}

# Refresh runnable files beside the built executable.
Copy-Item (Join-Path $root 'README.md') (Join-Path $buildDir 'README.md') -Force
Copy-Item (Join-Path $root 'README.zh-CN.md') (Join-Path $buildDir 'README.zh-CN.md') -Force
$buildCore = Join-Path $buildDir 'core'
if (Test-Path $buildCore) {
    Remove-Item -Recurse -Force $buildCore
}
Copy-Item (Join-Path $root 'core') $buildCore -Recurse -Force

# Package the release zip under build\.
$stage = Join-Path $buildDir '.release-stage'
if (Test-Path $stage) {
    Remove-Item -Recurse -Force $stage
}
$stageRelease = Join-Path $stage $releaseName
New-Item -ItemType Directory -Force -Path $stageRelease | Out-Null
Copy-Item $exe (Join-Path $stageRelease 'lazarus-clash.exe')
Copy-Item (Join-Path $root 'README.md') (Join-Path $stageRelease 'README.md')
Copy-Item (Join-Path $root 'README.zh-CN.md') (Join-Path $stageRelease 'README.zh-CN.md')
Copy-Item $buildCore (Join-Path $stageRelease 'core') -Recurse
if (Test-Path $releaseZip) {
    Remove-Item -Force $releaseZip
}
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'
if (Test-Path $tar) {
    & $tar -a -c -f $releaseZip -C $stage $releaseName
    if ($LASTEXITCODE -ne 0) {
        throw "tar failed with exit code $LASTEXITCODE"
    }
} else {
    Compress-Archive -Path $stageRelease -DestinationPath $releaseZip -Force
}
if (-not (Test-Path $releaseZip)) {
    throw "Failed to create release archive: $releaseZip"
}
Remove-Item -Recurse -Force $stage

$size = [math]::Round((Get-Item $exe).Length / 1MB, 2)
$zipSize = [math]::Round((Get-Item $releaseZip).Length / 1MB, 2)
Write-Host "Built: $exe ($size MB)"
Write-Host "Release: $releaseZip ($zipSize MB)"
