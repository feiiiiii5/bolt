#Requires -Version 7.0

<#
.SYNOPSIS
    Builds the Bolt release package
.DESCRIPTION
    Copies bolt.ps1, its settings schema and example, Download-Starter.ps1 and the
    documentation files into <OutputDirectory>/Bolt. The release workflow then stamps the
    version into the copy of bolt.ps1 (Set-ScriptVersion.ps1) and zips the folder
    (Create-Archive.ps1). Bolt is one script (ADR 0009), so the package holds no module.
    Fails before it writes anything if a file is missing, so a release never ships without
    one. It replaces a Bolt folder left by an earlier build.
.PARAMETER Version
    The version being released (e.g., 0.18.0, 1.0.0-beta). Used in messages only: the
    stamp step writes it into bolt.ps1.
.PARAMETER OutputDirectory
    Where the Bolt folder goes. Defaults to "release" in the current directory.
.PARAMETER SourceRoot
    The repository root to copy from. Defaults to the root that holds this script.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [string]$OutputDirectory = "release",

    [string]$SourceRoot = (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent)
)

$ErrorActionPreference = 'Stop'

$packageDir = Join-Path -Path $OutputDirectory -ChildPath "Bolt"

Write-Host "Building Bolt release package (version: $Version)..." -ForegroundColor Cyan

$files = @(
    "bolt.ps1",
    "bolt.settings.schema.json",
    "bolt.settings.example.json",
    "Download-Starter.ps1",
    "README.md",
    "LICENSE",
    "CHANGELOG.md",
    "CONTRIBUTING.md",
    "SECURITY.md",
    "IMPLEMENTATION.md"
)

# Check every source file first, so a failed build leaves no partial package
$missing = @($files | Where-Object { -not (Test-Path -Path (Join-Path -Path $SourceRoot -ChildPath $_) -PathType Leaf) })
if ($missing.Count -gt 0) {
    Write-Error "Release package is missing: $($missing -join ', ')"
    exit 1
}

# Remove a package folder left by an earlier build, so Create-Archive cannot zip a stale file.
# Guard: delete only a folder named Bolt that does not hold the source files.
if (Test-Path -Path $packageDir) {
    $resolvedPackage = (Resolve-Path -Path $packageDir).Path
    $resolvedSource = (Resolve-Path -Path $SourceRoot).Path
    $sourceInside = $resolvedSource.TrimEnd('\', '/') -eq $resolvedPackage.TrimEnd('\', '/') -or
        $resolvedSource.StartsWith($resolvedPackage.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar)
    if ((Split-Path -Path $resolvedPackage -Leaf) -ne 'Bolt' -or $sourceInside) {
        Write-Error "Refusing to remove '$resolvedPackage': it is not a separate folder named Bolt."
        exit 1
    }
    Write-Host "  Removing the earlier package at $resolvedPackage" -ForegroundColor Gray
    Remove-Item -Path $resolvedPackage -Recurse -Force
}

New-Item -Path $packageDir -ItemType Directory -Force | Out-Null

foreach ($file in $files) {
    Copy-Item -Path (Join-Path -Path $SourceRoot -ChildPath $file) -Destination $packageDir -Force
    Write-Host "  Copied: $file" -ForegroundColor Gray
}

Write-Host "Release package created at $packageDir" -ForegroundColor Green
exit 0
