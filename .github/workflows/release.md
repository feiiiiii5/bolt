# Release Workflow Documentation

This document explains the Release workflow for Bolt, a PowerShell build orchestration system.

## Overview

The Release pipeline publishes Bolt to GitHub releases. Bolt is one script (ADR 0009), so the release package holds `bolt.ps1`, its settings schema and the documentation files. The pipeline copies those files, stamps the version into `bolt.ps1`, and creates release assets with checksums.

The workflow has one job, `Build and Publish Release`. It also uploads the `release/` folder as the build artifact `bolt-release-{version}` (kept 30 days) even when a step fails.

## Triggers

The release workflow runs automatically on:

- **Git tag pushes** matching `v*` pattern (e.g., `v0.1.0`, `v1.0.0-beta`)
- **Manual dispatch** - Can be triggered manually via GitHub Actions UI (`workflow_dispatch`)

### Version Format

**Production Releases**: `v1.0.0`, `v2.1.3`, etc.
- Stable, fully tested releases
- No pre-release suffix
- Recommended for production use

**Pre-Releases**: `v1.0.0-beta`, `v2.0.0-rc1`, etc.
- Early access to new features
- Include pre-release suffix (`-beta`, `-rc1`, `-alpha`)
- Automatically marked as pre-release in GitHub

## Platform Strategy

The workflow runs on **Ubuntu (Linux)** only for consistent release builds:

- **Platform**: `ubuntu-latest`
- **PowerShell**: 7.0+ required
- **Permissions**: `contents: write` (required for creating GitHub releases)

## Workflow Steps

### 1. Setup and Preparation

#### Checkout Code
```yaml
- uses: actions/checkout@v4
  with:
    fetch-depth: 0  # Full history for changelog
```
Retrieves the repository code with complete git history for changelog extraction.

#### PowerShell Version Check
```powershell
Write-Host "PowerShell Version: $($PSVersionTable.PSVersion)"
Write-Host "OS: $($PSVersionTable.OS)"
```
Displays environment information. Bolt requires PowerShell 7.0+.

### 2. Version Extraction

The workflow extracts the version from the git tag:

```powershell
# Tag: v1.0.0-beta
$fullVersion = "1.0.0-beta"         # For release tag and changelog
```

**Version Variables**:
- `VERSION` - Full version with pre-release suffix (e.g., `1.0.0-beta`)
- `MANIFEST_VERSION` - Version without suffix (e.g., `1.0.0`). `Extract-Version.ps1` still writes it, but the workflow no longer uses it. Removing it is part of the follow-up in issue 190.

### 3. Changelog Validation

```powershell
$changelogContent = Get-Content -Path "CHANGELOG.md" -Raw
if ($changelogContent -match "## \[$version\]") {
  Write-Host "✓ Found changelog entry for version $version"
} else {
  Write-Error "❌ No changelog entry found for version $version"
  exit 1
}
```

Ensures the CHANGELOG.md has an entry for the version being released. This prevents accidental releases without documentation.

**Required Format**:
```markdown
## [0.1.0] - 2025-12-16

### Added
- Feature description
```

### 4. Release Package Building

```powershell
& .scripts/release/Build-ReleasePackage.ps1 -Version $VERSION
```

Copies these files into `release/Bolt/`:
- `bolt.ps1` (the orchestration script)
- `bolt.settings.schema.json` and `bolt.settings.example.json`
- `Download-Starter.ps1` (downloads a starter package from a release)
- `README.md`, `LICENSE`, `CHANGELOG.md`, `CONTRIBUTING.md`, `SECURITY.md` and `IMPLEMENTATION.md`

The step fails if any of these files is missing. The package holds no module: there is no `Bolt.psm1`, `Bolt.psd1` or `New-BoltModule.ps1`.

**Note**: Starter packages (e.g., `packages/.build-bicep`) are **excluded** from this package. They get their own archives in step 7.

