# ==============================================================================
# Bolt installer: puts bolt.ps1 from the latest stable release in this directory
# ==============================================================================
#   irm https://bolt.motowilliams.com | iex
#
# It asks whether to also save bolt.settings.schema.json (yes unless you say n), and,
# if there is no .build directory, whether to create one with a sample task (no unless
# you say y). Not answering, or having no terminal, takes those defaults, so it also
# works from CI and from `curl ... | sh` (install.sh runs it through pwsh). To pick an older
# release, or to get the whole release package, download it from GitHub Releases.
#
# CODING STANDARD EXCEPTION - REMOTE EXECUTION
# ------------------------------------------------------------------------------
# `irm ... | iex` runs this text in the caller's own session, so the script:
#   - never calls `exit`, which would close the caller's terminal
#   - declares no param block and no [CmdletBinding()]
#   - does not change $ErrorActionPreference, which would leak into the session
#   - uses ASCII only: `iwr ... | iex` converts the response with ToString(), which
#     turns every other character into '?'
# Failures use `throw`, which stops the script and, under `pwsh -Command`, makes
# the process exit non-zero. Write-Error would not stop it, so a failed checksum
# would still go on to extract the archive.
# ==============================================================================

$ProjectUri = "https://api.github.com/repos/motowilliams/bolt"

function Write-Banner {
    param (
        [string] $Message,
        [ConsoleColor] $Color = "Cyan",
        [int] $Width = 80
    )

    Write-Host ("=" * $Width) -ForegroundColor Gray
    Write-Host $Message -ForegroundColor $Color
    Write-Host ("=" * $Width) -ForegroundColor Gray
}

# Refuse early, before downloading anything
$boltPath = Join-Path -Path $PWD -ChildPath "bolt.ps1"

if (Test-Path -Path $boltPath) {
    throw "'$boltPath' already exists. Remove it or run this script from a different directory."
}

# GitHub's "latest" is the newest release that is neither a draft nor a prerelease
Write-Host "Finding the latest Bolt release..." -ForegroundColor Cyan

try {
    $release = Invoke-RestMethod -Uri "$ProjectUri/releases/latest" -ErrorAction Stop
} catch {
    throw "Failed to fetch the latest release from GitHub ($ProjectUri/releases/latest): $_"
}

if (-not $release) {
    throw "No releases found at $ProjectUri/releases/latest"
}

$updatedDate = [DateTime]::Parse($release.updated_at).ToString("yyyy-MM-dd")
Write-Host "Installing $($release.name) (Updated: $updatedDate)" -ForegroundColor Green

# Find the zip and its checksum
$zipAsset = $release.assets | Where-Object -FilterScript { $_.name -like "*.zip" } | Select-Object -First 1
$shaAsset = $release.assets | Where-Object -FilterScript { $_.name -like "*.zip.sha256" } | Select-Object -First 1

if (-not $zipAsset) {
    throw "No zip file found in the assets of release $($release.name)"
}
if (-not $shaAsset) {
    throw "No SHA256 checksum file found in the assets of release $($release.name). Cannot proceed without validation."
}

$tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "bolt-download-$([Guid]::NewGuid())"
New-Item -Path $tempDir -ItemType Directory -Force | Out-Null

