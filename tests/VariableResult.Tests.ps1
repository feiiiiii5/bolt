#Requires -Version 7.0

# Tests for the result of -AddVariable and -RemoveVariable (issue #192).
#
# Remove-BoltVariable returns $false for a name that is not there, but the caller ignored it:
# it printed "removed successfully" and exited 0. The caller also did not capture the return
# values of Add-BoltVariable and Remove-BoltVariable, so a bare True or False reached the output.
#
# Each test runs real bolt.ps1 in a child PowerShell, in its own scratch folder under the
# temp directory, with its own copy of bolt.ps1. Nothing outside that folder is touched.

BeforeAll {
    $script:BoltScript = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'bolt.ps1'
    $script:Pwsh = (Get-Process -Id $PID).Path
    $script:Root = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "bolt-varresult-$(Get-Random)"
    New-Item -ItemType Directory -Path $script:Root -Force | Out-Null
    $script:CaseNumber = 0

    # Makes a project with a .build folder, a copy of bolt.ps1 and (optionally) a settings file.
    function New-VariableProject {
        [CmdletBinding()]
        param([string]$SettingsJson)

        $script:CaseNumber++
        $dir = Join-Path -Path $script:Root -ChildPath "case$($script:CaseNumber)"
        New-Item -ItemType Directory -Path (Join-Path -Path $dir -ChildPath '.build') -Force | Out-Null
        Copy-Item -Path $script:BoltScript -Destination $dir
        if ($SettingsJson) {
            Set-Content -Path (Join-Path -Path $dir -ChildPath 'bolt.settings.json') -Value $SettingsJson -Encoding UTF8
        }
        $dir
    }

    # Makes a project whose settings file is read-only. CanWrite is $true if the file is still
    # writable (root on Linux ignores the read-only flag), and the test then skips.
    function New-ReadOnlyProject {
        [CmdletBinding()]
        param()
        $project = New-VariableProject -SettingsJson '{ "Keep": "1", "Gone": "2" }'
        $path = Join-Path -Path $project -ChildPath 'bolt.settings.json'
        Set-ItemProperty -Path $path -Name IsReadOnly -Value $true
        $canWrite = $true
        try { Add-Content -Path $path -Value ' ' -ErrorAction Stop } catch { $canWrite = $false }
        [PSCustomObject]@{ Project = $project; CanWrite = $canWrite }
    }

    # Runs bolt.ps1 from the project folder. Returns the exit code, the output and its lines.
    function Invoke-VariableBolt {
        [CmdletBinding()]
        param([string]$Project, [string[]]$BoltArguments)

        Push-Location -Path $Project
        try {
            $text = (& $script:Pwsh -NoProfile -File (Join-Path -Path $Project -ChildPath 'bolt.ps1') @BoltArguments 2>&1 | Out-String)
            $code = $LASTEXITCODE
        } finally {
            Pop-Location
        }
        [PSCustomObject]@{
            ExitCode = $code
            Output   = $text
            Lines    = @($text -split "\r?\n" | ForEach-Object { $_.Trim() })
        }
    }
}

