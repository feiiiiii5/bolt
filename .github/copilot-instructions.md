# Bolt! - AI Agent Instructions

> **Shared instructions live in [`AGENTS.md`](../AGENTS.md). Read it first.** It holds the rules that apply to every AI agent in this repo: accuracy, doing only what was asked, git and PR workflow, PowerShell standards, the installers, tests, and docs and CHANGELOG. This file keeps the longer reference material. Do not copy rules from `AGENTS.md` into this file: when the two disagree, some Copilot surfaces apply this file first, so a copy that drifts overrides the real rule. Change the rule in `AGENTS.md` only.

## Rules That Apply to Every Agent

The shared rules live in [`AGENTS.md`](../AGENTS.md) and are not repeated here. Read these sections there:

- **Accuracy first**: no made-up facts, say what you checked.
- **Do only what was asked**: no commands in the user's environments, no unchecked recursive deletes, merge and tag only when told.
- **Git and pull requests**: never commit to `main`, topic branches, worktrees, branch prefixes, `--body-file`.
- **PowerShell**: cmdlets instead of Unix tools, named parameters, `[CmdletBinding()]`, `Join-Path`.
- **Docs, README and CHANGELOG**: docs in the same PR, CHANGELOG conventions, writing style, release steps.

The git worktree workflow is the skill [`.claude/skills/git-worktree/SKILL.md`](../.claude/skills/git-worktree/SKILL.md).

---

## How to Use These Instructions

**⚠️ CRITICAL: Always Think Deeply and Ask Questions**

Before implementing any changes or answering requests:

1. **Think deeply about the problem** - Use your thinking process to:
   - Analyze the user's request thoroughly
   - Consider multiple approaches and their tradeoffs
   - Identify edge cases and potential issues
   - Evaluate impact on existing functionality
   - Plan the implementation strategy

2. **Ask clarifying questions when needed** - Don't make assumptions:
   - If requirements are ambiguous, ask for clarification
   - If multiple approaches exist, present options and ask for preference
   - If design decisions need to be made, discuss them with the user
   - If you're unsure about constraints, verify them

3. **Present your thinking** - Share your analysis before implementing:
   - Explain your understanding of the problem
   - Outline your proposed approach
   - Discuss alternatives you considered
   - Get user confirmation before proceeding with complex changes

**Example questions to ask:**
- "Should this feature work with `-Only` flag?"
- "Do you prefer option A (tree format) or option B (list format)?"
- "Should we handle this edge case: [scenario]?"
- "What should happen when [situation]?"

**When to think deeply:**
- Adding new features or parameters
- Modifying core orchestration logic
- Changing task discovery behavior
- Updating cross-platform code
- Refactoring existing functionality

**Remember**: It's better to ask and understand fully than to implement incorrectly.

---

## Project Overview

This is **Bolt**, a self-contained PowerShell build system (`bolt.ps1`) designed for any PowerShell-based build workflow. It provides extensible task orchestration with automatic dependency resolution, similar to Make or Rake, but pure PowerShell with no external dependencies.

**Architecture Pattern**: Monolithic orchestrator (`bolt.ps1`) + modular task scripts (`.build/*.ps1`) + optional package starters (`packages/`)

### Current Project Status

The project is a **working example** that includes:
- ✅ Complete build orchestration system (`bolt.ps1`)
- ✅ Bicep starter package with format, lint, build tasks (`packages/.build-bicep`)
- ✅ Pester test suite
- ✅ Example Azure infrastructure (App Service + SQL) for testing Bicep starter
- ✅ Multi-task execution with dependency resolution
- ✅ Tab completion and help system
- ✅ Parameterized task directory (`-TaskDirectory`)
- ✅ Task outline visualization (`-Outline`)
- ✅ Test tags for fast/slow test separation
- ✅ Cross-platform support (Windows, Linux, macOS)
- ✅ Security validation suite (path traversal, command injection protection)
- ✅ MIT License
- ✅ Documentation (README.md, IMPLEMENTATION.md, CONTRIBUTING.md)

**Ready to use**: The system is functional and can be adapted for any PowerShell-based build workflow. Package starters provide pre-built task collections for specific toolchains.

### Non-Goals (Permanent Design Decisions)

**CRITICAL**: Bolt intentionally does NOT implement these features. Do not suggest, implement, or plan for these capabilities:

#### ❌ Build System Caching

**Status**: Will NEVER implement

**Description**: Automatic file change detection to skip tasks if input files haven't changed.

**Rationale**:
- Caching requires accurate dependency tracking (extremely complex for arbitrary tasks)
- Incorrect cache invalidation causes stale builds (broken builds worse than slow builds)
- Each toolchain has unique caching needs better handled in task scripts
- `-Only` flag already provides explicit fast iteration control

**If user requests this**: Explain alternatives (task-level caching, `-Only` flag, tool-specific caching).

#### ❌ Task Parallelism

**Status**: Will NEVER implement

**Description**: Running multiple tasks simultaneously in parallel threads/processes.

**Rationale**:
- **Race conditions**: Common pattern where tasks modify shared files (format and lint touching same files)
- **Non-deterministic failures**: Debug complexity with interleaved output
- **Loss of predictability**: Sequential execution is simple and easier to debug
- Tasks can implement internal parallelism if needed (`ForEach-Object -Parallel`)

**Dangerous pattern**:
```powershell
# If parallel: format and lint both modify main.bicep simultaneously
.\bolt.ps1 format lint  # Safe (sequential)
```

**Design philosophy**: Correctness and debuggability over execution speed.

**If user requests this**: Explain race condition risks, suggest task-level parallelism for file processing.

