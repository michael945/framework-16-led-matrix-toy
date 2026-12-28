<#
.SYNOPSIS
    Builds the Release binary and packages the Windows 11 Inno Setup installer.
.EXAMPLE
    .\installer\build-installer.ps1
#>
[CmdletBinding()]
param(
    [switch]$SkipCargoBuild
)

$ErrorActionPreference = "Stop"

$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
Push-Location $RepoRoot
try {
    # Extract version from Cargo.toml
    $cargoToml = Get-Content (Join-Path $RepoRoot "Cargo.toml") -Raw
    if ($cargoToml -match '(?m)^version\s*=\s*"([^"]+)"') {
        $appVersion = $Matches[1]
    } else {
        throw "Could not determine version from Cargo.toml"
    }
    Write-Host "Building Framework 16 LED Matrix Controller v$appVersion..." -ForegroundColor Cyan

    if (-not $SkipCargoBuild) {
        cargo build --release
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build --release failed with exit code $LASTEXITCODE"
        }
    }

    $exePath = Join-Path $RepoRoot "target\release\framework-16-led-matrix.exe"
    if (-not (Test-Path $exePath)) {
        throw "Release executable not found at $exePath"
    }

    # Locate Inno Setup Compiler (ISCC.exe)
    $isccCandidates = @(
        (Get-Command "ISCC.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    ) | Where-Object { $_ -and (Test-Path $_) }

    $iscc = $isccCandidates | Select-Object -First 1
    if (-not $iscc) {
        throw "Inno Setup 6 (ISCC.exe) not found. Install it via: winget install JRSoftware.InnoSetup"
    }

    $issPath = Join-Path $RepoRoot "installer\framework-16-led-matrix.iss"
    Write-Host "Compiling installer with $iscc..." -ForegroundColor Cyan
    & $iscc "/DMyAppVersion=$appVersion" $issPath
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC.exe failed with exit code $LASTEXITCODE"
    }

    $installerPath = Join-Path $RepoRoot "target\installer\Framework16LedMatrix-Setup-$appVersion-x64.exe"
    Write-Host "Installer created successfully: $installerPath" -ForegroundColor Green
} finally {
    Pop-Location
}
