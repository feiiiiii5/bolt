#Requires -Version 7.0
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

# Tests for the Bolt release package (ADR 0009: Bolt is one script, not a module).
# The package is what Create-Archive.ps1 zips and install.ps1 unpacks: bolt.ps1, its settings
# schema and the docs. It must not hold a PowerShell module.

BeforeAll {
    $script:ProjectRoot = Resolve-Path -Path (Split-Path -Path $PSScriptRoot -Parent)
    $script:ReleaseScripts = Join-Path -Path $script:ProjectRoot -ChildPath '.scripts' | Join-Path -ChildPath 'release'
    $script:Builder = Join-Path -Path $script:ReleaseScripts -ChildPath 'Build-ReleasePackage.ps1'
    $script:Stamper = Join-Path -Path $script:ReleaseScripts -ChildPath 'Set-ScriptVersion.ps1'
    $script:Workflow = Join-Path -Path $script:ProjectRoot -ChildPath '.github' | Join-Path -ChildPath 'workflows' | Join-Path -ChildPath 'release.yml'

    # State of the repository's own release/Bolt/bolt.ps1 before the build, to prove the build leaves it alone
    $script:RepoStray = Join-Path -Path $script:ProjectRoot -ChildPath 'release' | Join-Path -ChildPath 'Bolt' | Join-Path -ChildPath 'bolt.ps1'
    $script:RepoStrayBefore = if (Test-Path -Path $script:RepoStray) { (Get-Item -Path $script:RepoStray).LastWriteTimeUtc } else { $null }

    # One build for the file, into a hard-coded scratch folder under the temp directory
    $script:Scratch = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "bolt-relpkg-$(Get-Random)"
    New-Item -Path $script:Scratch -ItemType Directory -Force | Out-Null
    $script:BuildOutput = & pwsh -NoProfile -NonInteractive -File $script:Builder -Version '9.8.7' -OutputDirectory $script:Scratch 2>&1 | Out-String
    $script:BuildExit = $LASTEXITCODE
    $script:PackageDir = Join-Path -Path $script:Scratch -ChildPath 'Bolt'
}