#### Named Task Arguments via the Bolt CLI

**Status**: Not supported. See [ADR 0006](../docs/adr/0006-no-task-arguments-via-cli.md).

**What happens today**: `bolt.ps1` forwards plain strings after the task names to tasks through `-Arguments`, and they bind **by position only**. An argument that looks like a parameter name, such as `.\bolt.ps1 yourtask -Environment prod`, is rejected with an error before any task runs. See [docs/usage.md](../docs/usage.md).

**Rationale for not supporting named arguments**:
- **Ambiguity**: with several tasks (`format lint deploy -Environment prod`), nothing says which task gets `-Environment`.
- **Collision**: a bolt parameter with a common name would capture a task's own argument. This is why the version switch is `-ShowVersion` and not `-Version`.

**Alternatives** (in preference order):
1. `bolt.settings.json`, read in tasks as `$BoltConfig` (typed, validated, injected into every task).
2. Environment variables, for runtime values.
3. A configuration file that the task loads itself.

**If a user asks for this**: explain the ambiguity with a multi-task example and point to `bolt.settings.json`. Calling a task script directly (`.\Invoke-Deploy.ps1 -Environment prod`) works but skips dependency resolution.

### Parameter Sets

Bolt uses PowerShell parameter sets for clean, validated interfaces. There are nine:

1. **Help** (default) - shows usage when no parameters are provided
2. **TaskExecution** - runs tasks with `-Task`, `-Only`, `-Outline`, `-TaskDirectory`, `-Arguments`
3. **ListTasks** - lists tasks with `-ListTasks` (alias: `-Help`)
4. **CreateTask** - creates a task with `-NewTask`
5. **ListVariables** - shows configuration variables with `-ListVariables`
6. **AddVariable** - adds or updates a variable with `-AddVariable -Name <name> -Value <value>`
7. **RemoveVariable** - removes a variable with `-RemoveVariable -VariableName <name>`
8. **ValidateTasks** - checks task files with `-ValidateTasks`
9. **ShowVersion** - prints the version with `-ShowVersion`

## Core Architecture

### Task System Design

Tasks are discovered via **comment-based metadata** in `.build/*.ps1` files (or custom directory via `-TaskDirectory` parameter):

```powershell
# TASK: build, compile          # Task names (comma-separated for aliases)
# DESCRIPTION: Compiles source files   # Human-readable description
# DEPENDS: format, lint          # Dependencies (executed automatically)
```

**Key architectural decisions:**
- **No task registration required** - tasks auto-discovered via filesystem scan
- **Parameterized task directory** - use `-TaskDirectory` to specify custom locations (default: `.build`)
- **Dependency resolution happens at runtime** - `Invoke-Task` recursively executes deps with circular dependency prevention via `$ExecutedTasks` hashtable
- **Exit codes propagate correctly** - `$LASTEXITCODE` checked after script execution, returns boolean for orchestration
- **Project tasks override core tasks** - allows customization without modifying `bolt.ps1`

### Task Discovery Flow

1. `Get-CoreTasks()` - returns hashtable of built-in tasks (check-index, check)
2. `Get-ProjectTasks($BuildPath)` - scans specified directory, parses metadata using regex on the first 30 lines (tab completion reads only the first 20, so keep metadata in the first 20)
3. `Get-AllTasks($TaskDirectory)` - merges both, project tasks win conflicts, uses `$TaskDirectory` parameter (default: `.build`)
4. Tab completion (`Register-ArgumentCompleter`) queries same discovery logic, respects `-TaskDirectory` from command line

## Critical Developer Workflows

### Building & Testing

```powershell
# ===== Script Mode =====
# Single task with dependencies
.\bolt.ps1 build              # Runs: format → lint → build

# Preview execution plan without running
.\bolt.ps1 build -Outline     # Shows dependency tree and execution order

# Multiple tasks in sequence
.\bolt.ps1 lint format        # Runs: lint, then format
.\bolt.ps1 format,lint,build  # Comma-separated also works

# Skip dependencies (faster iteration)
.\bolt.ps1 build -Only        # Runs: build only (no format/lint)

# Preview what -Only would do
.\bolt.ps1 build -Only -Outline

# Multiple tasks without dependencies
.\bolt.ps1 format lint build -Only  # Runs all three, skipping build's deps

# Custom task directory
.\bolt.ps1 -TaskDirectory "infra-tasks" -ListTasks
.\bolt.ps1 deploy -TaskDirectory "deployment-tasks"

# Individual steps
.\bolt.ps1 format            # Format all .bicep files
.\bolt.ps1 lint              # Validate all .bicep files
```

**Important**: 
- Use `-Only` switch to skip dependencies for all tasks in the sequence
- Use `-Outline` to preview dependency trees and execution order without running tasks
- Use `-TaskDirectory` to specify custom task locations (default: `.build`)
- Tasks execute in the order specified
- If any task fails, execution stops
- The `$ExecutedTasks` hashtable prevents duplicate task execution across the sequence

### Creating New Tasks

**Quick method** - Use the built-in task generator:

```powershell
.\bolt.ps1 -NewTask deploy
# Creates .build/Invoke-Deploy.ps1 with proper metadata structure

# Or in a custom directory:
.\bolt.ps1 -NewTask validate -TaskDirectory "quality-tasks"
# Creates quality-tasks/Invoke-Validate.ps1
```

**Manual method** - Add a script to `.build/` (or custom directory) with metadata header:

```powershell
# .build/Invoke-Deploy.ps1
# TASK: deploy
# DESCRIPTION: Deploys infrastructure to Azure
# DEPENDS: build

# Task implementation
Write-Host "Deploying..." -ForegroundColor Cyan
# ... your code ...
exit 0  # Explicit exit code required
```