### 5. Version Stamping

```powershell
& .scripts/release/Set-ScriptVersion.ps1 -Version $VERSION
```

Replaces the placeholder line `$script:BoltVersion = '0.0.0-dev'` in the staged `release/Bolt/bolt.ps1` with the release version, so `bolt.ps1 -ShowVersion` reports it. The source in git keeps the placeholder.

The version comes from the tag name and is written into script source, so only a plain semantic version (`1.2.3`, `1.2.3-beta.1`) is accepted. The step fails, leaving the file unchanged, on any other version, a missing file, or a file without exactly one placeholder line.

### 6. Release Archive Creation

```powershell
Compress-Archive -Path $moduleDir -DestinationPath $zipPath -Force
```

Creates `Bolt-{version}.zip` from the `release/Bolt/` folder.

**Checksum Generation**:
```powershell
$hash = Get-FileHash -Path $zipPath -Algorithm SHA256
"$($hash.Hash)  $zipName" | Out-File -FilePath $checksumFile
```

Creates `Bolt-{version}.zip.sha256` for verification.

### 7. Starter Package Archive Creation

```powershell
& .scripts/release/Build-PackageArchives.ps1 `
  -Version "${{ steps.version.outputs.VERSION }}"
```

Discovers and builds archives for all starter packages following the convention:

**Convention**: Each `packages/.build-*` directory can include a `Create-Release.ps1` script that:
- Accepts `-Version` and `-OutputDirectory` parameters
- Creates a zip archive: `bolt-starter-{name}-{version}.zip`
- Generates SHA256 checksum
- Exits with 0 on success, 1 on failure

**Discovery Process**:
1. Scans `packages/` directory for `.build-*` subdirectories
2. Checks each for `Create-Release.ps1` script
3. Executes scripts in sequence with the same version as Bolt
4. Stops on first failure (one error stops all)

**Package Naming**: `bolt-starter-{toolchain}-{version}.zip`
- Example: `bolt-starter-bicep-0.1.0.zip`

**Current Packages**:
- `bolt-starter-bicep-{version}.zip` - Bicep IaC tasks (format, lint, build)

### 8. Release Notes Extraction

```powershell
$pattern = "(?s)## \[$version\].*?(?=## \[|\z)"
if ($changelogContent -match $pattern) {
  $releaseNotes = $Matches[0]
}
```

Extracts the relevant section from CHANGELOG.md for this version.

**Fallback**: If extraction fails, links to full CHANGELOG.md.

### 9. GitHub Release Creation

```yaml
- uses: softprops/action-gh-release@v2
  with:
    body_path: release-notes.md
    files: |
      release/Bolt-${{ steps.version.outputs.VERSION }}.zip
      release/Bolt-${{ steps.version.outputs.VERSION }}.zip.sha256
      release/bolt-starter-*.zip
      release/bolt-starter-*.zip.sha256
    draft: false
    prerelease: ${{ contains(steps.version.outputs.VERSION, '-') }}
```

Creates the GitHub release with:
- Release notes from CHANGELOG.md
- The `Bolt-{version}.zip` file and its checksum
- Starter package zips and checksums (if any exist)
- Pre-release flag based on version format

**Pre-release Detection**: Versions containing `-` are marked as pre-releases.

## Release Assets

Each release includes:

| Asset | Description |
|-------|-------------|
| `Bolt-{version}.zip` | Release package: `bolt.ps1`, the settings files and the documentation files |
| `Bolt-{version}.zip.sha256` | SHA256 checksum for verification |
| `bolt-starter-{name}-{version}.zip` | Starter package for specific toolchain (e.g., bicep) |
| `bolt-starter-{name}-{version}.zip.sha256` | SHA256 checksum for starter package |

**Release Package Contents**:
- Core file: `bolt.ps1`
- Documentation: README, LICENSE, CHANGELOG, CONTRIBUTING, SECURITY, IMPLEMENTATION
- Config files: `bolt.settings.schema.json`, `bolt.settings.example.json`
- Utility Scripts: `Download-Starter.ps1`

**Starter Package Contents** (e.g., `bolt-starter-bicep-{version}.zip`):
- Task scripts: `Invoke-*.ps1` files for the specific toolchain
- Package README (if present)

**Note**: The release package excludes starter packages.

## Exit Codes

- **0** - Success (release created successfully)
- **1** - Failure (validation failed, build failed, or release creation failed)

## Local Testing

Test the release build process locally before creating a release:

### 1. Test Package Building

```powershell
pwsh -File .scripts/release/Build-ReleasePackage.ps1 `
  -Version "0.1.0" `
  -OutputDirectory "./test-release"