try {
    $zipPath = Join-Path -Path $tempDir -ChildPath $zipAsset.name
    Write-Host "`nDownloading $($zipAsset.name)..." -ForegroundColor Cyan
    try {
        Invoke-WebRequest -Uri $zipAsset.browser_download_url -OutFile $zipPath -ErrorAction Stop
    } catch {
        throw "Failed to download $($zipAsset.name): $_"
    }

    $shaPath = Join-Path -Path $tempDir -ChildPath $shaAsset.name
    Write-Host "Downloading $($shaAsset.name)..." -ForegroundColor Cyan
    try {
        Invoke-WebRequest -Uri $shaAsset.browser_download_url -OutFile $shaPath -ErrorAction Stop
    } catch {
        throw "Failed to download $($shaAsset.name): $_"
    }

    Write-Host "`nValidating SHA256 checksum..." -ForegroundColor Cyan
    $actualHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
    $expectedHash = ((Get-Content -Path $shaPath -Raw) -split "\s+")[0].Trim()

    if ($actualHash -ne $expectedHash) {
        throw "SHA256 checksum validation failed!`nExpected: $expectedHash`nActual:   $actualHash"
    }

    Write-Banner -Color Green "OK SHA256 checksum validated"

    # Unpack in the temp directory and take only bolt.ps1: it runs on its own
    Write-Host "`nExtracting bolt.ps1..." -ForegroundColor Cyan
    $unpackPath = Join-Path -Path $tempDir -ChildPath "unpacked"
    try {
        Expand-Archive -Path $zipPath -DestinationPath $unpackPath -ErrorAction Stop
    } catch {
        throw "Failed to extract the archive: $_"
    }

    $boltSource = Get-ChildItem -Path $unpackPath -Filter "bolt.ps1" -Recurse -File | Select-Object -First 1
    if (-not $boltSource) {
        throw "bolt.ps1 was not found in $($zipAsset.name)"
    }
    Copy-Item -Path $boltSource.FullName -Destination $boltPath -ErrorAction Stop

    # bolt.ps1 checks bolt.settings.json against this schema only when the schema is next
    # to it, and editors use it for hints. Older releases do not ship one, and a file already
    # here is left alone. Only an answer of n or no skips it: an empty answer, or no terminal
    # to ask on (for example in CI), installs it.
    $schemaPath = Join-Path -Path $PWD -ChildPath "bolt.settings.schema.json"
    $schemaSource = Get-ChildItem -Path $unpackPath -Filter "bolt.settings.schema.json" -Recurse -File | Select-Object -First 1
    if ($schemaSource -and -not (Test-Path -Path $schemaPath)) {
        try {
            $schemaAnswer = Read-Host -Prompt "`nAlso save bolt.settings.schema.json here? Bolt uses it to check bolt.settings.json, and editors use it for hints. (Y/n)"
        } catch {
            $schemaAnswer = ""
        }

        if ("$schemaAnswer".Trim() -match "^(n|no)$") {
            Write-Host "Skipped the schema. Without it, Bolt does not check bolt.settings.json." -ForegroundColor Gray
        } else {
            Copy-Item -Path $schemaSource.FullName -Destination $schemaPath -ErrorAction Stop
        }
    }

    Write-Banner -Color Green "OK Installed bolt.ps1 ($($release.name)) to: $boltPath"

    # bolt.ps1 registers its task-name completer when it runs, in the caller's session.
    # Running it once here turns Tab completion on without a restart. This is best effort.
    try {
        & $boltPath -ListTasks *> $null
    } catch {
        Write-Verbose "Could not enable tab completion: $_"
    }

    # Offer a starter task directory. Skip the question when .build exists, and treat
    # no answer (or no terminal to ask on) as no.
    $buildPath = Join-Path -Path $PWD -ChildPath ".build"
    $createdTask = $false
    if (Test-Path -Path $buildPath) {
        Write-Host "`nFound .build; leaving it as it is." -ForegroundColor Cyan
    } else {
        try {
            $answer = Read-Host -Prompt "`nThere is no .build directory here. Create one with a sample 'build' task? (y/N)"
        } catch {
            $answer = ""
        }

        if ("$answer".Trim() -match "^(y|yes)$") {
            & $boltPath -NewTask build
            $createdTask = $true
        } else {
            Write-Host "Skipped. Run '.\bolt.ps1 -NewTask build' whenever you want a task." -ForegroundColor Gray
        }
    }

    # -NewTask prints its own next steps
    if (-not $createdTask) {
        Write-Host "`nNext steps:" -ForegroundColor Cyan
        Write-Host "  .\bolt.ps1 -ListTasks    List your tasks" -ForegroundColor White
        Write-Host ""
    }
} finally {
    if (Test-Path -Path $tempDir) {
        try {
            Remove-Item -Path $tempDir -Recurse -Force -ErrorAction Stop
        } catch {
            Write-Host "`nWARNING: Could not remove the temporary directory: $tempDir" -ForegroundColor Yellow
        }
    }
}