**Task discovery is automatic** - no registration needed. Tab completion re-reads the task directory on every Tab, so new tasks complete without a restart.

## Project-Specific Conventions

### Cross-Platform Compatibility

**Bolt is designed to run on Windows, Linux, and macOS with PowerShell Core 7.0+**

Key cross-platform patterns:
- **Use `Join-Path` for all path construction** - never hardcode path separators (`/` or `\`)
- **Use `-Force` with `Get-ChildItem`** - ensures consistent behavior with hidden files/directories (e.g., `.build`)
- **Avoid platform-specific commands** - stick to PowerShell Core cmdlets that work everywhere
- **Test on multiple platforms** - especially when modifying task discovery or file operations

Example cross-platform path handling:
```powershell
# ✅ GOOD - Cross-platform
$iacPath = Join-Path $PSScriptRoot ".." "tests" "iac"
$bicepFiles = Get-ChildItem -Path $iacPath -Filter "*.bicep" -Recurse -File -Force

# ❌ BAD - Windows-only
$bicepFiles = Get-ChildItem -Path "tests\iac" -Filter "*.bicep" -Recurse
```

### PowerShell Coding Style

**CRITICAL: Always use named parameters for cmdlets, never positional arguments.**

This improves code readability, maintainability, and makes the intent explicit.

**Named Parameters (Required)**:
```powershell
# ✅ GOOD - Named parameters are explicit and clear
Get-ChildItem -Path $buildPath -Filter "*.ps1" -File -Force
Get-Content -Path $filePath -First 30 -ErrorAction SilentlyContinue
Join-Path -Path $PSScriptRoot -ChildPath ".build"
Select-String -Path "*.ps1" -Pattern "TASK:" -CaseSensitive
Test-Path -Path $configPath -PathType Leaf
Copy-Item -Path $source -Destination $dest -Force -Recurse
Where-Object { $_.Length -gt 1000 }
Select-Object -Property Name, Length -First 10
Measure-Object -Property Length -Sum -Average

# ❌ BAD - Positional parameters are unclear
Get-ChildItem $buildPath "*.ps1" -File -Force
Get-Content $filePath 30 -ErrorAction SilentlyContinue
Join-Path $PSScriptRoot ".build"
Select-String "*.ps1" "TASK:" -CaseSensitive
Test-Path $configPath Leaf
Copy-Item $source $dest -Force -Recurse
```

**Why Named Parameters?**
1. **Readability**: Code is self-documenting - `Get-Content -Path $file -First 30` vs `Get-Content $file 30`
2. **Maintainability**: Easier to modify - adding/removing parameters doesn't break parameter order
3. **Correctness**: Prevents mistakes from parameter position confusion
4. **Discoverability**: IDEs provide better IntelliSense with named parameters
5. **Consistency**: Matches PowerShell best practices and official Microsoft documentation

**Exceptions** (where positional is acceptable):
- **Common cmdlets with obvious single parameters**: `Write-Host`, `Write-Error`, `Write-Verbose`, `Push-Location`, `Pop-Location`
  ```powershell
  Write-Host "Building..." -ForegroundColor Cyan  # Message is obvious
  Push-Location $directory  # Path is obvious
  ```
- **Pipeline operations where context is clear**:
  ```powershell
  Get-Process | Where-Object { $_.CPU -gt 10 }  # Scriptblock is obvious
  $data | ForEach-Object { $_.Name }  # Scriptblock is obvious
  ```

**Common Cmdlets to Always Use Named Parameters**:
- `Get-ChildItem` - Use `-Path`, `-Filter`, `-Recurse`, `-File`, `-Directory`, `-Force`
- `Get-Content` - Use `-Path`, `-First`, `-Last`, `-Tail`, `-ErrorAction`
- `Set-Content` / `Out-File` - Use `-Path`, `-Value`, `-Encoding`, `-Force`
- `Join-Path` - Use `-Path`, `-ChildPath`
- `Split-Path` - Use `-Path`, `-Parent`, `-Leaf`, `-Extension`
- `Test-Path` - Use `-Path`, `-PathType`
- `Copy-Item` / `Move-Item` / `Remove-Item` - Use `-Path`, `-Destination`, `-Force`, `-Recurse`
- `Select-String` - Use `-Path`, `-Pattern`, `-CaseSensitive`
- `Select-Object` - Use `-Property`, `-First`, `-Last`, `-Skip`, `-Unique`
- `Measure-Object` - Use `-Property`, `-Sum`, `-Average`, `-Maximum`, `-Minimum`
- `Invoke-Expression` - **NEVER USE** - Security risk, use script blocks or `&` operator instead
- `Invoke-Command` - Use `-ScriptBlock`, `-ComputerName`, `-ArgumentList`

**Real Examples from Bolt**:
```powershell
# ✅ Task discovery code
$buildFiles = Get-ChildItem -Path $buildPath -Filter "*.ps1" -File -Force | 
              Where-Object { $_.Name -notmatch '\.Tests\.ps1$' }

# ✅ Metadata parsing
$lines = Get-Content -Path $FilePath -First 30 -ErrorAction SilentlyContinue
$content = $lines -join "`n"

# ✅ Path construction
$buildPath = Join-Path -Path $ScriptRoot -ChildPath $TaskDirectory

# ✅ Security validation
$resolvedPath = [System.IO.Path]::GetFullPath($buildPath)
$projectRoot = [System.IO.Path]::GetFullPath($ScriptRoot)

if (-not $resolvedPath.StartsWith($projectRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "TaskDirectory must resolve to a path within the project directory"
}
```

**Code Review Checklist**:
- [ ] All `Get-ChildItem` calls use `-Path`, `-Filter`, etc.
- [ ] All `Get-Content` calls use `-Path`, `-First`/`-Last`
- [ ] All `Join-Path` calls use `-Path`, `-ChildPath`
- [ ] All `Test-Path` calls use `-Path`
- [ ] All file operations (`Copy-Item`, `Move-Item`, etc.) use named parameters
- [ ] All `Select-String` calls use `-Path`, `-Pattern`
- [ ] Pipeline cmdlets (`Where-Object`, `ForEach-Object`, `Select-Object`) use named parameters where applicable

**Remember**: When in doubt, use named parameters. The extra typing is worth the clarity and maintainability.

### CmdletBinding Attribute Required

**CRITICAL: All functions and scripts must use the `[CmdletBinding()]` attribute.**

This enables advanced PowerShell features and ensures consistent behavior across the codebase.

**Required Pattern**:
```powershell
# ✅ GOOD - Function with CmdletBinding
function Get-TaskList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TaskDirectory,
        
        [Parameter()]
        [switch]$IncludeCore
    )
    
    # Function implementation
}