AfterAll {
    if ($script:Scratch -like '*bolt-relpkg-*' -and (Test-Path -Path $script:Scratch)) {
        Remove-Item -Path $script:Scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe "Build-ReleasePackage.ps1" -Tag "Release" {
    It "exists" {
        Test-Path -Path $script:Builder | Should -BeTrue
    }

    It "builds the package and exits 0" {
        $script:BuildExit | Should -Be 0
        Test-Path -Path $script:PackageDir | Should -BeTrue
    }

    It "puts <_> in the package" -ForEach @(
        'bolt.ps1', 'bolt.settings.schema.json', 'bolt.settings.example.json', 'Download-Starter.ps1',
        'README.md', 'LICENSE', 'CHANGELOG.md', 'CONTRIBUTING.md', 'SECURITY.md', 'IMPLEMENTATION.md'
    ) {
        Test-Path -Path (Join-Path -Path $script:PackageDir -ChildPath $_) | Should -BeTrue
    }

    It "does not put a module or the module builder in the package" {
        Test-Path -Path $script:PackageDir | Should -BeTrue -Because 'a missing package would make this test pass for nothing'
        foreach ($name in 'Bolt.psm1', 'Bolt.psd1', 'New-BoltModule.ps1') {
            Test-Path -Path (Join-Path -Path $script:PackageDir -ChildPath $name) | Should -BeFalse -Because "$name is gone (ADR 0009)"
        }
    }

    It "packages the same bolt.ps1 as the repository" {
        $source = (Get-FileHash -Path (Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1') -Algorithm SHA256).Hash
        $copy = (Get-FileHash -Path (Join-Path -Path $script:PackageDir -ChildPath 'bolt.ps1') -Algorithm SHA256).Hash
        $copy | Should -Be $source
    }

    It "gives a package whose bolt.ps1 the stamper can stamp, and the stamped script reports the version" {
        $boltPath = Join-Path -Path $script:PackageDir -ChildPath 'bolt.ps1'
        & pwsh -NoProfile -NonInteractive -File $script:Stamper -Path $boltPath -Version '9.8.7' | Out-Null
        $LASTEXITCODE | Should -Be 0

        $shown = (& pwsh -NoProfile -NonInteractive -File $boltPath -ShowVersion 2>&1 | Out-String).Trim()
        $shown | Should -Be 'Bolt 9.8.7'
    }

    It "stays inside the output directory and leaves the repository alone" {
        Test-Path -Path $script:PackageDir | Should -BeTrue -Because 'a missing package would make this test pass for nothing'
        $after = if (Test-Path -Path $script:RepoStray) { (Get-Item -Path $script:RepoStray).LastWriteTimeUtc } else { $null }
        $after | Should -Be $script:RepoStrayBefore -Because 'the build writes only under -OutputDirectory'
    }

    It "fails with exit 1 and names the file when a source file is missing" {
        $src = Join-Path -Path $script:Scratch -ChildPath 'src-missing'
        $out = Join-Path -Path $script:Scratch -ChildPath 'out-missing'
        New-Item -Path $src -ItemType Directory -Force | Out-Null
        foreach ($name in (Get-ChildItem -Path $script:PackageDir -File -Force).Name) {
            Copy-Item -Path (Join-Path -Path $script:PackageDir -ChildPath $name) -Destination $src
        }
        Remove-Item -Path (Join-Path -Path $src -ChildPath 'LICENSE')
        Test-Path -Path (Join-Path -Path $src -ChildPath 'bolt.ps1') | Should -BeTrue -Because 'the scratch source must be a real copy'

        $text = & pwsh -NoProfile -NonInteractive -File $script:Builder -Version '9.8.7' -OutputDirectory $out -SourceRoot $src 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        ($text -replace '\s+', ' ') | Should -Match 'missing: LICENSE'
        Test-Path -Path (Join-Path -Path $out -ChildPath 'Bolt') | Should -BeFalse -Because 'a failed build leaves no partial package'
    }

    It "removes leftover files from an earlier build in the same output directory" {
        $out = Join-Path -Path $script:Scratch -ChildPath 'out-stale'
        $stale = Join-Path -Path $out -ChildPath 'Bolt'
        New-Item -Path $stale -ItemType Directory -Force | Out-Null
        Set-Content -Path (Join-Path -Path $stale -ChildPath 'Bolt.psm1') -Value 'stale'

        & pwsh -NoProfile -NonInteractive -File $script:Builder -Version '9.8.7' -OutputDirectory $out 2>&1 | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path -Path (Join-Path -Path $stale -ChildPath 'bolt.ps1') | Should -BeTrue -Because 'the new build must exist'
        Test-Path -Path (Join-Path -Path $stale -ChildPath 'Bolt.psm1') | Should -BeFalse -Because 'Create-Archive would zip a leftover file'
    }
}

Describe "release workflow packaging" -Tag "Release" {
    BeforeAll {
        $script:Yaml = Get-Content -Path $script:Workflow -Raw
    }

    It "builds the package with Build-ReleasePackage.ps1, then stamps, then archives" {
        $build = $script:Yaml.IndexOf('Build-ReleasePackage.ps1')
        $stamp = $script:Yaml.IndexOf('Set-ScriptVersion.ps1')
        $archive = $script:Yaml.IndexOf('Create-Archive.ps1')

        $build | Should -BeGreaterThan -1
        $stamp | Should -BeGreaterThan $build
        $archive | Should -BeGreaterThan $stamp
    }

    It "does not call the module release scripts" {
        foreach ($name in 'Build-ModulePackage', 'Generate-Manifest', 'Copy-AdditionalModuleFiles', 'New-BoltModule') {
            $script:Yaml | Should -Not -Match $name
        }
    }

    It "no longer ships the module scripts" {
        foreach ($name in 'New-BoltModule.ps1', '.scripts/release/Build-ModulePackage.ps1', '.scripts/release/Generate-Manifest.ps1', '.scripts/release/Copy-AdditionalModuleFiles.ps1') {
            Test-Path -Path (Join-Path -Path $script:ProjectRoot -ChildPath $name) | Should -BeFalse -Because "$name is removed (ADR 0009)"
        }
    }
}
