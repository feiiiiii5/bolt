#Requires -Version 7.0
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

# ADR 0009: Bolt is one script, not a module. bolt.ps1 takes its project root from its own
# folder, so a leftover BOLT_PROJECT_ROOT in the environment (the old module mode) changes nothing.

BeforeAll {
    $script:ProjectRoot = Resolve-Path -Path (Split-Path -Path $PSScriptRoot -Parent)
    $script:BoltSource = Join-Path -Path $script:ProjectRoot -ChildPath 'bolt.ps1'

    $script:Scratch = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "bolt-nomodule-$(Get-Random)"
    $script:ProjectA = Join-Path -Path $script:Scratch -ChildPath 'a'
    $script:ProjectB = Join-Path -Path $script:Scratch -ChildPath 'b'
    foreach ($project in $script:ProjectA, $script:ProjectB) {
        New-Item -Path (Join-Path -Path $project -ChildPath '.build') -ItemType Directory -Force | Out-Null
    }
    Copy-Item -Path $script:BoltSource -Destination $script:ProjectA
    Set-Content -Path (Join-Path -Path $script:ProjectA -ChildPath '.build' | Join-Path -ChildPath 'Invoke-Here.ps1') -Value "# TASK: here`n# DESCRIPTION: task in project A`n# DEPENDS:`nexit 0"
    Set-Content -Path (Join-Path -Path $script:ProjectB -ChildPath '.build' | Join-Path -ChildPath 'Invoke-Elsewhere.ps1') -Value "# TASK: elsewhere`n# DESCRIPTION: task in project B`n# DEPENDS:`nexit 0"

    function Invoke-BoltChild {
        [CmdletBinding()]
        param([string[]]$Arguments, [string]$ProjectRootVariable)
        $driver = Join-Path -Path $script:Scratch -ChildPath 'driver.ps1'
        $rootEscaped = if ($ProjectRootVariable) { $ProjectRootVariable.Replace("'", "''") } else { '' }
        $projectEscaped = $script:ProjectA.Replace("'", "''")
        $set = if ($ProjectRootVariable) { "`$env:BOLT_PROJECT_ROOT = '$rootEscaped'; " } else { '' }
        Set-Content -Path $driver -Value "${set}Set-Location -Path '$projectEscaped'; & .\bolt.ps1 $($Arguments -join ' ')"
        $out = & pwsh -NoProfile -NonInteractive -File $driver 2>&1 | Out-String
        return [pscustomobject]@{ Output = ($out -replace '\s+', ' '); ExitCode = $LASTEXITCODE }
    }
}

AfterAll {
    if ($script:Scratch -like '*bolt-nomodule-*' -and (Test-Path -Path $script:Scratch)) {
        Remove-Item -Path $script:Scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe "bolt.ps1 is one script" -Tag "Core" {
    It "does not mention the module builder or BOLT_PROJECT_ROOT" {
        $text = Get-Content -Path $script:BoltSource -Raw
        $text | Should -Not -Match 'New-BoltModule'
        $text | Should -Not -Match 'BOLT_PROJECT_ROOT'
    }

    It "lists the tasks of its own folder when BOLT_PROJECT_ROOT points at another project" {
        $r = Invoke-BoltChild -Arguments @('-ListTasks') -ProjectRootVariable $script:ProjectB

        $r.Output | Should -Match 'project A'
        $r.Output | Should -Not -Match 'project B'
    }

    It "runs a task of its own folder when BOLT_PROJECT_ROOT points at another project" {
        $r = Invoke-BoltChild -Arguments @('here') -ProjectRootVariable $script:ProjectB

        $r.ExitCode | Should -Be 0
        $r.Output | Should -Match "Task 'here' completed"
    }

    It "does not tell the reader to install a module when it runs with no arguments" {
        $r = Invoke-BoltChild -Arguments @()

        $r.Output | Should -Not -Match 'module installation'
        $r.Output | Should -Not -Match 'New-BoltModule'
    }
}
