# Bolt! - Implementation Summary

> **Bolt** - Lightning-fast PowerShell! ⚡

## ✅ Fully Implemented Features

### 1. Core Build System (`bolt.ps1`)
- **Task Discovery**: Automatically finds tasks in `.build/` directory (or custom directory via `-TaskDirectory`)
- **Dependency Resolution**: Executes dependencies before main tasks
- **Tab Completion**: Task names auto-complete in PowerShell (respects `-TaskDirectory`; `bolt.ps1` registers the completer when it runs once in a session)
- **Metadata Support**: Tasks defined via comment-based metadata
- **Circular Dependency Prevention**: Tracks executed tasks
- **Exit Code Handling**: Properly propagates errors
- **Parameterized Task Directory**: Use `-TaskDirectory` to specify custom task locations
- **Task Outline**: Preview dependency trees with `-Outline` flag (no execution)
- **One Script**: Bolt is the single file `bolt.ps1`, run from the project root (ADR 0009). There is no PowerShell module
- **Parameter Sets**: PowerShell parameter sets provide validated operation modes (Help, TaskExecution, ListTasks, CreateTask, ListVariables, AddVariable, RemoveVariable)
- **Configuration Variables**: Project-level variables via `bolt.settings.json` auto-injected as `$BoltConfig` into all tasks
- **Variable Management**: CLI commands to list, add, and remove variables:
  - `-ListVariables`: Display all built-in and user-defined variables
  - `-AddVariable <Name> <Value>`: Add or update a configuration variable
  - `-RemoveVariable <Name>`: Remove a configuration variable
- **Config Caching**: Configuration cached per-invocation and invalidated on add/remove for fast multi-task execution
- **Upward Config Search**: `bolt.settings.json` is found by searching upward from the task directory to the project root


### 2. Golang Starter Package Tasks

The Golang starter package (`packages/.build-golang`) provides Go application development tasks:

#### **Format Task** (`.\bolt.ps1 format` or `.\bolt.ps1 fmt`)
- Formats all Go files using `go fmt`
- Recursively finds all `.go` files in project
- Shows per-file formatting status
- Returns exit code 1 if formatting fails

#### **Lint Task** (`.\bolt.ps1 lint`)
- Validates Go code using `go vet`
- Detects common coding mistakes and potential bugs
- Returns exit code 1 if linting fails

#### **Test Task** (`.\bolt.ps1 test`)
- Runs Go tests using `go test`
- Depends on: `format`, `lint`
- Shows test results and coverage
- Returns exit code 1 if tests fail

#### **Build Task** (`.\bolt.ps1 build`)
- **Dependencies**: `format`, `lint`, `test` (auto-executed first)
- Compiles Go application to binary
- Outputs to `bin/` directory
- Returns exit code 1 if build fails


### 3. Terraform Starter Package Tasks

The Terraform starter package (`packages/.build-terraform`) provides Infrastructure-as-Code tasks for Terraform workflows:

#### **Format Task** (`.\bolt.ps1 format` or `.\bolt.ps1 fmt`)
- Formats all Terraform files using `terraform fmt -recursive`
- Recursively finds all `.tf` files
- Shows per-file formatting status
- **Docker Fallback**: Automatically uses `hashicorp/terraform:latest` if Terraform CLI not installed
- Returns exit code 1 if formatting fails

**Example Output:**
```
Formatting Terraform files...
Found 3 Terraform file(s)

  Formatting directory: .\infrastructure
  ✓ Format successful
  ...
✓ Successfully formatted files in 1 director(ies)
```

#### **Validate Task** (`.\bolt.ps1 validate`)
- Validates Terraform configuration syntax
- Runs `terraform init -backend=false` before validation
- Detects syntax errors and configuration issues
- **Docker Fallback**: Uses Docker container if Terraform CLI not available
- Returns exit code 1 if validation fails

**Example Output:**
```
Validating Terraform configuration...
Found 3 Terraform file(s) to validate

  Validating module: .\infrastructure
    Initializing...
    ✓ Initialization successful
    Validating...
    ✓ Validation passed
✓ Terraform validation successful
```

#### **Plan Task** (`.\bolt.ps1 plan`)
- **Dependencies**: `format`, `validate` (auto-executed first)
- Generates Terraform execution plan
- Saves plan to `terraform.tfplan` file
- Shows resource changes (create, update, delete)
- Returns exit code 1 if plan generation fails

**Example Output:**
```
Generating Terraform execution plan...
Found 3 Terraform file(s)

  Planning module: .\infrastructure
    Initializing...
    ✓ Initialization successful
    Generating plan...
    ✓ Plan generated: terraform.tfplan
✓ Terraform plan generation successful
```

#### **Apply Task** (`.\bolt.ps1 apply` or `.\bolt.ps1 deploy`)
- **Dependencies**: `format`, `validate`, `plan` (auto-executed first)
- Applies Terraform changes from `terraform.tfplan`
- Includes 5-second safety delay with warning
- Creates/updates/destroys infrastructure
- Returns exit code 1 if apply fails

**Safety Warning:**
```
⚠️  WARNING: About to apply Terraform changes!
⚠️  This will modify real infrastructure.
⚠️  Waiting 5 seconds... (Ctrl+C to cancel)
```

#### **Docker Fallback Support**
All Terraform tasks automatically detect and use Docker when Terraform CLI is not installed:
- Uses `hashicorp/terraform:latest` Docker image
- Volume mounts working directory for file access
- Cross-platform support (Linux, macOS, Windows with Linux containers)
- Transparent fallback - no configuration required

**Note**: Windows Docker Desktop must be configured for Linux containers to use Docker fallback.

#### **Test Suite**
Comprehensive Pester test suite for Terraform starter package:
- **Task Validation Tests** (`packages/.build-terraform/tests/Tasks.Tests.ps1`)
  - Task file structure and syntax
  - Metadata validation (TASK, DESCRIPTION, DEPENDS)
  - Dependency declarations
  - Tool availability checks