# ✅ GOOD - Script with CmdletBinding
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ModulePath,
    
    [Parameter()]
    [string]$OutputPath = "."
)

# Script implementation

# ❌ BAD - Missing CmdletBinding
function Get-TaskList {
    param(
        [string]$TaskDirectory,
        [switch]$IncludeCore
    )
}

# ❌ BAD - Script without CmdletBinding
param(
    [string]$ModulePath
)
```

**Why CmdletBinding?**
1. **Common Parameters**: Enables `-Verbose`, `-Debug`, `-ErrorAction`, `-WarningAction`, `-InformationAction`, `-ErrorVariable`, `-WarningVariable`, `-OutVariable`, `-OutBuffer`, `-PipelineVariable`
2. **Parameter Validation**: Improves parameter binding and validation behavior
3. **ShouldProcess Support**: Allows `-WhatIf` and `-Confirm` when using `SupportsShouldProcess`
4. **Consistency**: Makes functions behave like native cmdlets
5. **Best Practice**: Required by PowerShell style guidelines (PSScriptAnalyzer PSUseCmdletBindingAttribute)

**Advanced Usage**:
```powershell
# Support for -WhatIf and -Confirm
function Remove-TaskCache {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$CachePath
    )
    
    if ($PSCmdlet.ShouldProcess($CachePath, "Remove cache directory")) {
        Remove-Item -Path $CachePath -Recurse -Force
    }
}

# Default parameter set
function Invoke-Task {
    [CmdletBinding(DefaultParameterSetName = 'TaskExecution')]
    param(
        [Parameter(ParameterSetName = 'TaskExecution', Position = 0)]
        [string[]]$Task,
        
        [Parameter(ParameterSetName = 'ListTasks')]
        [switch]$ListTasks
    )
}
```

**Code Review Checklist**:
- [ ] All functions have `[CmdletBinding()]` attribute
- [ ] All scripts (`.ps1` files) have `[CmdletBinding()]` attribute at the top
- [ ] `SupportsShouldProcess` is used for functions that modify state
- [ ] Parameter sets are defined when multiple modes exist
- [ ] Common parameters (`-Verbose`, `-Debug`) are tested and work correctly

**Exceptions** (where CmdletBinding may be omitted):
- **Simple script blocks** in pipeline operations: `Where-Object { }`, `ForEach-Object { }`
- **Task scripts** in `.build/` directory that are invoked via `&` operator (not functions)
- **Legacy scripts** being gradually migrated (should have tracking issue for migration)

**Remember**: CmdletBinding is not just a formality - it fundamentally changes how PowerShell processes your code and enables features users expect from professional PowerShell tools.

### Bicep Starter Package Conventions

The Bicep starter package (`packages/.build-bicep`) follows these conventions:

- **Only `main*.bicep` files are compiled** (e.g., `main.bicep`, `main.dev.bicep`) - see `packages/.build-bicep/Invoke-Build.ps1`
- **Module files in `tests/iac/modules/` are not compiled directly** - they're referenced by main files
- **Compiled `.json` files live alongside `.bicep` sources** - gitignored via pattern in `.gitignore`
- **Infrastructure is in `packages/.build-bicep/tests/iac/`** - example Bicep files used for testing the starter package

These conventions are specific to the Bicep starter package. Other package starters will have their own tool-specific conventions.

### Error Handling Pattern

All task scripts follow this pattern:

```powershell
$success = $true
foreach ($item in $items) {
    # Process item
    if ($LASTEXITCODE -ne 0) {
        $success = $false
    }
}

if (-not $success) {
    Write-Host "✗ Task failed" -ForegroundColor Red
    exit 1
}

Write-Host "✓ Task succeeded" -ForegroundColor Green
exit 0
```

**Critical**: Always use explicit `exit 0` or `exit 1` - bolt.ps1 checks `$LASTEXITCODE` for orchestration.

### Output Formatting Standards

All tasks use consistent color coding:
- **Cyan**: Task headers (`Write-Host "Building..." -ForegroundColor Cyan`)
- **Gray**: Progress/details (`Write-Host "  Processing: $file" -ForegroundColor Gray`)
- **Green**: Success (`✓` checkmark with green)
- **Yellow**: Warnings (`⚠` with yellow)
- **Red**: Errors (`✗` with red)

## Example Package Integration Pattern

### External Tool CLI Pattern

Package starters should check for required external tools before executing. This pattern is demonstrated in the Bicep starter package:

```powershell
# Example: Check for external CLI tool (from Bicep starter package)
$bicepCmd = Get-Command bicep -ErrorAction SilentlyContinue
if (-not $bicepCmd) {
    Write-Error "Bicep CLI not found. Please install: https://aka.ms/bicep-install"
    exit 1
}
```

This pattern applies to any external tool (TypeScript compiler, Python linters, Docker CLI, etc.). See `packages/.build-bicep/Invoke-Build.ps1` for a real-world implementation.

### Bicep CLI Commands (Bicep Starter Package)

The Bicep starter package lint task uses `bicep lint` (not `bicep build --stdout`):

```powershell
# Correct pattern for capturing diagnostics
$output = & bicep lint $file.FullName 2>&1