```

Creates `./test-release/Bolt/` with `bolt.ps1`, the settings files and the documentation files. `tests/ReleasePackage.Tests.ps1` runs the same script into a scratch folder.

### 2. Test Starter Package Archives

```powershell
pwsh -File .scripts/release/Build-PackageArchives.ps1 `
  -Version "0.1.0" `
  -OutputDirectory "./test-release"
```

Verifies starter package archives are created with correct naming and checksums.

**Verify Package Contents**:
```powershell
# List contents of created package
unzip -l ./test-release/bolt-starter-bicep-0.1.0.zip

# Verify checksum
$hash = Get-FileHash -Path "./test-release/bolt-starter-bicep-0.1.0.zip" -Algorithm SHA256
Get-Content "./test-release/bolt-starter-bicep-0.1.0.zip.sha256"
```

### 3. Test Version Stamping

```powershell
Copy-Item bolt.ps1 ./test-release/bolt-stamp-test.ps1
& .scripts/release/Set-ScriptVersion.ps1 -Path ./test-release/bolt-stamp-test.ps1 -Version "0.1.0"
pwsh -File ./test-release/bolt-stamp-test.ps1 -ShowVersion   # Bolt 0.1.0
```

Verifies the stamper replaces the placeholder and that the stamped script reports the version.

## Performance

Typical release workflow runtime:

| Step | Duration |
|------|----------|
| Setup | ~10s |
| Release Package Building | not measured |
| Archive Creation | ~2s |
| Starter Package Archives | ~5s |
| Release Publishing | ~10s |
| **Total** | **~40s** (measured before 0.18.0, not re-measured) |

## Troubleshooting

### Changelog Validation Fails

**Error**: `No changelog entry found for version X.Y.Z`

**Solution**: Add entry to CHANGELOG.md:
```markdown
## [X.Y.Z] - 2025-12-16

### Added
- Your changes here
```

Commit and push, then re-tag.

### Duplicate Release

**Error**: Release already exists for this tag

**Solution**:
1. Delete the existing release and tag from GitHub
2. Delete local tag: `git tag -d vX.Y.Z`
3. Re-create and push: `git tag vX.Y.Z && git push origin vX.Y.Z`

## Security

### Permissions

The workflow requires `contents: write` permission to create releases. This is granted via:

```yaml
permissions:
  contents: write
```

This permission is **scoped to the workflow** and cannot be used to modify code or workflows.

### Checksum Verification

Users should verify checksums before installing:

```powershell
# Download both .zip and .sha256 files
$hash = Get-FileHash -Path "Bolt-0.1.0.zip" -Algorithm SHA256
$expected = Get-Content "Bolt-0.1.0.zip.sha256" | Select-String -Pattern "^[A-F0-9]+" | ForEach-Object { $_.Matches.Value }