- **Integration Tests** (`packages/.build-terraform/tests/Integration.Tests.ps1`)
  - Format task execution
  - Validate task execution
  - Plan task execution
  - Apply task metadata
- **Example Configuration** (`packages/.build-terraform/tests/tf/main.tf`)
  - Sample Terraform configuration for testing

Run tests with: `Invoke-Pester -Tag Terraform-Tasks`


### 4. Bicep Starter Package Tasks

The Bicep starter package (`packages/.build-bicep`) provides infrastructure-as-code tasks:

#### **Format Task** (`.\bolt.ps1 format` or `.\bolt.ps1 fmt`)
- Formats all Bicep files using `bicep format`
- Recursively finds all `.bicep` files in `tests/iac/` directory
- Shows per-file formatting status
- Returns exit code 1 if formatting fails

**Example Output:**
```
Formatting Bicep files...
Found 4 Bicep file(s)

  Formatting: .\iac\main.bicep
  ✓ .\iac\main.bicep formatted
  ...
✓ Successfully formatted 4 Bicep file(s)
```

#### **Lint Task** (`.\bolt.ps1 lint`)
- Validates all Bicep files for syntax errors
- Runs Bicep linter using `bicep lint`
- Detects and reports errors and warnings
- Shows detailed error messages with file locations
- Returns exit code 1 if linting fails

**Example Output:**
```
Linting Bicep files...
Found 4 Bicep file(s) to validate

  Linting: .\iac\main.bicep
    ✓ No issues found
  ...

Lint Summary:
  Files checked: 4
✓ All Bicep files passed linting with no issues!
```

#### **Build Task** (`.\bolt.ps1 build`)
- **Dependencies**: `format`, `lint` (auto-executed first)
- Compiles Bicep files to ARM JSON templates
- Only compiles `main*.bicep` files (not modules)
- Outputs `.json` files next to `.bicep` files
- Returns exit code 1 if compilation fails

**Example Output:**
```
Dependencies for 'build': format, lint

Executing dependency: format
[... format output ...]

Executing dependency: lint
[... lint output ...]

Building Bicep templates...
  Compiling: main.bicep -> main.json
  ✓ main.bicep compiled successfully

✓ All Bicep files compiled successfully!
```

#### **Test Suite** (`Invoke-Pester`)
- Comprehensive Pester test suite for Bolt build system
- Located in `tests/bolt.Tests.ps1`
- Requires Pester 5.0+: `Install-Module -Name Pester -MinimumVersion 5.0.0`
- Tests task discovery, execution, dependencies, and error handling
- Generates NUnit XML test results for CI/CD integration
- Returns exit code 1 if any tests fail

**Test Coverage:**
- Script validation (syntax, PowerShell version)
- Task listing and help functionality
- Task discovery from `.build/` and `tests/` directories
- Single and multiple task execution
- Dependency resolution and `-Only` flag
- Parameter validation (comma/space-separated)
- New task creation with `-NewTask`
- Error handling for invalid tasks
- Bicep CLI integration (format, lint, build)

**Example Output:**
```
Running Pester tests...

Pester v5.7.1
Running tests from 'C:\...\bolt.Tests.ps1'
Describing Bolt Core Functionality
 Context Script Validation
   [+] Should exist 3ms
   [+] Should have valid PowerShell syntax 4ms
   ...

Test Summary:
  Total:  24
  Passed: 15
  Failed: 0
  Skipped: 3

✓ All tests passed!
```


### 5. Azure Infrastructure (Bicep)

Created a complete Azure infrastructure setup for testing:

**Files:**
- `tests/iac/main.bicep` - Main deployment template
- `tests/iac/modules/app-service-plan.bicep` - App Service Plan
- `tests/iac/modules/web-app.bicep` - ASP.NET Core 8.0 Web App
- `tests/iac/modules/sql-server.bicep` - SQL Server + Database
- `tests/iac/main.parameters.json` - Production parameters
- `tests/iac/main.dev.parameters.json` - Development parameters

**What Gets Deployed:**
- Linux App Service Plan
- ASP.NET Core 8.0 Web App (HTTPS only, TLS 1.2+)
- Azure SQL Server with Basic tier database
- Firewall rules for Azure services
- Secure connection strings

### 6. Error Detection

The system properly detects and reports errors:

✅ **Syntax Errors**: Invalid Bicep syntax caught by linter
✅ **Format Issues**: Unformatted files detected in check mode
✅ **Compilation Errors**: Failed builds return non-zero exit codes
✅ **Dependency Failures**: Build stops if lint/format fails

### 7. Module Manifest Generation

Two standalone tools in `infra/` create PowerShell module manifests for any PowerShell module. They are not part of Bolt itself, and the release package does not use them:

#### **Generate Manifest Script** (`infra/generate-manifest.ps1`)
- Analyzes existing PowerShell modules (`.psm1` files or directories)
- Automatically discovers exported functions, cmdlets, and aliases
- Generates properly formatted `.psd1` manifest files
- Includes Git repository integration for automatic URI inference
- Cross-platform support (Windows, Linux, macOS)
- Validation with fallback error handling

**Features:**
- **Input Flexibility**: Accepts both `.psm1` files and module directories
- **Automatic Discovery**: Imports module to analyze exports
- **Git Integration**: Infers ProjectUri from `git config --get remote.origin.url`
- **Validation**: Tests generated manifests using `Test-ModuleManifest`
- **Metadata Creation**: Generates GUID, copyright, description, and tags

#### **Docker Wrapper** (`infra/generate-manifest-docker.ps1`)
- Containerized manifest generation using `mcr.microsoft.com/powershell:latest`
- Isolated execution prevents host system pollution
- Perfect for CI/CD pipelines and automated builds
- Consistent cross-platform results
- Volume mounting for workspace access

**Usage Examples:**
```powershell
# Local manifest generation
.\infra\generate-manifest.ps1 -ModulePath "MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Build,DevOps"

# Docker-based generation
.\infra\generate-manifest-docker.ps1 -ModulePath "MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Build,DevOps"

# With additional metadata
.\infra\generate-manifest.ps1 -ModulePath "MyModule/MyModule.psm1" -ModuleVersion "3.0.0" -Tags "Build,Task" -ProjectUri "https://github.com/owner/repo"
```