# Parse bicep lint format: "path(line,col) : Level rule-name: message"
$diagnostics = $output | Where-Object { $_ -match '^\S+\(\d+,\d+\)\s*:\s*(Error|Warning)' }
```

**Why this matters**: `bicep lint` outputs to stdout (not stderr), and format differs from `bicep build`. The `&` call operator is required for proper output capture.

### Format Task Behavior (Bicep Starter Package)

The Bicep starter package format task formats files in-place:

**In-place formatting**: `.\bolt.ps1 format`
- Modifies files directly using `bicep format --outfile`
- Reports which files were formatted
- Always succeeds if bicep format runs without errors
- Use this for fixing formatting issues

**Implementation details**:
```powershell
# In-place mode: format directly
bicep format $file.FullName --outfile $file.FullName
```

## Integration Points

### Git Integration

Core task `check-index` verifies clean git state:
- Checks for uncommitted changes
- Used as dependency for release/deploy tasks
- Fails if `git` not in PATH or not in a repository

### Azure PowerShell Integration

Deployment tasks use **Azure PowerShell (Core)** modules:
```powershell
# Check for Az module availability
$azModule = Get-Module -ListAvailable -Name Az.* | Select-Object -First 1
if (-not $azModule) {
    Write-Error "Azure PowerShell modules not found. Please install: Install-Module -Name Az"
    exit 1
}
```

Install: `Install-Module -Name Az -Scope CurrentUser -Repository PSGallery -Force`

### External Tool Dependency Pattern

Package starters that require external tools should check for availability before executing. See the Bicep starter package for a real-world example:

```powershell
# Pattern for checking external tool availability
$toolCmd = Get-Command <tool-name> -ErrorAction SilentlyContinue
if (-not $toolCmd) {
    Write-Error "<Tool> CLI not found. Please install: <installation-instructions>"
    exit 1
}
```

**Example from Bicep starter package:**
```powershell
$bicepCmd = Get-Command bicep -ErrorAction SilentlyContinue
if (-not $bicepCmd) {
    Write-Error "Bicep CLI not found. Please install: https://aka.ms/bicep-install"
    exit 1
}
```

Install: `winget install Microsoft.Bicep` or https://aka.ms/bicep-install

This pattern should be used by all package starters that depend on external CLI tools.

## Task Outline Feature

The `-Outline` flag provides task visualization without execution:

**Purpose**: Preview dependency trees and execution order before running tasks.

**Implementation**:
- `Show-TaskOutline` function (152 lines) in `bolt.ps1`
- Displays ASCII tree structure (├── └──)
- Shows task descriptions inline
- Calculates deduplicated execution order
- Respects `-Only` flag (shows what would actually execute)
- Handles missing dependencies (shown in red)

**Example Usage**:
```powershell
# Preview build dependencies
.\bolt.ps1 build -Outline

# Output:
# Task execution plan for: build
#
# build (Compiles source files)
# ├── format (Formats source files)
# └── lint (Validates source files)
#
# Execution order:
#   1. format
#   2. lint
#   3. build

# Preview with -Only flag
.\bolt.ps1 build -Only -Outline
# Shows: build only (dependencies skipped)

# Multiple tasks
.\bolt.ps1 format lint build -Outline
# Shows combined execution plan with deduplication
```

**Use Cases**:
- **Debugging**: Understand complex dependency chains
- **Documentation**: Show team members task relationships
- **Planning**: Verify execution order before critical operations
- **Testing**: Preview `-Only` behavior without side effects

## CI/CD Philosophy

**Local-First Principle (90/10 Rule)**: Tasks should run identically locally and in CI pipelines.

- **Same commands**: `.\bolt.ps1 build` works the same locally and in CI
- **No special CI flags**: Avoid `if ($env:CI)` branches unless absolutely necessary
- **Consistent tooling**: Use same tool versions (e.g., Bicep CLI for Bicep starter), same PowerShell modules
- **Deterministic behavior**: Tasks produce same results regardless of environment

**Pipeline-agnostic design**: Tasks work with GitHub Actions, Azure DevOps, GitLab CI, etc.

### GitHub Actions CI

This project includes a CI workflow at `.github/workflows/ci.yml`:

**Configuration**:
- **Platforms**: Ubuntu (Linux) and Windows (matrix strategy)
- **Triggers**: All branch pushes, pull requests to `main`, manual dispatch via `workflow_dispatch`
  - Push builds run on all branches (including topic branches)
  - Duplicate builds prevented when PR is open (only PR build runs)
- **Branch Protection**: Main branch should be protected (requires GitHub settings configuration)

**Pipeline Steps**:
1. **Setup**: Checkout code, verify PowerShell 7.0+
2. **Dependencies**: Install Pester 5.0+ and Bicep CLI (for testing Bicep starter package)
   - Ubuntu: Azure CLI (includes Bicep) via `curl -sL https://aka.ms/InstallAzureCLIDeb`
   - Windows: Bicep via `winget install Microsoft.Bicep`
