#Requires -Version 7.0

# Tests for install.ps1, the PowerShell installer served at bolt.motowilliams.com.
# It puts bolt.ps1 from the latest stable release in the current directory, then offers
# to create a .build directory with a sample task. Declining, or having no terminal to
# answer on, is fine, so it works under `irm ... | iex` and `curl ... | sh`.
# GitHub is faked: the release lookup and the downloads are mocked, and a real zip with a
# real checksum is built. The zip holds the real bolt.ps1, so the sample-task test runs
# Bolt's own -NewTask.

BeforeAll {
    $script:ProjectRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:InstallScript = Join-Path -Path $script:ProjectRoot -ChildPath 'install.ps1'
    $script:TempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "BoltInstallPsTests_$(Get-Random)"
    New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null

    # A release archive: Bolt/bolt.ps1 (the real one) and another file, plus its .sha256 file
    $stage = Join-Path -Path $script:TempRoot -ChildPath 'stage'
    New-Item -ItemType Directory -Path (Join-Path -Path $stage -ChildPath 'Bolt') -Force | Out-Null
    Copy-Item -Path (Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1') -Destination (Join-Path -Path $stage -ChildPath 'Bolt')
    Copy-Item -Path (Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.settings.schema.json') -Destination (Join-Path -Path $stage -ChildPath 'Bolt')
    Set-Content -Path (Join-Path -Path $stage -ChildPath 'Bolt' | Join-Path -ChildPath 'README.md') -Value '# fake readme'
    $script:ZipPath = Join-Path -Path $script:TempRoot -ChildPath 'Bolt-v9.9.9.zip'
    Compress-Archive -Path (Join-Path -Path $stage -ChildPath 'Bolt') -DestinationPath $script:ZipPath
    $hash = (Get-FileHash -Path $script:ZipPath -Algorithm SHA256).Hash
    $script:ShaGood = Join-Path -Path $script:TempRoot -ChildPath 'good.sha256'
    $script:ShaBad = Join-Path -Path $script:TempRoot -ChildPath 'bad.sha256'
    Set-Content -Path $script:ShaGood -Value "$hash  Bolt-v9.9.9.zip"
    Set-Content -Path $script:ShaBad -Value "$('0' * 64)  Bolt-v9.9.9.zip"

    function New-FakeRelease {
        param([switch]$NoZip, [switch]$NoSha)
        $assets = @()
        if (-not $NoZip) { $assets += @{ name = 'Bolt-v9.9.9.zip'; browser_download_url = 'https://example.test/Bolt-v9.9.9.zip' } }
        if (-not $NoSha) { $assets += @{ name = 'Bolt-v9.9.9.zip.sha256'; browser_download_url = 'https://example.test/Bolt-v9.9.9.zip.sha256' } }
        [PSCustomObject]@{
            name       = 'v9.9.9'
            prerelease = $false
            updated_at = '2026-12-01T00:00:00Z'
            assets     = $assets
        }
    }
}

AfterAll {
    Remove-Variable -Name BoltInstallTestState -Scope Global -ErrorAction SilentlyContinue
    if (Test-Path -Path $script:TempRoot) {
        Remove-Item -Path $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe "install.ps1" -Tag "Core", "Installer" {

    BeforeEach {
        # Each test runs in its own empty working directory, because the installer writes into it
        $script:WorkDir = Join-Path -Path $script:TempRoot -ChildPath "work_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:WorkDir -Force | Out-Null
        Push-Location -Path $script:WorkDir

        # Mock bodies cannot see $script: variables, so the fakes read this global table,
        # which tests change. AfterAll removes it.
        $global:BoltInstallTestState = @{
            Release = New-FakeRelease
            Sha     = $script:ShaGood
            Zip     = $script:ZipPath
            Answer  = ''
            SchemaAnswer = ''
        }

        Mock Invoke-RestMethod { $global:BoltInstallTestState.Release }
        Mock Invoke-WebRequest {
            if ("$Uri" -like '*.sha256') {
                Copy-Item -Path $global:BoltInstallTestState.Sha -Destination $OutFile
            } else {
                Copy-Item -Path $global:BoltInstallTestState.Zip -Destination $OutFile
            }
        }
        # Two questions use Read-Host: the settings schema and the sample task. Tell them apart by prompt.
        Mock Read-Host {
            if ("$Prompt" -like '*schema*') { $global:BoltInstallTestState.SchemaAnswer } else { $global:BoltInstallTestState.Answer }
        }
    }

    AfterEach {
        Pop-Location
    }

    Context "Installing bolt.ps1" {
        It "asks GitHub for the latest release" {
            & $script:InstallScript *> $null

            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*/releases/latest' }
        }

        # bolt.ps1 only validates settings when the schema is next to it
        It "puts bolt.ps1 and the settings schema in the current directory and nothing else from the archive" {
            & $script:InstallScript *> $null

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Exist
            Join-Path -Path $script:WorkDir -ChildPath 'bolt.settings.schema.json' | Should -Exist
            Join-Path -Path $script:WorkDir -ChildPath 'Bolt' | Should -Not -Exist
            Join-Path -Path $script:WorkDir -ChildPath 'README.md' | Should -Not -Exist
        }

        It "removes its temporary files" {
            $pattern = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'bolt-download-*'
            $before = @(Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue).Count

            & $script:InstallScript *> $null

            @(Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue).Count | Should -Be $before
        }
    }

    Context "Releases without a settings schema" {
        It "still installs bolt.ps1 when the archive has no schema (older releases)" {
            $old = Join-Path -Path $script:TempRoot -ChildPath "noschema_$(Get-Random)"
            New-Item -ItemType Directory -Path (Join-Path -Path $old -ChildPath 'Bolt') -Force | Out-Null
            Copy-Item -Path (Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1') -Destination (Join-Path -Path $old -ChildPath 'Bolt')
            $zip = Join-Path -Path $script:TempRoot -ChildPath "noschema_$(Get-Random).zip"
            Compress-Archive -Path (Join-Path -Path $old -ChildPath 'Bolt') -DestinationPath $zip
            $sha = "$zip.sha256"
            Set-Content -Path $sha -Value "$((Get-FileHash -Path $zip -Algorithm SHA256).Hash)  x.zip"
            $global:BoltInstallTestState.Zip = $zip
            $global:BoltInstallTestState.Sha = $sha

            { & $script:InstallScript *> $null } | Should -Not -Throw

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Exist
            Join-Path -Path $script:WorkDir -ChildPath 'bolt.settings.schema.json' | Should -Not -Exist
        }
    }

    Context "Enabling tab completion" {
        # bolt.ps1 registers its task-name completer when it runs, so running it once in the
        # caller's session turns completion on without a restart. A stand-in bolt.ps1 that
        # leaves a marker shows the installer ran it.
        It "runs the installed bolt.ps1 once, so completion is active in this session" {
            $stub = Join-Path -Path $script:TempRoot -ChildPath "marker_$(Get-Random)"
            New-Item -ItemType Directory -Path (Join-Path -Path $stub -ChildPath 'Bolt') -Force | Out-Null
            Set-Content -Path (Join-Path -Path $stub -ChildPath 'Bolt' | Join-Path -ChildPath 'bolt.ps1') -Value 'Add-Content -Path (Join-Path -Path $PWD -ChildPath "ran.txt") -Value "$args"'
            $zip = Join-Path -Path $script:TempRoot -ChildPath "marker_$(Get-Random).zip"
            Compress-Archive -Path (Join-Path -Path $stub -ChildPath 'Bolt') -DestinationPath $zip
            $sha = "$zip.sha256"
            Set-Content -Path $sha -Value "$((Get-FileHash -Path $zip -Algorithm SHA256).Hash)  x.zip"
            $global:BoltInstallTestState.Zip = $zip
            $global:BoltInstallTestState.Sha = $sha

            & $script:InstallScript *> $null

            @(Get-Content -Path (Join-Path -Path $script:WorkDir -ChildPath 'ran.txt')).Count | Should -Be 1
        }

        It "still installs when bolt.ps1 fails to run" {
            $stub = Join-Path -Path $script:TempRoot -ChildPath "broken_$(Get-Random)"
            New-Item -ItemType Directory -Path (Join-Path -Path $stub -ChildPath 'Bolt') -Force | Out-Null
            Set-Content -Path (Join-Path -Path $stub -ChildPath 'Bolt' | Join-Path -ChildPath 'bolt.ps1') -Value 'throw "boom"'
            $zip = Join-Path -Path $script:TempRoot -ChildPath "broken_$(Get-Random).zip"
            Compress-Archive -Path (Join-Path -Path $stub -ChildPath 'Bolt') -DestinationPath $zip
            $sha = "$zip.sha256"
            Set-Content -Path $sha -Value "$((Get-FileHash -Path $zip -Algorithm SHA256).Hash)  x.zip"
            $global:BoltInstallTestState.Zip = $zip
            $global:BoltInstallTestState.Sha = $sha

            { & $script:InstallScript *> $null } | Should -Not -Throw

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Exist
        }
    }

    Context "Offering the settings schema" {
        BeforeEach {
            $script:SchemaFile = Join-Path -Path $script:WorkDir -ChildPath 'bolt.settings.schema.json'
        }

        It "asks once and installs the schema when the answer is '<_>'" -ForEach @('', 'y', 'Y', 'yes', 'maybe') {
            $global:BoltInstallTestState.SchemaAnswer = $_

            & $script:InstallScript *> $null

            Should -Invoke Read-Host -Times 1 -Exactly -ParameterFilter { "$Prompt" -like '*schema*' }
            $script:SchemaFile | Should -Exist
        }

        It "skips the schema but still installs bolt.ps1 when the answer is '<_>'" -ForEach @('n', 'N', 'no', 'No') {
            $global:BoltInstallTestState.SchemaAnswer = $_

            & $script:InstallScript *> $null

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Exist
            $script:SchemaFile | Should -Not -Exist
        }

        It "installs the schema when there is no terminal to ask on" {
            Mock Read-Host { throw 'no terminal' }

            { & $script:InstallScript *> $null } | Should -Not -Throw

            $script:SchemaFile | Should -Exist
        }

        It "does not ask when the archive has no schema (older releases)" {
            $old = Join-Path -Path $script:TempRoot -ChildPath "noschema_$(Get-Random)"
            New-Item -ItemType Directory -Path (Join-Path -Path $old -ChildPath 'Bolt') -Force | Out-Null
            Copy-Item -Path (Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1') -Destination (Join-Path -Path $old -ChildPath 'Bolt')
            $zip = Join-Path -Path $script:TempRoot -ChildPath "noschema_$(Get-Random).zip"
            Compress-Archive -Path (Join-Path -Path $old -ChildPath 'Bolt') -DestinationPath $zip
            $sha = "$zip.sha256"
            Set-Content -Path $sha -Value "$((Get-FileHash -Path $zip -Algorithm SHA256).Hash)  x.zip"
            $global:BoltInstallTestState.Zip = $zip
            $global:BoltInstallTestState.Sha = $sha

            & $script:InstallScript *> $null

            Should -Invoke Read-Host -Times 0 -Exactly -ParameterFilter { "$Prompt" -like '*schema*' }
            $script:SchemaFile | Should -Not -Exist
        }

        It "does not ask and keeps the file when a schema is already here" {
            Set-Content -Path $script:SchemaFile -Value '{ "mine": true }'

            & $script:InstallScript *> $null

            Should -Invoke Read-Host -Times 0 -Exactly -ParameterFilter { "$Prompt" -like '*schema*' }
            (Get-Content -Path $script:SchemaFile -Raw) | Should -Match 'mine'
        }
    }

    Context "Offering a .build directory" {
        It "asks once when there is no .build directory" {
            & $script:InstallScript *> $null

            Should -Invoke Read-Host -Times 1 -Exactly -ParameterFilter { "$Prompt" -like '*sample*' }
        }

        It "creates .build with a sample build task when the answer is '<_>'" -ForEach @('y', 'Y', 'yes') {
            $global:BoltInstallTestState.Answer = $_

            & $script:InstallScript *> $null

            $task = Join-Path -Path $script:WorkDir -ChildPath '.build' | Join-Path -ChildPath 'Invoke-Build.ps1'
            $task | Should -Exist
            Get-Content -Path $task -Raw | Should -Match '# TASK: build'
        }

        It "creates nothing when the answer is '<_>'" -ForEach @('n', 'no', 'maybe', '') {
            $global:BoltInstallTestState.Answer = $_

            & $script:InstallScript *> $null

            Join-Path -Path $script:WorkDir -ChildPath '.build' | Should -Not -Exist
        }

        It "installs anyway and creates nothing when there is no terminal to ask on" {
            Mock Read-Host { throw 'no terminal' }

            { & $script:InstallScript *> $null } | Should -Not -Throw

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Exist
            Join-Path -Path $script:WorkDir -ChildPath '.build' | Should -Not -Exist
        }

        It "does not ask and leaves it alone when .build already exists" {
            $existing = Join-Path -Path $script:WorkDir -ChildPath '.build'
            New-Item -ItemType Directory -Path $existing | Out-Null
            Set-Content -Path (Join-Path -Path $existing -ChildPath 'Invoke-Mine.ps1') -Value '# mine'

            & $script:InstallScript *> $null

            Should -Invoke Read-Host -Times 0 -Exactly -ParameterFilter { "$Prompt" -like '*sample*' }
            @(Get-ChildItem -Path $existing).Name | Should -Be @('Invoke-Mine.ps1')
        }
    }

    Context "Refusing to install" {
        It "fails and installs nothing when the checksum does not match" {
            $global:BoltInstallTestState.Sha = $script:ShaBad

            { & $script:InstallScript *> $null } | Should -Throw '*checksum*'

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Not -Exist
            Should -Invoke Read-Host -Times 0 -Exactly
        }

        It "fails before downloading, and keeps the file, when bolt.ps1 already exists" {
            $existing = Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1'
            Set-Content -Path $existing -Value '# mine'

            { & $script:InstallScript *> $null } | Should -Throw '*already exists*'

            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
            Get-Content -Path $existing -Raw | Should -Match '# mine'
        }

        It "fails when the release has no checksum file" {
            $global:BoltInstallTestState.Release = New-FakeRelease -NoSha

            { & $script:InstallScript *> $null } | Should -Throw '*checksum*'

            Join-Path -Path $script:WorkDir -ChildPath 'bolt.ps1' | Should -Not -Exist
        }

        It "fails when the release has no zip file" {
            $global:BoltInstallTestState.Release = New-FakeRelease -NoZip

            { & $script:InstallScript *> $null } | Should -Throw '*zip*'
        }

        It "fails when the archive has no bolt.ps1" {
            $empty = Join-Path -Path $script:TempRoot -ChildPath "empty_$(Get-Random)"
            New-Item -ItemType Directory -Path (Join-Path -Path $empty -ChildPath 'Bolt') -Force | Out-Null
            Set-Content -Path (Join-Path -Path $empty -ChildPath 'Bolt' | Join-Path -ChildPath 'other.txt') -Value 'x'
            $zip = Join-Path -Path $script:TempRoot -ChildPath "empty_$(Get-Random).zip"
            Compress-Archive -Path (Join-Path -Path $empty -ChildPath 'Bolt') -DestinationPath $zip
            $sha = "$zip.sha256"
            Set-Content -Path $sha -Value "$((Get-FileHash -Path $zip -Algorithm SHA256).Hash)  x.zip"
            $global:BoltInstallTestState.Zip = $zip
            $global:BoltInstallTestState.Sha = $sha

            { & $script:InstallScript *> $null } | Should -Throw '*bolt.ps1*'
        }

        It "fails with a clear message when GitHub cannot be reached" {
            Mock Invoke-RestMethod { throw 'network down' }

            { & $script:InstallScript *> $null } | Should -Throw '*releases*'
        }
    }

    Context "Remote execution" {
        # `iwr ... | iex` hands iex the response object, and iex converts it with ToString(),
        # which turns every non-ASCII character into '?'. `irm` and `curl` are not affected.
        It "is ASCII only, so it prints the same through iwr | iex" {
            $bytes = [System.IO.File]::ReadAllBytes($script:InstallScript)
            $bad = @($bytes | Where-Object { $_ -gt 127 }).Count

            $bad | Should -Be 0 -Because 'non-ASCII characters print as ? under iwr | iex'
        }

        # `irm ... | iex` runs the text in the caller's session, so the script must not
        # call `exit` (it would close the user's terminal) or declare parameters.
        It "contains no exit statement and no param block" {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:InstallScript, [ref]$tokens, [ref]$errors)

            $errors | Should -BeNullOrEmpty
            $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ExitStatementAst] }, $true) | Should -BeNullOrEmpty
            $ast.ParamBlock | Should -BeNullOrEmpty
        }
    }
}