**Architecture:**
- **Separation of Concerns**: Manifest generation is separate from Bolt, which ships as one script
- **CI/CD Ready**: Docker wrapper provides consistent containerized execution
- **Validation**: Multiple validation layers ensure manifest correctness

### 8. Configuration Variable System

Project-level configuration management with automatic injection into task contexts:

#### **Configuration File** (`bolt.settings.json`)
- JSON-based configuration file in project root
- Discovered via upward directory search (same as `.build/` folder)
- Supports nested values with dot notation (e.g., `Azure.SubscriptionId`)
- Auto-created when using `-AddVariable` if it doesn't exist
- Schema available in `bolt.settings.schema.json` for IDE validation
- Example configuration in `bolt.settings.example.json`

**Example `bolt.settings.json`:**
```json
{
  "SourcePath": "src",
  "Environment": "dev",
  "Azure": {
    "SubscriptionId": "00000000-0000-0000-0000-000000000000",
    "ResourceGroup": "rg-myapp-dev"
  }
}
```

#### **Variable Management CLI**
Three dedicated parameter sets for managing configuration:

**List Variables:**
```powershell
.\bolt.ps1 -ListVariables

# Output:
# Bolt Configuration Variables
#
# Built-in Variables:
#   ProjectRoot = C:\projects\myapp
#   TaskDirectory = .build
#   TaskDirectoryPath = C:\projects\myapp\.build
#   TaskName =
#   TaskScriptRoot =
#   GitRoot = C:/projects/myapp
#   GitBranch = main
#   Colors = @{ Header = Blue }
#
# User-Defined Variables:
#   SourcePath = src
#   Environment = dev
#   Azure.SubscriptionId = 00000000-0000-0000-0000-000000000000
#   Azure.ResourceGroup = rg-myapp-dev
```

**Add/Update Variables:**
```powershell
# Add a simple variable
.\bolt.ps1 -AddVariable -Name "SourcePath" -Value "src"

# Add a nested variable (creates nested structure)
.\bolt.ps1 -AddVariable -Name "Azure.SubscriptionId" -Value "00000000-0000-0000-0000-000000000000"

# Update existing variable (same command)
.\bolt.ps1 -AddVariable -Name "Environment" -Value "staging"

# Output:
# Adding variable: SourcePath = src
# Variable 'SourcePath' set to 'src'
# ✓ Variable 'SourcePath' added successfully
#   Run '.\bolt.ps1 -ListVariables' to see all variables
```

**Remove Variables:**
```powershell
# Remove a variable
.\bolt.ps1 -RemoveVariable -VariableName "OldSetting"

# Remove a nested variable
.\bolt.ps1 -RemoveVariable -VariableName "Azure.OldProperty"

# Output:
# Removing variable: OldSetting
# Variable 'OldSetting' removed
# ✓ Variable 'OldSetting' removed successfully
#   Run '.\bolt.ps1 -ListVariables' to see remaining variables
```

#### **Automatic Config Injection**

All tasks automatically receive a `$BoltConfig` variable containing:

**Built-in Variables** (always available):
- `ProjectRoot`: Absolute path to project root directory
- `TaskDirectory`: Name of task directory (e.g., ".build")
- `TaskDirectoryPath`: Absolute path to task directory
- `TaskName`: Current task name being executed
- `TaskScriptRoot`: Directory containing the current task script
- `GitRoot`: Git repository root (if in a git repo)
- `GitBranch`: Current git branch (if in a git repo)
- `Colors`: Hashtable with color theme (e.g., `$BoltConfig.Colors.Header`)

**User-Defined Variables** (from `bolt.settings.json`):
- All variables from configuration file
- Accessed via property access: `$BoltConfig.YourVariable`
- Nested values via dot notation: `$BoltConfig.Azure.SubscriptionId`

**Task Usage Example:**
```powershell
# .build/Invoke-Deploy.ps1
# TASK: deploy
# DESCRIPTION: Deploy infrastructure to Azure

# Access built-in variables
Write-Host "Project Root: $($BoltConfig.ProjectRoot)" -ForegroundColor Cyan
Write-Host "Task Directory: $($BoltConfig.TaskDirectory)" -ForegroundColor Gray

# Access user-defined variables
$sourcePath = Join-Path $BoltConfig.ProjectRoot $BoltConfig.SourcePath
$subscriptionId = $BoltConfig.Azure.SubscriptionId
$resourceGroup = $BoltConfig.Azure.ResourceGroup

Write-Host "Deploying from: $sourcePath" -ForegroundColor Cyan
Write-Host "Subscription: $subscriptionId" -ForegroundColor Gray
Write-Host "Resource Group: $resourceGroup" -ForegroundColor Gray

# Your deployment logic here

exit 0
```

#### **Configuration Caching**

- Configuration is cached per bolt.ps1 invocation for performance
- Cache automatically invalidated when using `-AddVariable` or `-RemoveVariable`
- Multi-task executions in a single run share the cached config
- Each new bolt.ps1 invocation starts with a fresh cache

**Performance Benefits:**
- Avoids repeated file I/O and JSON parsing
- Enables fast multi-task execution (e.g., `.\bolt.ps1 format lint build`)
- No performance penalty for tasks that don't use config

**Cache Invalidation:**
```powershell
# Cache is automatically cleared after these operations:
.\bolt.ps1 -AddVariable -Name "Setting" -Value "value"      # Cache invalidated
.\bolt.ps1 -RemoveVariable -VariableName "Setting"           # Cache invalidated

# Fresh cache on each invocation:
.\bolt.ps1 build                               # Loads config, caches it
.\bolt.ps1 format lint                         # New invocation, fresh cache
```

#### **Bicep Starter Package Integration**

All Bicep starter package tasks (`format`, `lint`, `build`) have been refactored to use `$BoltConfig`:

```powershell
# Before: Hardcoded paths
$iacPath = Join-Path $PSScriptRoot ".." "tests" "iac"

# After: Configuration-driven
$iacPath = Join-Path $BoltConfig.ProjectRoot $BoltConfig.IacPath

# Fallback to default if not configured
if (-not $BoltConfig.IacPath) {
    $iacPath = Join-Path $BoltConfig.ProjectRoot "tests" "iac"
}
```

This makes the tasks portable and reusable across different projects by simply changing `bolt.settings.json`.

## Usage Examples

```powershell
# List all available tasks
.\bolt.ps1 -ListTasks
.\bolt.ps1 -Help

# Manage configuration variables
.\bolt.ps1 -ListVariables
.\bolt.ps1 -AddVariable -Name "SourcePath" -Value "src"
.\bolt.ps1 -AddVariable -Name "Azure.SubscriptionId" -Value "00000000-0000-0000-0000-000000000000"
.\bolt.ps1 -RemoveVariable -VariableName "OldSetting"

# Preview task execution plan (no execution)
.\bolt.ps1 build -Outline

# Format source files
.\bolt.ps1 format

# Lint/validate source files
.\bolt.ps1 lint

# Full build (format → lint → compile)
.\bolt.ps1 build

# Run test suite directly with Pester
Invoke-Pester

# With detailed output
Invoke-Pester -Output Detailed

# Skip dependencies
.\bolt.ps1 build -Only

# Preview what -Only would do
.\bolt.ps1 build -Only -Outline

# Use task aliases
.\bolt.ps1 fmt           # Same as format
.\bolt.ps1 check         # Check git index

# Use custom task directory
.\bolt.ps1 -TaskDirectory "infra-tasks" -ListTasks
.\bolt.ps1 deploy -TaskDirectory "deployment"

# Create new task in custom directory
.\bolt.ps1 -NewTask validate -TaskDirectory "validation"
```

## Task Outline Feature

The `-Outline` flag visualizes task dependency trees without execution:

**Example Output:**
```
PS> .\bolt.ps1 build -Outline

Task execution plan for: build

build (Compiles source files)
├── format (Formats source files)
└── lint (Validates source files)

Execution order:
  1. format
  2. lint
  3. build
```

**With `-Only` flag:**
```
PS> .\bolt.ps1 build -Only -Outline

Task execution plan for: build
(Dependencies will be skipped with -Only flag)

build (Compiles source files)
(Dependencies skipped: format, lint)

Execution order:
  1. build
```

**Multiple tasks:**
```
PS> .\bolt.ps1 format lint build -Outline

Task execution plan for: format, lint, build

format (Formats source files)

lint (Validates source files)

build (Compiles source files)
├── format (Formats source files)
└── lint (Validates source files)

Execution order:
  1. format
  2. lint
  3. build
```

**Benefits:**
- Debug complex dependency chains
- Document task relationships for team members
- Verify execution order before running
- Test `-Only` flag behavior without side effects

## Task Validation Feature

The `-ValidateTasks` flag checks all task files for metadata compliance and proper structure without executing them.

### What It Validates

1. **TASK Metadata**
   - Checks if `# TASK:` header exists
   - Validates task name format (lowercase alphanumeric + hyphens only)
   - Enforces 50 character limit for task names
   - Detects filename fallback usage

2. **DESCRIPTION Metadata**
   - Checks if `# DESCRIPTION:` header exists
   - Flags placeholder descriptions ("TODO", "Add description")
   - Warns about empty descriptions

3. **DEPENDS Metadata**
   - Checks if `# DEPENDS:` header exists
   - Header can be empty (no dependencies) but must be present

4. **Exit Codes**
   - Verifies task has explicit `exit 0` or `exit 1` statement
   - Prevents implicit success/failure behavior

### Example Output

**Validating default .build directory:**
```powershell
PS> .\bolt.ps1 -ValidateTasks

Task Validation Report
================================================================================

File: Invoke-Build.ps1 | Task: build | ✓ PASS
  TASK: ✓
  DESCRIPTION: ✓ (Compiles Bicep files to ARM JSON templates...)
  DEPENDS: ✓ (format, lint)
  Exit Code: ✓

File: Invoke-Format.ps1 | Task: format | ⚠ WARN
  TASK: ✓
  DESCRIPTION: ✓ (TODO: Add description for this task...)
  DEPENDS: ✓
  Exit Code: ✓
  Issue: Description is placeholder or empty

File: Invoke-Lint.ps1 | Task: lint | ⚠ WARN
  TASK: ✓
  DESCRIPTION: ✗
  DEPENDS: ✗
  Exit Code: ✓
  Issue: Missing DESCRIPTION metadata
  Issue: Missing DEPENDS metadata

================================================================================
Summary: 3 task file(s) validated
  ✓ Pass: 1  ⚠ Warnings: 2  ✗ Failures: 0
```

**Validating custom directory:**
```powershell
PS> .\bolt.ps1 -ValidateTasks -TaskDirectory "infra-tasks"

Task Validation Report
================================================================================

File: Invoke-Deploy.ps1 | Task: deploy | ✗ FAIL
  TASK: ✓
  DESCRIPTION: ✓ (Deploys infrastructure to Azure...)
  DEPENDS: ✓ (build)
  Exit Code: ✗
  Issue: Missing explicit exit code (exit 0 or exit 1)

================================================================================
Summary: 1 task file(s) validated
  ✓ Pass: 0  ⚠ Warnings: 0  ✗ Failures: 1
```

### Status Indicators

- **✓ PASS**: Task file meets all requirements
- **⚠ WARN**: Task file has minor issues (placeholder descriptions, missing non-critical metadata)
- **✗ FAIL**: Task file has critical issues (invalid task name format, etc.)

### Exit Codes

- **0**: All validations passed (or warnings only)
- **1**: One or more task files have failures

### Use Cases

**Development Workflow:**
```powershell
# Check tasks before committing
.\bolt.ps1 -ValidateTasks

# Fix issues, then validate again
.\bolt.ps1 -ValidateTasks
```