3. **Core Tests**: Fast tests (~1s, no Bicep required) - `Invoke-Pester -Tag Core`
4. **Bicep Starter Package Tests**: Bicep-dependent tests (~22s) - `Invoke-Pester -Tag Bicep-Tasks`
5. **Test Report**: Generate NUnit XML - `Invoke-Pester -Configuration $config`
6. **Build Pipeline**: Run full pipeline - `pwsh -File bolt.ps1 build`
7. **Verify Artifacts**: Check compiled ARM JSON templates exist

**Artifacts**:
- Test results uploaded as `test-results-ubuntu-latest.xml` and `test-results-windows-latest.xml`
- Retention: 30 days
- Available even if tests fail (`if: always()`)

**Status Badge**:
```markdown
[![CI](https://github.com/motowilliams/bolt/actions/workflows/ci.yml/badge.svg)](https://github.com/motowilliams/bolt/actions/workflows/ci.yml)
```

**Example for other CI platforms**:
```yaml
# Azure DevOps, GitLab CI, etc.
- name: Build
  run: pwsh -File bolt.ps1 build
  
- name: Test
  run: |
    Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -Scope CurrentUser
    Invoke-Pester -Output Detailed
  shell: pwsh
```

### GitHub Actions Release

This project includes a release workflow at `.github/workflows/release.yml`:

- **Triggers**: Git tag pushes matching `v*` pattern (e.g., `v0.1.0`, `v1.0.0-beta`), manual dispatch
  - Production releases: `v1.0.0`, `v2.1.3`, etc.
  - Pre-releases: `v1.0.0-beta`, `v2.0.0-rc1`, etc.
- **Platform**: Ubuntu (Linux) only for consistent release builds
- **Pipeline**: Version extraction → Changelog validation → Release package building → Version stamping → Archive creation → Starter package archives → Release notes → GitHub release
- **Permissions**: `contents: write` (required for creating GitHub releases)
- **Release Assets**: `Bolt-{version}.zip` (holds `bolt.ps1`, the settings files and the docs), starter package zips, and SHA256 checksums

See `.github/workflows/release.yml` and `.github/workflows/release.md` for complete workflow configuration and documentation.

### Workflow Documentation Synchronization

When you change a workflow in `.github/workflows/*.yml`, update its `.md` file in the same PR. Nothing enforces this: no CI step checks it and nothing comments on the PR, so a missed update has to be caught in review.

**Current pairs**:
- `.github/workflows/ci.yml` and `.github/workflows/ci.md` (prompt: `.github/prompts/document.ci.workflow.prompt.md`)
- `.github/workflows/release.yml` and `.github/workflows/release.md` (prompt: `.github/prompts/document.release.workflow.prompt.md`)
- `.github/workflows/worker.yml` has neither a `.md` nor a prompt yet. This is a known gap.

**New workflows**: add `.github/workflows/<name>.md` and `.github/prompts/document.<name>.workflow.prompt.md`.

**After you change a workflow**: tell the user the matching `.md` needs updating, and offer to do it.

## Known Limitations & Quirks

1. **PowerShell 7.0+ required** - uses modern syntax features
   - `#Requires -Version 7.0` directive enforced
   - Uses `using namespace` syntax
   - Ternary operator `? :` in some expressions
   
2. **Tab completion needs `.\bolt.ps1` to have run once** - it registers the completer for the session. After that, new tasks in `.build/` complete without a restart
   - The completer re-discovers tasks on every Tab; it caches nothing
   
3. **Variable naming in tasks** - avoid using `$Task` variable name in task scripts
   - Collides with bolt.ps1's `-Task` parameter in some contexts
   - Use descriptive names like `$currentTask`, `$taskName`, etc.

## Troubleshooting Common Issues

### Task Not Found or Tab Completion Not Working

**Problem**: New task not appearing in `-ListTasks` or tab completion not working.

**Solutions**:
1. **Verify task metadata format**:
   ```powershell
   # First 30 lines must contain properly formatted metadata
   # TASK: taskname
   # DESCRIPTION: Task description
   # DEPENDS: dependency1, dependency2
   ```

2. **Run `.\bolt.ps1` once in this session** - it registers the completer. New tasks then complete without a restart
   ```powershell
   .\bolt.ps1 -ListTasks
   ```

3. **Check file naming** - Must follow `Invoke-*.ps1` pattern
   ```powershell
   # ✅ CORRECT
   .build/Invoke-Deploy.ps1
   
   # ❌ INCORRECT
   .build/deploy.ps1
   ```

### External Tool Not Found

**Problem**: Tasks fail with "Tool CLI not found" error (e.g., Bicep CLI for Bicep starter package).

**Solution**: Install the required tool for your package starter
```powershell
# Example for Bicep starter package:
# Windows
winget install Microsoft.Bicep

# Linux/macOS
# See: https://aka.ms/bicep-install

# For other package starters, see packages/README.md for tool requirements
```

### Tests Failing with Pester Errors

**Problem**: Pester tests fail or Pester module not found.

**Solution**: Install Pester 5.0+
```powershell
Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -Scope CurrentUser
```

### Task Execution Fails with Exit Code Error

**Problem**: Task completes but shows failure or wrong exit code.

**Solution**: Ensure explicit exit codes in task scripts
```powershell
# Always end task scripts with explicit exit
exit 0  # Success
exit 1  # Failure
```

### Cross-Platform Path Issues

**Problem**: Tasks work on Windows but fail on Linux/macOS.