if ($hash.Hash -eq $expected) {
  Write-Host "✓ Checksum verified" -ForegroundColor Green
} else {
  Write-Error "✗ Checksum mismatch!"
}
```

### Package Integrity

The release workflow:
- ✅ Validates changelog entries before releasing
- ✅ Generates SHA256 checksums for verification
- ✅ Packages starter toolchains separately from the release package
- ✅ Uses official GitHub Actions (no third-party code execution)

## Maintenance

### Updating Dependencies

The workflow uses these external actions:
- `actions/checkout@v4` - Repository checkout
- `actions/upload-artifact@v4` - Artifact uploading
- `softprops/action-gh-release@v2` - Release creation

**Update process**:
1. Check for new versions in GitHub Actions marketplace
2. Update version tags in `.github/workflows/release.yml`
3. Test with a pre-release tag
4. Update this documentation if behavior changes

### Adding New Starter Packages

To add a new starter package (e.g., for TypeScript, Python, Docker):

1. **Create package directory**: `packages/.build-{toolchain}/`
2. **Add task scripts**: Follow `Invoke-*.ps1` naming convention
3. **Create release script**: `packages/.build-{toolchain}/Create-Release.ps1`
   ```powershell
   #Requires -Version 7.0
   [CmdletBinding()]
   param(
       [Parameter(Mandatory = $true)]
       [string]$Version,
       [string]$OutputDirectory = "release"
   )
   
   # Package-specific logic to create archive
   # Must exit 0 on success, 1 on failure
   ```
4. **Test locally**:
   ```powershell
   pwsh -File packages/.build-{toolchain}/Create-Release.ps1 -Version "0.1.0"
   ```
5. **Verify in release workflow**: Package will be automatically discovered and built

**Convention Requirements**:
- Script must accept `-Version` and `-OutputDirectory` parameters
- Archive naming: `bolt-starter-{toolchain}-{version}.zip`
- Generate SHA256 checksum with `.sha256` extension
- Exit with 0 on success, 1 on failure (one error stops all)

### Adding New Assets

To include additional files in releases:

1. **Modify documentation bundling**:
   ```powershell
   # In .github/workflows/release.yml
   $docFiles = @(
     "README.md",
     "YOUR_NEW_FILE.md"  # Add here
   )
   ```

2. **Update documentation** (this file) with new asset information

3. **Test locally** before pushing changes

### Changing Package Structure

If the release package changes:

1. Update `.scripts/release/Build-ReleasePackage.ps1`
2. Update `tests/ReleasePackage.Tests.ps1`
3. Update the workflow if needed
4. Update this documentation

## Creating a Release

For maintainers creating a new release:

### 1. Update CHANGELOG.md

Add version entry with release date:

```markdown
## [0.2.0] - 2025-12-20

### Added
- New feature description

### Changed
- Change description

### Fixed
- Bug fix description
```

Add version comparison link at bottom:

```markdown
[0.2.0]: https://github.com/motowilliams/bolt/compare/v0.1.0...v0.2.0
```

### 2. Commit Changes

```powershell
git add CHANGELOG.md
git commit -m "chore: Prepare v0.2.0 release"
git push origin main
```

### 3. Create and Push Tag

```powershell
# Production release
git tag v0.2.0
git push origin v0.2.0

# Pre-release
git tag v0.2.0-beta
git push origin v0.2.0-beta
```

### 4. Verify Release

1. Check GitHub Actions workflow completes successfully
2. Verify release appears on [Releases page](https://github.com/motowilliams/bolt/releases)
3. Download and verify checksum
4. Run `bolt.ps1 -ShowVersion` from the downloaded zip

## Related Documentation

- [CI Workflow Documentation](.github/workflows/ci.md) - Continuous integration process
- [CONTRIBUTING.md](../../CONTRIBUTING.md) - Contribution guidelines
- [CHANGELOG.md](../../CHANGELOG.md) - Version history
- [README.md](../../README.md) - Project overview and installation

## Workflow File

See [`.github/workflows/release.yml`](release.yml) for the complete workflow configuration.

---

**Last Updated**: 2025-12-16

**Maintained By**: Bolt project maintainers

**Questions?**: Open an issue on [GitHub](https://github.com/motowilliams/bolt/issues)
