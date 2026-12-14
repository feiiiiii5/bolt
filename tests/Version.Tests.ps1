#Requires -Version 7.0

# Tests for the script version: `bolt.ps1 -ShowVersion` and the release step that stamps the
# tag's version into the packaged bolt.ps1 (.scripts/release/Set-ScriptVersion.ps1).
# The source in git carries a placeholder; only the staged release copy is stamped.

BeforeAll {
    $script:ProjectRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:BoltScript = Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1'
    $script:Stamper = Join-Path -Path $script:ProjectRoot -ChildPath '.scripts' | Join-Path -ChildPath 'release' | Join-Path -ChildPath 'Set-ScriptVersion.ps1'
    $script:Workflow = Join-Path -Path $script:ProjectRoot -ChildPath '.github' | Join-Path -ChildPath 'workflows' | Join-Path -ChildPath 'release.yml'
    $script:TempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "BoltVersionTests_$(Get-Random)"
    New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null

    function New-StagedBolt {
        # A throwaway copy of bolt.ps1, like the one the release build stages
        $path = Join-Path -Path $script:TempRoot -ChildPath "bolt_$(Get-Random).ps1"
        Copy-Item -Path $script:BoltScript -Destination $path
        $path
    }

    function Invoke-Stamper {
        param([string] $Path, [string] $Version)
        $output = & pwsh -NoProfile -File $script:Stamper -Path $Path -Version $Version 2>&1 | Out-String
        [PSCustomObject]@{ ExitCode = $LASTEXITCODE; Output = $output }
    }
}

AfterAll {
    if (Test-Path -Path $script:TempRoot) {
        Remove-Item -Path $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe "bolt.ps1 -ShowVersion" -Tag "Core", "Version" {
    It "prints the placeholder version from a checkout and exits 0" {
        $output = & pwsh -NoProfile -File $script:BoltScript -ShowVersion 2>&1 | Out-String

        $LASTEXITCODE | Should -Be 0
        $output.Trim() | Should -Be 'Bolt 0.0.0-dev'
    }

    It "has exactly one version placeholder line, for the release step to replace" {
        $lines = @(Get-Content -Path $script:BoltScript | Where-Object { $_ -match "^\`$script:BoltVersion = '[^']*'$" })

        $lines.Count | Should -Be 1
        $lines[0] | Should -Be "`$script:BoltVersion = '0.0.0-dev'"
    }

    It "is not an alias or prefix that would capture a task's own -Version argument" {
        $command = Get-Command -Name $script:BoltScript
        $command.Parameters.Keys | Should -Not -Contain 'Version'
        $command.Parameters.Keys | Should -Contain 'ShowVersion'
    }
}

Describe "Set-ScriptVersion.ps1" -Tag "Release", "Version" {
    It "exists" {
        $script:Stamper | Should -Exist
    }

    It "stamps the version, and the stamped script still runs and reports it" -ForEach @('1.2.3', '0.14.1', '2.0.0-beta.1', '1.0.0-rc1') {
        $staged = New-StagedBolt

        $result = Invoke-Stamper -Path $staged -Version $_

        $result.ExitCode | Should -Be 0
        (Get-Content -Path $staged -Raw) | Should -Match ([regex]::Escape("`$script:BoltVersion = '$_'"))
        (Get-Content -Path $staged -Raw) | Should -Not -Match ([regex]::Escape("`$script:BoltVersion = '0.0.0-dev'"))
        $shown = & pwsh -NoProfile -File $staged -ShowVersion 2>&1 | Out-String
        $shown.Trim() | Should -Be "Bolt $_"
    }

    It "changes exactly one line" {
        $staged = New-StagedBolt
        $before = @(Get-Content -Path $staged)

        Invoke-Stamper -Path $staged -Version '1.2.3' | Out-Null

        $after = @(Get-Content -Path $staged)
        $after.Count | Should -Be $before.Count
        @(Compare-Object -ReferenceObject $before -DifferenceObject $after).Count | Should -Be 2
    }

    It "never touches the source in git" {
        $before = (Get-FileHash -Path $script:BoltScript).Hash
        $staged = New-StagedBolt

        Invoke-Stamper -Path $staged -Version '9.9.9' | Out-Null

        (Get-FileHash -Path $script:BoltScript).Hash | Should -Be $before
    }

    # The version comes from a tag name and is written into script source,
    # so anything that is not a plain semantic version must be refused.
    It "refuses '<_>' and leaves the file unchanged" -ForEach @(
        'v1.2.3',
        '1.2',
        '1.2.3.4',
        "1.2.3'; Remove-Item -Recurse /",
        '1.2.3 # x',
        '1.2.3-',
        '$(whoami)',
        '1.2.3-beta+build'
    ) {
        $staged = New-StagedBolt
        $before = (Get-FileHash -Path $staged).Hash

        $result = Invoke-Stamper -Path $staged -Version $_

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -Match 'semantic version'
        (Get-FileHash -Path $staged).Hash | Should -Be $before
    }

    It "fails and leaves the file unchanged when there is no placeholder" {
        $staged = Join-Path -Path $script:TempRoot -ChildPath "noplaceholder_$(Get-Random).ps1"
        Set-Content -Path $staged -Value '# no version here'
        $before = (Get-FileHash -Path $staged).Hash

        $result = Invoke-Stamper -Path $staged -Version '1.2.3'

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -Match 'placeholder'
        (Get-FileHash -Path $staged).Hash | Should -Be $before
    }

    It "fails when the file does not exist" {
        $result = Invoke-Stamper -Path (Join-Path -Path $script:TempRoot -ChildPath 'missing.ps1') -Version '1.2.3'

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -Match 'does not exist'
    }
}

Describe "release workflow" -Tag "Release", "Version" {
    It "stamps the version after building the package and before archiving it" {
        $yaml = Get-Content -Path $script:Workflow -Raw

        $build = $yaml.IndexOf('Build-ReleasePackage.ps1')
        $stamp = $yaml.IndexOf('Set-ScriptVersion.ps1')
        $archive = $yaml.IndexOf('Create-Archive.ps1')

        $build | Should -BeGreaterThan -1
        $stamp | Should -BeGreaterThan $build
        $stamp | Should -BeLessThan $archive
    }

    It "passes the tag version to the stamper" {
        $yaml = Get-Content -Path $script:Workflow -Raw

        $yaml | Should -Match 'Set-ScriptVersion\.ps1\s*`\s*\r?\n\s*-Version "\$\{\{ steps\.version\.outputs\.VERSION \}\}"'
    }
}