**Solution**: Use `Join-Path` for all path construction
```powershell
# ✅ CORRECT - Cross-platform
$path = Join-Path $PSScriptRoot "subfolder" "file.txt"

# ❌ INCORRECT - Windows-only
$path = "$PSScriptRoot\subfolder\file.txt"
```

### Dependency Loop or Circular Dependency

**Problem**: Task execution fails with circular dependency error.

**Solution**: Review task dependencies in `.build/` files
```powershell
# Check dependency chain with -Outline
.\bolt.ps1 taskname -Outline

# Verify no task depends on itself directly or indirectly
# Example: build → lint → format → build (CIRCULAR!)
```

## Testing & Validation

### Pester Testing Framework

This project uses **Pester** for PowerShell testing. The test suite is organized with separate locations for core and module-specific tests:

**Test Structure**: the full list of test files, their tags and what each needs is in [docs/testing.md](../docs/testing.md) and [.github/workflows/ci.md](workflows/ci.md). Mock tasks live in `tests/fixtures/`. The Bicep package carries its own tests under `packages/.build-bicep/tests/`.

**Running tests**:
```powershell
Invoke-Pester                      # Run all tests (auto-discovers *.Tests.ps1)
Invoke-Pester -Output Detailed     # With detailed output
Invoke-Pester -Path tests/bolt.Tests.ps1  # Run specific test file

# Use tags for targeted testing
Invoke-Pester -Tag Core            # Only core orchestration tests (fast, ~1s)
Invoke-Pester -Tag Security        # Only security validation tests (fast, ~1s)
Invoke-Pester -Tag Bicep-Tasks     # Only Bicep task tests (slower, ~22s)
```

**Test Tags**:
- **`Core`** - Tests bolt.ps1 orchestration, fast, no external dependencies
- **`Security`** - Tests all security features (security validation + RFC 9116 + logging + output validation)
- **`Bicep-Tasks`** - Tests Bicep task implementation, slower, requires Bicep CLI

**Test Coverage**:

1. **Core Orchestration Tests** (`tests/bolt.Tests.ps1`):
   - Script validation (syntax, PowerShell version)
   - Task listing (`-ListTasks`, `-Help`)
   - Task discovery from `.build/` and test fixtures
   - Filename fallback for tasks without metadata (handles Invoke-Verb-Noun.ps1 patterns)
   - Task execution (single, multiple, with dependencies)
   - Dependency resolution and `-Only` flag
   - New task creation (`-NewTask`)
   - Error handling for invalid tasks
   - Parameter validation (comma/space-separated)
   - Documentation consistency
   - **Uses `-TaskDirectory 'tests/fixtures'` to test with mock tasks**

2. **Security Validation Tests** (`tests/security/Security.Tests.ps1`):
   - Path traversal protection (absolute paths, parent directory references)
   - Command injection prevention (semicolons, pipes, backticks)
   - PowerShell injection prevention (special characters, variables, command substitution)
   - Input sanitization and validation
   - Error handling security (secure failure modes)

3. **Bicep Task Tests** (`packages/.build-bicep/tests/Tasks.Tests.ps1`):
   - Format task: structure, metadata, aliases
   - Lint task: structure, metadata, dependencies
   - Build task: structure, metadata, dependency chain

4. **Bicep Integration Tests** (`packages/.build-bicep/tests/Integration.Tests.ps1`):
   - Format Bicep files (requires Bicep CLI)
   - Lint Bicep files (requires Bicep CLI)
   - Build Bicep files (requires Bicep CLI)
   - Full build pipeline with dependencies

5. **Test Fixtures** (`tests/fixtures/`):
   - `Invoke-MockSimple.ps1` - No dependencies
   - `Invoke-MockWithDep.ps1` - Single dependency
   - `Invoke-MockComplex.ps1` - Multiple dependencies
   - `Invoke-MockFail.ps1` - Intentional failure

**Test Architecture Pattern:**
```powershell
# Tests use -TaskDirectory parameter to reference fixtures directly
$result = Invoke-Bolt -Arguments @('mock-simple') `
                      -Parameters @{ TaskDirectory = 'tests/fixtures'; Only = $true }