**Code Review:**
```powershell
# Validate new tasks in PR
.\bolt.ps1 -ValidateTasks -TaskDirectory "feature-branch-tasks"
```

**CI/CD Pipeline:**
```yaml
# GitHub Actions example
- name: Validate Tasks
  run: pwsh -File bolt.ps1 -ValidateTasks
  shell: pwsh
```

**Onboarding:**
```powershell
# Help new contributors understand task requirements
.\bolt.ps1 -ValidateTasks

# Shows what metadata is required and why
```

### Implementation Details

- **Test-TaskMetadata Function**: Core validation logic
  - Reads first 30 lines for metadata parsing
  - Scans entire file for exit code validation
  - Returns hashtable with validation results
  - Tracks issues and status (Pass/Warning/Fail)

- **Show-ValidationReport Function**: Formatted output
  - Color-coded status indicators
  - File-by-file detailed validation
  - Summary statistics
  - Returns exit code based on failure count

- **ValidateTasks Parameter Set**: Clean interface
  - Works with `-TaskDirectory` parameter
  - Discovers all tasks in specified directory
  - Excludes core tasks (only validates project tasks)

## Namespace-Aware Dependency Resolution

**Version 0.7.0+** introduces namespace-aware dependency resolution for better task isolation in multi-package projects.

### Task Parameter Passing Limitations