AfterAll {
    # Only this run's own scratch folder, and only if it is directly under the temp directory
    $temp = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
    $root = [System.IO.Path]::GetFullPath($script:Root)
    $parent = [System.IO.Path]::GetFullPath((Split-Path -Path $root -Parent))
    if ($parent.TrimEnd('\', '/') -eq $temp.TrimEnd('\', '/') -and (Split-Path -Path $root -Leaf) -like 'bolt-varresult-*' -and (Test-Path -Path $root)) {
        Get-ChildItem -Path $root -Recurse -Force -File | ForEach-Object { $_.IsReadOnly = $false }
        Remove-Item -Path $root -Recurse -Force
    }
}

Describe "-RemoveVariable on a missing name (#192)" -Tag "Core", "Variables" {

    It "exits 1 for a missing simple name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'Failed to remove variable'
    }

    It "does not print 'removed successfully' for a missing simple name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope')
        $result.Output | Should -Not -Match 'removed successfully'
    }

    It "prints no bare True or False line for a missing simple name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope')
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "leaves the settings file unchanged for a missing simple name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $path = Join-Path -Path $project -ChildPath 'bolt.settings.json'
        $before = Get-Content -Path $path -Raw
        Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope') | Out-Null
        Get-Content -Path $path -Raw | Should -Be $before
    }

    It "exits 1 when there is no settings file" {
        $project = New-VariableProject
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope')
        $result.ExitCode | Should -Be 1
    }

    It "exits 1 for a missing dotted name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'no.such')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'Failed to remove variable'
    }

    It "does not print 'removed successfully' for a missing dotted name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'no.such')
        $result.Output | Should -Not -Match 'removed successfully'
    }

    It "prints no bare True or False line for a missing dotted name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'no.such')
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "exits 1 when the parent exists but the dotted child is missing" {
        $project = New-VariableProject -SettingsJson '{ "Parent": { "Child": "1" } }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'Parent.Other')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'Failed to remove variable'
    }
}

Describe "-AddVariable and -RemoveVariable success output (#192)" -Tag "Core", "Variables" {

    It "-AddVariable exits 0 and prints no bare True or False line" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-AddVariable', '-Name', 'Added', '-Value', 'yes')
        $result.ExitCode | Should -Be 0
        $settings = Get-Content -Path (Join-Path -Path $project -ChildPath 'bolt.settings.json') -Raw | ConvertFrom-Json
        $settings.Added | Should -Be 'yes'
        $settings.Keep | Should -Be '1'
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "-RemoveVariable exits 0 and prints no bare True or False line for an existing name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1", "Gone": "2" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'Gone')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'removed successfully'
        $settings = Get-Content -Path (Join-Path -Path $project -ChildPath 'bolt.settings.json') -Raw | ConvertFrom-Json
        $settings.PSObject.Properties.Name | Should -Not -Contain 'Gone'
        $settings.Keep | Should -Be '1'
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "-RemoveVariable removes an existing dotted name and exits 0" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1", "Parent": { "Child": "1", "Other": "2" } }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'Parent.Child')
        $result.ExitCode | Should -Be 0
        $settings = Get-Content -Path (Join-Path -Path $project -ChildPath 'bolt.settings.json') -Raw | ConvertFrom-Json
        $settings.Parent.PSObject.Properties.Name | Should -Not -Contain 'Child'
        $settings.Parent.Other | Should -Be '2'
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }
}

Describe "A failed save makes -AddVariable and -RemoveVariable exit 1 (#192)" -Tag "Core", "Variables" {

    # Save-BoltConfigFile fails when the settings file is read-only (see New-ReadOnlyProject).

    It "-AddVariable exits 1 when the settings file cannot be saved" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-AddVariable', '-Name', 'Added', '-Value', 'yes')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Not -Match 'added successfully'
    }

    It "-RemoveVariable exits 1 when the settings file cannot be saved" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-RemoveVariable', '-VariableName', 'Gone')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Not -Match 'removed successfully'
    }
}

Describe "A save that returns false without throwing makes the switches exit 1 (#192)" -Tag "Core", "Variables" {

    # bolt.ps1 runs with ErrorAction Stop by default, so a failed save throws and the caller's catch
    # exits 1. With -ErrorAction Continue, Save-BoltConfigFile writes its error and returns $false
    # instead, and Add-BoltVariable and Remove-BoltVariable return $false. The callers must still exit 1.

    It "-AddVariable -ErrorAction Continue exits 1 when the settings file cannot be saved" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-AddVariable', '-Name', 'Added', '-Value', 'yes', '-ErrorAction', 'Continue')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Not -Match 'added successfully'
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "-RemoveVariable -ErrorAction Continue exits 1 when the settings file cannot be saved" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-RemoveVariable', '-VariableName', 'Gone', '-ErrorAction', 'Continue')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Not -Match 'removed successfully'
        @($result.Lines | Where-Object { $_ -in @('True', 'False') }).Count | Should -Be 0
    }

    It "-RemoveVariable -ErrorAction Continue still exits 1 for a missing name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope', '-ErrorAction', 'Continue')
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Not -Match 'removed successfully'
    }
}