# This achieves clean separation:
# - No test-specific code in bolt.ps1
# - Tests explicitly declare fixture location
# - No file copying or temporary directories needed
```

### Validation Strategy

- **Exit codes**: CI/CD integration via `$LASTEXITCODE` (0=success, 1=failure)
- **Pester tests**: Unit and integration tests (see [docs/testing.md](../docs/testing.md))
- **NUnit XML output**: `TestResults.xml` for CI/CD pipeline integration
- **Bicep validation**: lint task catches syntax errors
- **Local-first principle**: Tasks run identically locally and in CI (90/10 rule)
- **Direct testing**: Use `Invoke-Pester` to test the Bolt orchestrator itself
- **PSScriptAnalyzer**: Always use project settings when running analysis
  ```powershell
  Invoke-ScriptAnalyzer -Path "bolt.ps1" -Settings ".vscode/PSScriptAnalyzerSettings.psd1"
  ```

## VS Code Integration

### Tasks Integration

Pre-configured VS Code tasks in `.vscode/tasks.json`:

**Build Tasks:**
```json
{
  "label": "Bolt: Build",       // Default build task (Ctrl+Shift+B)
  "label": "Bolt: Format",      // Format Bicep files
  "label": "Bolt: Lint",        // Validate Bicep files
  "label": "Bolt: List Tasks"   // Show available tasks
}
```

**Test Tasks:**
```json
{
  "label": "Test: All",         // Default test task (Ctrl+Shift+P → Run Test Task)
  "label": "Test: Core (Fast)", // Only core orchestration tests (~1s)
  "label": "Test: Tasks"        // Only task validation tests (~22s)
}
```

**Usage**: 
- Press `Ctrl+Shift+B` to run the default build task
- Press `Ctrl+Shift+P` → "Tasks: Run Task" to select any task
- Press `Ctrl+Shift+P` → "Tasks: Run Test Task" to select test tasks

**Adding new tasks**: When creating tasks in `.build/`, add corresponding VS Code tasks for IDE integration:

```json
{
  "label": "Bolt: YourTask",
  "type": "shell",
  "command": "pwsh",
  "args": ["-File", "${workspaceFolder}/bolt.ps1", "yourtask"]
}
```

### EditorConfig

The project uses `.editorconfig` for consistent code formatting:

- **PowerShell (*.ps1)**: 4 spaces indentation
- **Bicep (*.bicep)**: 2 spaces indentation  
- **JSON (*.json)**: 2 spaces indentation
- **UTF-8 encoding**, LF line endings, trim trailing whitespace

**Applies automatically** with EditorConfig-compatible editors (VS Code, Visual Studio, etc.)

## Changelog Maintenance

The CHANGELOG rules, the release preparation steps and the post-release checks are in [`AGENTS.md`](../AGENTS.md) section 8. The format is [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); read the top of `CHANGELOG.md` for the current style.

## Quick Reference

```powershell
# Common tasks
.\bolt.ps1 -ListTasks              # List all available tasks
.\bolt.ps1 -Help                   # Same as -ListTasks
.\bolt.ps1 -ShowVersion            # Print the Bolt version (a checkout prints 0.0.0-dev)
.\bolt.ps1 build                   # Full pipeline (format → lint → build)
.\bolt.ps1 build -Outline          # Preview execution plan (no execution)
.\bolt.ps1 build -Only             # Build only (skip format/lint)
.\bolt.ps1 build -Only -Outline    # Preview what -Only would do
.\bolt.ps1 format lint             # Multiple tasks (space-separated)
.\bolt.ps1 format,lint             # Multiple tasks (comma-separated)
.\bolt.ps1 format lint build -Only # Multiple tasks without deps

# Testing with Pester
Invoke-Pester                      # Run all tests
Invoke-Pester -Tag Core            # Only orchestration tests (~1s)
Invoke-Pester -Tag Security        # Only security tests (~10s)
Invoke-Pester -Tag Bicep-Tasks     # Only Bicep task tests (~22s)
Invoke-Pester -Output Detailed     # With detailed output

# Creating new tasks
.\bolt.ps1 -NewTask deploy         # Create new task file in .build/
.\bolt.ps1 -NewTask validate -TaskDirectory "custom" # Create in custom dir

# Task discovery
Get-ChildItem .build               # See all project tasks
Select-String "# TASK:" .build/*.ps1  # See task names

# Manifest generation (standalone tools for any module)
.\infra\generate-manifest.ps1 -ModulePath "MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Build,DevOps"
.\infra\generate-manifest-docker.ps1 -ModulePath "MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Build,DevOps"

# VS Code shortcuts
Ctrl+Shift+B                       # Run default build task
Ctrl+Shift+P > Tasks: Run Task     # Select any task
Ctrl+Shift+P > Tasks: Run Test Task # Select test task
```

## Related Files

### Documentation
- `README.md` - Project overview and quick start guide
- `IMPLEMENTATION.md` - Feature documentation and examples
- `CONTRIBUTING.md` - Contribution guidelines and task development patterns
- `CHANGELOG.md` - Version history and release notes

### Source Code
- `bolt.ps1` - Main orchestrator (task discovery, dependency resolution, execution)
- `infra/generate-manifest.ps1` - standalone PowerShell module manifest generator (analyzes a module, creates a .psd1 file)
- `infra/generate-manifest-docker.ps1` - Docker wrapper for containerized manifest generation
- `.build/Invoke-*.ps1` - User-customizable task templates (placeholders)
- `packages/.build-bicep/Invoke-*.ps1` - Bicep task implementations (format, lint, build)

### Testing
- `tests/bolt.Tests.ps1` - Core Bolt orchestration tests (uses mock fixtures, tag: `Core`)
- `tests/security/Security.Tests.ps1` - Security validation tests (P0 fixes, tag: `Security`)
- `tests/security/SecurityTxt.Tests.ps1` - RFC 9116 compliance tests (tag: `SecurityTxt`, `Operational`)
- `tests/security/SecurityLogging.Tests.ps1` - Security event logging tests (tag: `SecurityLogging`, `Operational`)
- `tests/security/OutputValidation.Tests.ps1` - Output sanitization tests (tag: `OutputValidation`, `Security`)
- `packages/.build-bicep/tests/Tasks.Tests.ps1` - Bicep task validation tests (tag: `Bicep-Tasks`)
- `packages/.build-bicep/tests/Integration.Tests.ps1` - End-to-end Bicep integration tests (tag: `Bicep-Tasks`)
- `tests/fixtures/Invoke-Mock*.ps1` - Mock tasks for testing Bolt without external dependencies

### Infrastructure
- `packages/.build-bicep/tests/iac/main.bicep` - Example infrastructure template for testing
- `packages/.build-bicep/tests/iac/modules/*.bicep` - Example infrastructure modules (App Service, SQL)
- `packages/.build-bicep/tests/iac/*.parameters.json` - Example parameter files

### Configuration
- `.vscode/tasks.json` - VS Code task definitions
- `.editorconfig` - Editor formatting rules
- `.vscode/extensions.json` - Recommended VS Code extensions
- `.vscode/settings.json` - Workspace settings