**Named parameter passing from bolt CLI is NOT supported** - see [Non-Goals: Task Argument Passing](#task-argument-passing-via-bolt-cli) for rationale (parameter ambiguity, collision risks).

**Potential future alternatives** under consideration - see [Possible Future Features: Named Parameter Passing](#named-parameter-passing-for-tasks) for hashtable-based approaches.

### How It Works

When a task under a namespace declares dependencies, Bolt now resolves them with **namespace priority**:

1. **First**: Look for `{namespace}-{dependency}` in the same namespace
2. **Fallback**: Use root-level `{dependency}` if not found

### Example Scenario

**Directory Structure:**
```
.build/
├── Invoke-Format.ps1       # Root-level format task
├── Invoke-Lint.ps1         # Root-level lint task
└── golang/
    ├── Invoke-Build.ps1    # DEPENDS: format, lint, test
    ├── Invoke-Format.ps1   # golang-format task
    ├── Invoke-Lint.ps1     # golang-lint task
    └── Invoke-Test.ps1     # golang-test task
```

**Before v0.7.0 (Incorrect):**
```powershell
PS> .\bolt.ps1 golang-build

Dependencies for 'golang-build': format, lint, test

Executing dependency: format        # ✗ Root task executed (wrong!)
Executing dependency: lint          # ✗ Root task executed (wrong!)
WARNING: Dependency 'test' not found, skipping  # ✗ Missing!
```

**After v0.7.0 (Correct):**
```powershell
PS> .\bolt.ps1 golang-build

Dependencies for 'golang-build': format, lint, test

Executing dependency: golang-format  # ✓ Namespace task (correct!)
Executing dependency: golang-lint    # ✓ Namespace task (correct!)
Executing dependency: golang-test    # ✓ Namespace task (correct!)
```

### Outline Mode

The `-Outline` flag also respects namespace-aware resolution:

**Before v0.7.0:**
```
golang-build (Builds Go application)
├── format (TODO: Add description)  ← Root task shown
├── lint (TODO: Add description)    ← Root task shown
└── test (NOT FOUND)                ← Missing!
```

**After v0.7.0:**
```
golang-build (Builds Go application)
├── golang-format (Formats Go files)   ← Namespace task shown
├── golang-lint (Lints Go files)       ← Namespace task shown
└── golang-test (Tests Go files)       ← Namespace task shown
```

### Benefits

- **Task Isolation**: Each starter package uses its own tasks
- **Correct Behavior**: Dependencies resolve to the right tasks
- **Accurate Previews**: `-Outline` shows what will actually execute
- **Fallback Support**: Can still use root-level tasks when needed

### Migration Guide

**Scenario 1: Namespace tasks exist**
- No changes needed - Bolt now correctly uses namespace tasks

**Scenario 2: Only root tasks exist**
- No changes needed - Bolt falls back to root tasks automatically

**Scenario 3: Mixed (root + namespace, different behavior desired)**
- If you want namespace task to use root task instead of its own:
  - Option A: Remove the namespace task (falls back to root)
  - Option B: Have namespace task call root task explicitly (future enhancement)

### Technical Details

**Resolution Algorithm:**
```powershell
function Resolve-Dependency($dep, $namespace, $allTasks) {
    if ($namespace) {
        # Try namespace-prefixed first
        $namespacedDep = "$namespace-$dep"
        if ($allTasks.ContainsKey($namespacedDep)) {
            return $namespacedDep  # Use golang-format
        }
    }
    
    # Fall back to non-namespaced
    if ($allTasks.ContainsKey($dep)) {
        return $dep  # Use format
    }
    
    # Not found
    return $null
}
```

**Applied in:**
- `Invoke-Task` - Task execution (commit id)
- `Show-TaskOutline` - `-Outline` mode (commit id)

## Task Dependency Chain

```
build
├── format  (auto-executed first)
└── lint    (auto-executed second)
```

When you run `.\bolt.ps1 build`, it automatically:
1. Formats all Bicep files
2. Validates all Bicep files
3. Compiles main Bicep files to JSON

If any step fails, the build stops and returns an error code.

## Testing

The project includes a comprehensive Pester test suite organized into three files for separation of concerns:

### Test Structure

**Core Orchestration** (`tests/bolt.Tests.ps1`):
- Tests Bolt's task discovery, execution, and dependency resolution
- Uses mock tasks from `tests/fixtures/` to avoid external dependencies
- Validates script syntax, parameter handling, error handling
- Tests filename fallback for tasks without metadata (handles Invoke-Verb-Noun.ps1 patterns)
- Ensures documentation consistency

**Security Validation** (`tests/security/Security.Tests.ps1`):
- Validates P0 security fixes for path traversal and command injection
- Tests input sanitization and validation
- Ensures secure error handling

**Bicep Starter Package Tests** (`packages/.build-bicep/tests/Tasks.Tests.ps1`):
- Validates structure and metadata of Bicep starter package tasks
- Checks task existence, syntax, and proper metadata headers
- Verifies dependency declarations

**Bicep Starter Package Integration** (`packages/.build-bicep/tests/Integration.Tests.ps1`):
- End-to-end tests executing actual Bicep operations
- Requires Bicep CLI to be installed
- Tests format, lint, build, and full pipeline

### Test Fixtures

Mock tasks in `tests/fixtures/` allow testing Bolt orchestration without external tool dependencies:

- `Invoke-MockSimple.ps1` - Simple task with no dependencies
- `Invoke-MockWithDep.ps1` - Task with single dependency (depends on mock-simple)
- `Invoke-MockComplex.ps1` - Task with multiple dependencies
- `Invoke-MockFail.ps1` - Task that intentionally fails for error handling tests

These fixtures are used by tests via the `-TaskDirectory` parameter to achieve clean separation between test infrastructure and production tasks:

```powershell
# Tests explicitly specify the fixture directory
.\bolt.ps1 mock-simple -TaskDirectory 'tests/fixtures'

# This parameterization removes hardcoded test paths from bolt.ps1
# allowing it to focus solely on task orchestration
```

**Architecture Benefits:**
- ✅ No test-specific code in `bolt.ps1` (clean production code)
- ✅ Tests explicitly declare their fixture location
- ✅ Easy to add new test scenarios by creating new fixture tasks
- ✅ Fixtures can be reused across different test contexts

### Running Tests

```powershell
# Run all tests (auto-discovers *.Tests.ps1 files)
Invoke-Pester

# Run with detailed output
Invoke-Pester -Output Detailed

# Run specific test file
Invoke-Pester -Path tests/bolt.Tests.ps1
Invoke-Pester -Path packages/.build-bicep/tests/

# Run tests by tag
Invoke-Pester -Tag Core           # Only core orchestration tests (fast, ~1s)
Invoke-Pester -Tag Security       # Only security validation tests (fast, ~1s)
Invoke-Pester -Tag Bicep-Tasks    # Only Bicep task tests (slower, requires Bicep CLI)
Invoke-Pester -Tag Golang-Tasks   # Only Golang task tests (slower, requires Go)
Invoke-Pester -Tag Terraform-Tasks # Only Terraform task tests (slower, requires Terraform/Docker)
```

### Test Tags

The test suite uses Pester tags for flexible test execution:

**`Core` Tag** (fast, ~1 second)
- Tests bolt.ps1 orchestration functionality
- Includes `bolt.Tests.ps1` and `Documentation Consistency` tests
- Fast execution with no external dependencies
- Uses mock fixtures from `tests/fixtures/`
- Ideal for quick validation during development

**`Security` Tag** (fast, ~1 second)
- Tests security validation and P0 fixes
- Includes path traversal and command injection prevention
- Fast execution with no external dependencies
- Ensures secure input handling and error modes
- Critical for security compliance

**`Bicep-Tasks` Tag** (16 tests, ~22 seconds)
- Tests Bicep starter package implementation in `packages/.build-bicep/` directory
- Includes `Tasks.Tests.ps1` (structure validation)
- Includes `Integration.Tests.ps1` (actual Bicep execution)
- Requires Bicep CLI to be installed
- Runs slower due to actual tool invocation

**Use Cases:**
```powershell
# Quick feedback loop during core development
Invoke-Pester -Tag Core

# Validate Bicep starter package before committing changes
Invoke-Pester -Tag Bicep-Tasks

# Complete validation (default)
Invoke-Pester
```

### Test Results

```
Tests Passed: 43
Tests Failed: 0
Skipped: 0
Total Time: ~27 seconds
```

### CI/CD Integration

Tests can be run in CI pipelines with tag-based filtering:

```yaml
# GitHub Actions - Quick PR validation
- name: Quick Core Tests
  run: |
    Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -Scope CurrentUser
    Invoke-Pester -Tag Core -Output Detailed -CI
  shell: pwsh

# Full test suite on main branch
- name: Run All Tests
  run: |
    Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -Scope CurrentUser
    Invoke-Pester -Output Detailed -CI
  shell: pwsh

- name: Publish Test Results
  uses: EnricoMi/publish-unit-test-result-action@v2
  if: always()
  with:
    files: TestResults.xml
```

## Package Starter Development

Bolt includes a comprehensive framework for creating new package starters - reusable task collections for specific toolchains.

### Documentation Resources

**For AI-Assisted Development:**
- **Prompt**: `.github/prompts/create-package-starter.prompt.md`
  - Comprehensive specification for creating new package starters
  - Includes all requirements, patterns, and validation checklist
  - Designed for AI agents to generate complete package starters

**For Developer Guidelines:**
- **Instructions**: `.github/instructions/package-starter-development.instructions.md`
  - Detailed development guide with patterns and examples
  - Task structure requirements and cross-platform considerations
  - Testing requirements (structure and integration tests)
  - Release script conventions
  - Common patterns and troubleshooting

**For Package-Specific Details:**
- **Package README**: `packages/README.md`
  - Available package starters (Bicep, Golang)
  - Installation and usage instructions
  - Multi-namespace support
  - Quick pattern overview with links to comprehensive docs

### Package Starter Structure

Each package starter includes:
```
packages/.build-[toolchain]/
├── Invoke-Format.ps1           # Format task
├── Invoke-Lint.ps1             # Validation task
├── Invoke-Test.ps1             # Testing task (if applicable)
├── Invoke-Build.ps1            # Build task (main pipeline)
├── Create-Release.ps1          # Release packaging script
├── README.md                   # Package-specific documentation
└── tests/
    ├── Tasks.Tests.ps1         # Task structure validation
    ├── Integration.Tests.ps1   # End-to-end integration tests
    └── [example-project]/      # Sample files for testing
```

### Key Requirements

- **Naming**: Use `Invoke-<TaskName>.ps1` pattern
- **Metadata**: Include comment-based metadata (`# TASK:`, `# DESCRIPTION:`, `# DEPENDS:`)
- **Tool Checks**: Validate external tool availability before execution
- **Error Handling**: Use explicit exit codes (0=success, 1=failure)
- **Output Formatting**: Follow Bolt color standards (Cyan/Gray/Green/Yellow/Red)
- **Cross-Platform**: Use PowerShell cmdlets, not Unix commands
- **Path Construction**: Always use `Join-Path` for paths
- **Testing**: Include both structure validation and integration tests
- **Documentation**: Provide package-specific README with installation and usage

### Creating New Package Starters

1. **Use the AI prompt** for automated creation:
   ```
   .github/prompts/create-package-starter.prompt.md
   ```

2. **Follow the development guide** for manual creation:
   ```
   .github/instructions/package-starter-development.instructions.md
   ```

3. **Reference existing implementations**:
   - `packages/.build-bicep/` - Bicep infrastructure tasks
   - `packages/.build-golang/` - Go application tasks

4. **Test comprehensively**:
   ```powershell
   # Run package-specific tests
   Invoke-Pester -Tag [Toolchain]-Tasks
   ```

5. **Update main documentation**:
   - Add entry to `packages/README.md`
   - Update `CHANGELOG.md` under `[Unreleased]`

### Multi-Namespace Support

Package starters can be installed in namespace subdirectories:

```powershell
# Create namespace subdirectory
New-Item -ItemType Directory -Path ".build/golang" -Force

# Install tasks
Copy-Item -Path "packages/.build-golang/Invoke-*.ps1" -Destination ".build/golang/" -Force

# Tasks become namespace-prefixed
# golang-format, golang-lint, golang-test, golang-build
```

Dependencies within the same namespace are resolved with priority, providing proper task isolation.

### Reference Implementations

**Bicep Starter Package** (`packages/.build-bicep/`):
- Infrastructure-as-Code tasks for Azure Bicep
- Tasks: format, lint, build
- Includes comprehensive tests and example infrastructure
- See: `packages/.build-bicep/README.md`

**Golang Starter Package** (`packages/.build-golang/`):
- Go application development tasks
- Tasks: format, lint, test, build
- Includes comprehensive tests and example Go app
- See: `packages/.build-golang/README.md`

### Contributing Package Starters

We welcome new package starters! Follow the comprehensive guidelines and submit a pull request with:
- Complete package starter implementation
- Comprehensive tests (structure and integration)
- Package-specific documentation
- Entry in `packages/README.md`
- Changelog update

For detailed contribution guidelines, see [CONTRIBUTING.md](CONTRIBUTING.md)

## Next Steps / Enhancements

Potential future improvements:
- [ ] Add more package starters
- [ ] Add `deploy` task for Azure deployment
- [ ] Add `clean` task to remove compiled JSON files
- [x] Add `test` task for infrastructure testing (✅ Completed with Pester)
- [ ] Add `watch` task for file change monitoring
- [ ] Add task timing/profiling
- [ ] Support for multiple IaC directories
- [ ] Integration with Azure deployment scripts

## 💡 Possible Future Features

Features under consideration but not yet committed to the roadmap. These are "maybe someday" items that haven't been ruled out (like [Non-Goals](#-non-goals)) but also haven't been prioritized.

**Status**: Under consideration - feedback welcome via [GitHub Issues](https://github.com/motowilliams/bolt/issues)

### Named Parameter Passing for Tasks

**Description**: Support for passing named parameters to task scripts through bolt.ps1 using hashtable-based approaches.

**Current Limitation**: Arguments passed to tasks via `@Arguments` splatting support only positional parameters. Named parameter passing from bolt CLI is blocked due to parameter ambiguity (see [Non-Goals](#-non-goals)).

**Potential Approaches** (all under consideration):

1. **`-TaskArgs` Hashtable**:
   ```powershell
   .\bolt.ps1 deploy -TaskArgs @{ Environment = "prod"; Region = "eastus" }
   ```

2. **`-Parameters` Hashtable**:
   ```powershell
   .\bolt.ps1 deploy -Parameters @{ Environment = "prod"; Region = "eastus" }
   ```

3. **Splatting-Style Syntax**:
   ```powershell
   .\bolt.ps1 deploy @TaskParameters @{ Environment = "prod"; Region = "eastus" }
   ```

**Technical Considerations**:
- Explicit hashtable parameter solves ambiguity - arguments clearly scoped to tasks, not bolt
- Multi-task scenarios: How to route different arguments to different tasks?
  ```powershell
  # Which task(s) get the arguments?
  .\bolt.ps1 format lint deploy -TaskArgs @{ Environment = "prod" }
  ```
- Parameter validation: How to validate task parameters without loading task scripts first?
- Type safety: Hashtable provides structure but no type checking (unlike `bolt.settings.json`)
- Breaking change risk: Would need careful design to avoid conflicts with existing functionality

**Current Workarounds**:
1. **`bolt.settings.json`** (preferred) - Type-safe, validated, works with all tasks:
   ```json
   { "Azure": { "Environment": "prod", "Region": "eastus" } }
   ```
   Access via `$BoltConfig.Azure.Environment`

2. **Environment variables** - For dynamic/runtime values:
   ```powershell
   $env:DEPLOY_ENV = "prod"; .\bolt.ps1 deploy
   ```

3. **Direct invocation** - For single tasks without dependencies:
   ```powershell
   .\Invoke-Deploy.ps1 -Environment prod -Region eastus
   ```

**Discussion**: Open a [GitHub Issue](https://github.com/motowilliams/bolt/issues) to discuss use cases, preferred syntax, or technical design. Feedback helps determine if/when this feature should be prioritized.

## CI/CD Integration

The build system is CI/CD ready with proper exit codes:

```yaml
# Example GitHub Actions
steps:
  - name: Run build
    run: pwsh -File bolt.ps1 build

  - name: Run tests
    run: |
      Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -Scope CurrentUser
      Invoke-Pester -Output Detailed -CI
    shell: pwsh

  - name: Publish Test Results
    uses: EnricoMi/publish-unit-test-result-action@v2
    if: always()
    with:
      files: TestResults.xml
```

**Exit Codes:**
- Exit code 0 = success
- Exit code 1 = failure (lint errors, format issues, build failures, test failures)

## Requirements

- PowerShell 7.0+
- Azure Bicep CLI (`bicep`)
- Git (for `check` task)

---

## 🎯 Design Philosophy

Bolt makes deliberate architectural choices that prioritize reliability, reproducibility, and immediate action over complexity. These decisions are permanent and documented for both human developers and AI agents working on this codebase.

### ⚡ Zero Analysis - Immediate Execution

**Status**: Intentional design choice

**Bolt starts working while other tools are still figuring out what to skip.**

**Why No Automatic Caching**: 
- **No upfront analysis overhead** - tasks run immediately with zero delay
- **No complex dependency tracking** that can break or become stale
- **No cache invalidation bugs** that silently break builds
- **Explicit control** - developers decide when tasks run via `-Only` flag

**The Bolt Advantage**: 
- When you need speed, you get it instantly with `-Only`
- When you need correctness, every task runs fresh
- No hidden state, no cache bugs, no surprises

**Usage**:
```powershell
# Fast iteration during development - explicit skip
.\bolt.ps1 build -Only

# Full validation - guaranteed fresh execution
.\bolt.ps1 build
```

**Alternative Approaches**:
- Task scripts can implement custom caching logic for their specific toolchain
- Tools like Bicep CLI have their own built-in caching mechanisms
- Use `-Only` flag for fast development iteration

### 🔒 Guaranteed Execution Order

**Status**: Core feature (not a limitation)

**Description**: Sequential task execution with 100% reproducible builds and zero race conditions.

**Why Sequential Execution is a Strength**:
- **Zero race conditions** - tasks never conflict over shared files
- **Deterministic CI/CD** - builds succeed or fail for the same reason every time
- **Debuggable failures** - clean output, clear execution order, no interleaved logs
- **Predictable dependencies** - format → lint → build runs identically everywhere

**Real-World Impact**:
```powershell
# Both tasks modify the same files - parallel execution would race
.\bolt.ps1 format lint  # Sequential: format completes, then lint reads formatted files ✓

# If parallel: format and lint both modify files simultaneously ✗
# Result: non-deterministic failures, impossible to debug
```

**Power User Escape Hatch**: Need raw speed for processing many files? Implement parallelism **inside** your task using PowerShell's native capabilities:

```powershell
# Inside a task: parallel file processing
$files | ForEach-Object -Parallel {
    bicep build $_.FullName
} -ThrottleLimit 10

# Orchestrator stays sequential (safe), file processing runs parallel (fast)
```

**Alternative Approaches**:
- Task scripts can use PowerShell's `ForEach-Object -Parallel` for file-level parallelism
- CI/CD systems can run multiple Bolt invocations in parallel if needed
- Tasks are optimized to process multiple files efficiently

**Design Philosophy**: Bolt chooses reliability over speed at the orchestration level. This eliminates entire classes of race conditions and non-deterministic failures that plague parallel build systems. For processing many files within a single task, PowerShell's `ForEach-Object -Parallel` gives you speed without sacrificing build reproducibility.

### ❌ Task Argument Passing via Bolt CLI

**Status**: Will not implement

**Description**: Passing named arguments to task scripts through bolt.ps1 command line.

**Rationale**:
- **Parameter Routing Ambiguity**: When bolt orchestrates multiple tasks, there's no way to determine which task should receive which arguments
  ```powershell
  # Which task gets -Environment? Which gets -Region?
  .\bolt.ps1 format lint deploy -Environment prod -Region eastus
  ```
- **Parameter Collision**: Task arguments would conflict with bolt's own parameters (`-Task`, `-Only`, `-Outline`, `-TaskDirectory`)
- **Parsing Complexity**: Distinguishing bolt parameters from task parameters requires complex argument parsing logic
- **Scope Note**: Direct task invocation still works: `.\Invoke-Deploy.ps1 -Environment prod` (but this bypasses dependency resolution)

**Dangerous Pattern**:
```powershell
# Ambiguous - which task receives arguments?
.\bolt.ps1 format lint deploy -Subscription "abc-123" -Region "eastus"

# Does this mean:
# Option A: All three tasks get both arguments?
# Option B: Only 'deploy' gets arguments?
# Option C: Arguments distributed somehow?
```

**Current Behavior**:
```powershell
# ✓ Direct invocation works (no dependency resolution)
.\Invoke-Deploy.ps1 -Environment prod -Region eastus

# ✓ Recommended: Use bolt.settings.json (with dependencies)
# bolt.settings.json: { "Azure": { "Environment": "prod", "Region": "eastus" } }
.\bolt.ps1 deploy  # $BoltConfig.Azure.Environment available in task

# ✓ Alternative: Use environment variables
$env:DEPLOY_ENV = "prod"; $env:DEPLOY_REGION = "eastus"
.\bolt.ps1 deploy  # Read $env:DEPLOY_ENV in task script
```

**Alternative Approaches** (preference order):
1. **`bolt.settings.json` with `$BoltConfig`** (PREFERRED) - Type-safe, validated, auto-injected:
   ```json
   {
     "Azure": {
       "Environment": "prod",
       "Region": "eastus",
       "SubscriptionId": "abc-123"
     }
   }
   ```
   Access in tasks: `$BoltConfig.Azure.Environment`

2. **Environment Variables** - For dynamic/runtime values:
   ```powershell
   $env:DEPLOY_ENV = "prod"
   .\bolt.ps1 deploy
   ```

3. **External Configuration Files** - Load JSON/YAML/XML within task scripts as needed

**Design Philosophy**: Configuration should be declarative (config files) not imperative (CLI arguments). Type safety and validation through `bolt.settings.json` are more valuable than command-line convenience. See [Possible Future Features](#-possible-future-features) for potential hashtable-based approaches under consideration.

---

**Lightning fast builds with Bolt!** ⚡