Describe "The -RemoveVariable error names the reason (#192 review)" -Tag "Core", "Variables" {

    It "says the name does not exist, and not that the save failed, for a missing name" {
        $project = New-VariableProject -SettingsJson '{ "Keep": "1" }'
        $result = Invoke-VariableBolt -Project $project -BoltArguments @('-RemoveVariable', '-VariableName', 'nope')
        $result.ExitCode | Should -Be 1
        ($result.Output -replace '\s+', ' ') | Should -Match "Failed to remove variable 'nope': it does not exist"
        $result.Output | Should -Not -Match 'could not be saved'
        $result.Output | Should -Not -Match 'not saved' -Because 'the message must not offer both reasons'
    }

    It "says the save failed, and not that the name is missing, when the file cannot be saved (-ErrorAction Continue)" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-RemoveVariable', '-VariableName', 'Gone', '-ErrorAction', 'Continue')
        $result.ExitCode | Should -Be 1
        ($result.Output -replace '\s+', ' ') | Should -Match "Failed to remove variable 'Gone': the settings file could not be saved"
        $result.Output | Should -Not -Match 'does not exist'
    }

    It "still names the reason with -ErrorAction SilentlyContinue, where the save error itself is hidden" {
        $case = New-ReadOnlyProject
        if ($case.CanWrite) { Set-ItResult -Skipped -Because 'the settings file stays writable here (running as root?)'; return }
        $result = Invoke-VariableBolt -Project $case.Project -BoltArguments @('-RemoveVariable', '-VariableName', 'Gone', '-ErrorAction', 'SilentlyContinue')
        $result.ExitCode | Should -Be 1
        ($result.Output -replace '\s+', ' ') | Should -Match 'the settings file could not be saved'
        $result.Output | Should -Not -Match 'removed successfully'
    }
}

Describe "Only a real boolean True counts as success (#192 review)" -Tag "Core", "Variables" {

    BeforeAll {
        # Load Test-BoltSucceeded from bolt.ps1 without running the script
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:BoltScript, [ref]$tokens, [ref]$parseErrors)
        $script:SuccessFunction = @($ast.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-BoltSucceeded'
                }, $true))
        if ($script:SuccessFunction.Count -eq 1) {
            . ([scriptblock]::Create($script:SuccessFunction[0].Extent.Text))
        }
    }

    It "bolt.ps1 defines Test-BoltSucceeded once" {
        $script:SuccessFunction.Count | Should -Be 1
    }

    It "counts a single boolean True as success" {
        Test-BoltSucceeded -Result $true | Should -BeTrue
    }

    It "does not count <Name> as success" -ForEach @(
        @{ Name = 'boolean False'; Value = $false }
        @{ Name = 'null'; Value = $null }
        @{ Name = 'the string True'; Value = 'True' }
        @{ Name = 'the number 1'; Value = 1 }
        @{ Name = 'an array that ends with True'; Value = @('stray output', $true) }
        @{ Name = 'an array of one True'; Value = @($true) }
    ) {
        Test-BoltSucceeded -Result $Value | Should -BeFalse
    }

    It "is what the AddVariable and RemoveVariable callers use" {
        $text = Get-Content -Path $script:BoltScript -Raw
        $text | Should -Match ([regex]::Escape('Test-BoltSucceeded -Result $added'))
        $text | Should -Match ([regex]::Escape('Test-BoltSucceeded -Result $removed'))
        $text | Should -Not -Match ([regex]::Escape('$added -ne $true'))
        $text | Should -Not -Match ([regex]::Escape('$removed -ne $true'))
    }
}
