#Requires -Version 7.0
using namespace System.Management.Automation

<#
.SYNOPSIS
    Bolt! Build orchestration for PowerShell
.DESCRIPTION
    A self-contained PowerShell build system with extensible task orchestration.
    Core build tasks are built into this script. Project-specific tasks can be
    added by placing PowerShell scripts in a .build directory.

    "Bolt" - Lightning-fast PowerShell! ⚡
.PARAMETER Task
    One or more task names to execute. Tasks are executed in sequence.
.PARAMETER ListTasks
    Display all available tasks with their descriptions and dependencies.
.PARAMETER Only
    Skip task dependencies and execute only the specified tasks.
.PARAMETER Outline
    Display the task dependency tree and execution order without executing tasks.
    Shows what would be executed when the task is run.
.PARAMETER TaskDirectory
    Directory containing task scripts. Defaults to .build in the script's directory.
    Relative paths are resolved relative to the script location.
.PARAMETER NewTask
    Create a new task file with the specified name. Creates a stubbed file in
    the task directory with proper metadata structure.
.PARAMETER ValidateTasks
    Validate all task files in the task directory. Checks for required metadata
    (TASK, DESCRIPTION, DEPENDS) and proper exit codes. Displays a detailed
    report showing the status of each task file.
.PARAMETER ShowVersion
    Print the Bolt version and exit. A release reports its release version; a
    checkout reports 0.0.0-dev.
.PARAMETER Arguments
    Extra positional strings after the task names, passed to the task scripts by position.
    An argument that looks like a parameter name (for example -Environment) is rejected:
    Bolt does not pass named arguments to tasks (ADR 0006). Use bolt.settings.json or
    environment variables instead.
.EXAMPLE
    .\bolt.ps1 build
    Executes the build task and its dependencies (format, lint).
.EXAMPLE
    .\bolt.ps1 format lint build -Only
    Executes format, lint, and build tasks without their dependencies.
.EXAMPLE
    .\bolt.ps1 -TaskDirectory "custom-tasks"
    Lists and executes tasks from the custom-tasks directory instead of .build.
.EXAMPLE
    .\bolt.ps1 -ListTasks
    Shows all available tasks.
.EXAMPLE
    .\bolt.ps1 build -Outline
    Shows the dependency tree and execution order for the build task without executing it.
.EXAMPLE
    .\bolt.ps1 -NewTask clean
    Creates a new task file named Invoke-Clean.ps1 in the task directory.
.EXAMPLE
    .\bolt.ps1 -ValidateTasks
    Validates all task files and displays a detailed report of metadata compliance.
.EXAMPLE
    .\bolt.ps1 format,lint,build -ErrorAction Continue
    Runs all tasks even if one fails (useful for seeing all errors at once).
#>
[CmdletBinding(DefaultParameterSetName = 'Help')]
param(
    # TaskExecution parameter set (for running tasks)
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'TaskExecution')]
    [ValidateScript({
        foreach ($taskArg in $_) {
            # SECURITY: Validate task name format (P0 - Task Name Validation)
            # Split on commas first in case user provided comma-separated list
            $taskNames = $taskArg -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
            foreach ($taskName in $taskNames) {
                if ($taskName -cnotmatch '^[a-z0-9][a-z0-9\-]*$') {
                    throw "Task name '$taskName' contains invalid characters. Only lowercase letters, numbers, and hyphens are allowed."
                }
                if ($taskName.Length -gt 50) {
                    throw "Task name '$taskName' is too long (max 50 characters)."
                }
            }
        }
        return $true
    })]
    [string[]]$Task,

    # ListTasks parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'ListTasks')]
    [Alias('Help')]
    [switch]$ListTasks,

    # TaskExecution parameter set options
    [Parameter(ParameterSetName = 'TaskExecution')]
    [switch]$Only,

    [Parameter(ParameterSetName = 'TaskExecution')]
    [switch]$Outline,

    # Available in multiple parameter sets
    [Parameter(ParameterSetName = 'TaskExecution')]
    [Parameter(ParameterSetName = 'ListTasks')]
    [Parameter(ParameterSetName = 'CreateTask')]
    [Parameter(ParameterSetName = 'ValidateTasks')]
    [ValidatePattern('^[a-zA-Z0-9_\-\./\\]+$')]
    [ValidateScript({
        if ($_ -match '\.\.' -or [System.IO.Path]::IsPathRooted($_)) {
            throw "TaskDirectory must be a relative path without '..' sequences or absolute paths"
        }
        return $true
    })]
    [string]$TaskDirectory = ".build",

    # CreateTask parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'CreateTask')]
    [ValidateScript({
        # SECURITY: Validate task name format (P0 - Task Name Validation)
        if ($_ -cnotmatch '^[a-z0-9][a-z0-9\-]*$') {
            throw "Task name '$_' contains invalid characters. Only lowercase letters, numbers, and hyphens are allowed."
        }
        if ($_.Length -gt 50) {
            throw "Task name '$_' is too long (max 50 characters)."
        }
        return $true
    })]
    [string]$NewTask,

    # ListVariables parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'ListVariables')]
    [switch]$ListVariables,

    # AddVariable parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'AddVariable')]
    [switch]$AddVariable,

    [Parameter(Mandatory = $true, ParameterSetName = 'AddVariable')]
    [ValidatePattern('^[a-zA-Z0-9_\-\.]+$')]
    [ValidateScript({
        if ($_.Length -gt 100) {
            throw "Variable name '$_' is too long (max 100 characters)."
        }
        return $true
    })]
    [string]$Name,

    [Parameter(Mandatory = $true, ParameterSetName = 'AddVariable')]
    [AllowEmptyString()]
    [string]$Value,

    # RemoveVariable parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'RemoveVariable')]
    [switch]$RemoveVariable,

    [Parameter(Mandatory = $true, ParameterSetName = 'RemoveVariable')]
    [ValidatePattern('^[a-zA-Z0-9_\-\.]+$')]
    [ValidateScript({
        if ($_.Length -gt 100) {
            throw "Variable name '$_' is too long (max 100 characters)."
        }
        return $true
    })]
    [string]$VariableName,

    # ValidateTasks parameter set
    [Parameter(Mandatory = $true, ParameterSetName = 'ValidateTasks')]
    [switch]$ValidateTasks,

    # ShowVersion parameter set. Not named -Version: Bolt would take that name for itself,
    # and a task could never receive a -Version argument (Bolt rejects named arguments after
    # the task names anyway, see the check before the -Outline handling).
    [Parameter(Mandatory = $true, ParameterSetName = 'ShowVersion')]
    [switch]$ShowVersion,

    # TaskExecution parameter set - additional arguments
    [Parameter(ParameterSetName = 'TaskExecution', ValueFromRemainingArguments)]
    [string[]]$Arguments
)

# The release build replaces this line with the version of the release (see
# .scripts/release/Set-ScriptVersion.ps1). A checkout reports the dev version.
$script:BoltVersion = '0.0.0-dev'

if ($PSCmdlet.ParameterSetName -eq 'ShowVersion') {
    Write-Output "Bolt $script:BoltVersion"
    exit 0
}

# SECURITY: Execution policy awareness (P2 - Action Item #7)
$executionPolicy = Get-ExecutionPolicy
if ($executionPolicy -eq 'Unrestricted' -or $executionPolicy -eq 'Bypass') {
    Write-Verbose "Running with permissive execution policy: $executionPolicy"
    Write-Verbose "Consider using RemoteSigned or AllSigned for better security"
}
elseif ($executionPolicy -eq 'Restricted') {
    Write-Warning "PowerShell execution policy is set to Restricted"
    Write-Warning "You may need to change it to run this script"
    Write-Warning "Run: Set-ExecutionPolicy RemoteSigned -Scope CurrentUser"
}

# Main script logic
# Note: Don't override $ErrorActionPreference here - respect the common parameter from CmdletBinding
# Default ErrorActionPreference for scripts is 'Continue', but we want 'Stop' unless user specifies otherwise
if ($PSBoundParameters.ContainsKey('ErrorAction')) {
    # User explicitly set ErrorAction, use it
    $ErrorActionPreference = $PSBoundParameters['ErrorAction']
} else {
    # Default to Stop for build script behavior
    $ErrorActionPreference = 'Stop'
}

# Register argument completer
# Note: $commandName and $parameterName are required by PowerShell's argument completer signature
# even though they're not used in this implementation
$taskCompleter = {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

    # Extract the script path from the command abstract syntax tree (AST)
    $scriptPath = $commandAst.CommandElements[0].Value
    $scriptDir = Split-Path -Parent (Resolve-Path -Path $scriptPath -ErrorAction SilentlyContinue)

    if (-not $scriptDir) { return }

    # Check if -TaskDirectory was specified in the command
    $taskDir = ".build"  # Default
    if ($fakeBoundParameters.ContainsKey('TaskDirectory')) {
        $taskDir = $fakeBoundParameters['TaskDirectory']
    }

    # Scan for project-specific tasks
    $projectTasks = @()
    
    # If using default .build directory, scan all namespaced subdirectories
    if ($taskDir -eq ".build") {
        # Scan default .build directory for root-level tasks
        $buildPath = Join-Path -Path $scriptDir -ChildPath '.build'
        if (Test-Path -Path $buildPath) {
            $buildFiles = Get-ChildItem -Path $buildPath -Filter "Invoke-*.ps1" -File -Force
            foreach ($file in $buildFiles) {
                # Extract task name from file
                $lines = Get-Content -Path $file.FullName -First 20 -ErrorAction SilentlyContinue
                $content = $lines -join "`n"
                if ($content -match '(?m)^#\s*TASK:\s*(.+)$') {
                    $taskNames = $Matches[1] -split ',' | ForEach-Object { $_.Trim() }
                    $projectTasks += $taskNames
                } else {
                    # if there is no TASK tag, use the noun portion of the filename as the task name
                    # Extract task name: Invoke-My-Custom-Task -> my-custom-task
                    # Split on '-', skip first part (verb), join remaining with '-', convert to lowercase
                    $parts = $file.BaseName -split '-'
                    if ($parts.Count -gt 1) {
                        $taskName = ($parts[1..($parts.Count-1)] -join '-').ToLower()
                    } else {
                        $taskName = $parts[0].ToLower()
                    }
                    $projectTasks += $taskName
                }
            }
        }
        
        # Scan all subdirectories under .build/ as namespaces
        if (Test-Path -Path $buildPath) {
            $namespacedDirs = Get-ChildItem -Path $buildPath -Directory -Force -ErrorAction SilentlyContinue
            foreach ($dir in $namespacedDirs) {
                $namespace = $dir.Name
                # Validate namespace format
                if ($namespace -cmatch '^[a-z0-9][a-z0-9\-]*$') {
                    $buildFiles = Get-ChildItem -Path $dir.FullName -Filter "Invoke-*.ps1" -File -Force -ErrorAction SilentlyContinue
                    foreach ($file in $buildFiles) {
                        # Extract task name from file
                        $lines = Get-Content -Path $file.FullName -First 20 -ErrorAction SilentlyContinue
                        $content = $lines -join "`n"
                        if ($content -match '(?m)^#\s*TASK:\s*(.+)$') {
                            $taskNames = $Matches[1] -split ',' | ForEach-Object { $_.Trim() }
                            # Prefix each task name with namespace
                            foreach ($taskName in $taskNames) {
                                $projectTasks += "$namespace-$taskName"
                            }
                        } else {
                            # if there is no TASK tag, use the noun portion of the filename as the task name
                            $parts = $file.BaseName -split '-'
                            if ($parts.Count -gt 1) {
                                $taskName = ($parts[1..($parts.Count-1)] -join '-').ToLower()
                            } else {
                                $taskName = $parts[0].ToLower()
                            }
                            # Prefix with namespace
                            $projectTasks += "$namespace-$taskName"
                        }
                    }
                }
            }
        }
    }
    else {
        # Custom directory specified - scan only that directory
        $buildPath = Join-Path -Path $scriptDir -ChildPath $taskDir
        if (Test-Path -Path $buildPath) {
            $buildFiles = Get-ChildItem -Path $buildPath -Filter "Invoke-*.ps1" -File -Force
            foreach ($file in $buildFiles) {
                # Extract task name from file
                $lines = Get-Content -Path $file.FullName -First 20 -ErrorAction SilentlyContinue
                $content = $lines -join "`n"
                if ($content -match '(?m)^#\s*TASK:\s*(.+)$') {
                    $taskNames = $Matches[1] -split ',' | ForEach-Object { $_.Trim() }
                    $projectTasks += $taskNames
                } else {
                    # if there is no TASK tag, use the noun portion of the filename as the task name
                    # Extract task name: Invoke-My-Custom-Task -> my-custom-task
                    # Split on '-', skip first part (verb), join remaining with '-', convert to lowercase
                    $parts = $file.BaseName -split '-'
                    if ($parts.Count -gt 1) {
                        $taskName = ($parts[1..($parts.Count-1)] -join '-').ToLower()
                    } else {
                        $taskName = $parts[0].ToLower()
                    }
                    $projectTasks += $taskName
                }
            }
        }
    }

    # Core tasks (defined in this script)
    $coreTasks = @('check-index', 'check')

    # Combine and get unique task names
    $allTasks = ($coreTasks + $projectTasks) | Select-Object -Unique | Sort-Object

    # Return matching completions
    $allTasks | Where-Object { $_ -like "$wordToComplete*" } |
    ForEach-Object {
        [CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}

Register-ArgumentCompleter -CommandName 'bolt.ps1' -ParameterName 'Task' -ScriptBlock $taskCompleter

#region Security Event Logging
function Write-SecurityLog {
    <#
    .SYNOPSIS
        Writes security-relevant events to audit log
    .DESCRIPTION
        Logs security events to .bolt/audit.log when $env:BOLT_AUDIT_LOG is set to 1.
        Captures timestamp, severity, user context, event type, and details.
    .PARAMETER Event
        The type of security event (e.g., TaskExecution, FileCreation, CommandExecution)
    .PARAMETER Details
        Additional details about the event
    .PARAMETER Severity
        The severity level: Info, Warning, or Error
    .EXAMPLE
        Write-SecurityLog -Event "TaskExecution" -Details "Task: build, Directory: .build"
        Write-SecurityLog -Event "FileCreation" -Details "Created: .build/Invoke-Deploy.ps1" -Severity "Warning"
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Event,

        [Parameter(Mandatory)]
        [string]$Details,

        [Parameter()]
        [ValidateSet('Info', 'Warning', 'Error')]
        [string]$Severity = 'Info'
    )

    # Only log if audit logging is enabled
    if ($env:BOLT_AUDIT_LOG -ne '1') {
        return
    }

    try {
        $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        $user = [Environment]::UserName
        $machine = [Environment]::MachineName
        $entry = "$timestamp | $Severity | $user@$machine | $Event | $Details"

        $logDir = Join-Path $PSScriptRoot '.bolt'
        $logPath = Join-Path $logDir 'audit.log'

        # Ensure .bolt directory exists and is actually a directory (robust approach)
        if (Test-Path $logDir) {
            # If .bolt exists but is not a directory, remove it first
            if (-not (Test-Path -PathType Container $logDir)) {
                Remove-Item $logDir -Force -ErrorAction SilentlyContinue
            }
        }

        # Create .bolt directory if it doesn't exist (more robust approach)
        if (-not (Test-Path -PathType Container $logDir)) {
            try {
                $null = New-Item -Path $logDir -ItemType Directory -Force -ErrorAction Stop
                # Double-check the directory was created successfully
                if (-not (Test-Path -PathType Container $logDir)) {
                    throw "Failed to create log directory: $logDir"
                }
            }
            catch {
                # If directory creation fails, don't attempt to write log
                Write-Verbose "Failed to create log directory: $_"
                return
            }
        }

        # Append log entry
        Add-Content -Path $logPath -Value $entry -Encoding UTF8
    }
    catch {
        # Silently fail - don't interrupt script execution if logging fails
        Write-Verbose "Failed to write security log: $_"
    }
}

function Test-CommandOutput {
    <#
    .SYNOPSIS
        Validates and sanitizes external command output before display

    .DESCRIPTION
        Protects against terminal injection attacks by validating and sanitizing
        output from external commands (git, bicep, etc.). Removes ANSI escape
        sequences, control characters, and excessively long output.

    .PARAMETER Output
        The raw command output to validate and sanitize

    .PARAMETER MaxLength
        Maximum allowed output length in characters (default: 100KB)

    .PARAMETER MaxLines
        Maximum allowed number of lines (default: 1000)

    .EXAMPLE
        $gitOutput = git status --porcelain 2>&1
        $safeOutput = Test-CommandOutput -Output $gitOutput
        Write-Host $safeOutput

    .NOTES
        This function:
        - Strips ANSI escape sequences (\x1b[...m)
        - Removes dangerous control characters (0x00-0x1F, 0x7F-0x9F)
        - Preserves newline (\n), carriage return (\r), and tab (\t)
        - Truncates excessively long output
        - Detects and warns about suspicious content
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [AllowEmptyString()]
        [string]$Output,

        [Parameter()]
        [int]$MaxLength = 102400,  # 100KB default

        [Parameter()]
        [int]$MaxLines = 1000
    )

    begin {
        Write-Verbose "Validating command output (MaxLength: $MaxLength, MaxLines: $MaxLines)"
    }

    process {
        # Handle null or empty input
        if ([string]::IsNullOrEmpty($Output)) {
            return ''
        }

        $sanitized = $Output
        $warnings = @()

        # Check for suspicious binary content (null bytes)
        if ($sanitized -match '\x00') {
            $warnings += 'Binary content detected in output'
            # Remove null bytes
            $sanitized = $sanitized -replace '\x00', '?'
        }

        # Remove ANSI escape sequences (e.g., \x1b[31m for red text)
        # Pattern: ESC [ <parameters> <command>
        # \x1b\[ matches the escape sequence start
        # [0-9;]* matches parameters (numbers and semicolons)
        # [a-zA-Z] matches the command character
        if ($sanitized -match '\x1b\[') {
            Write-Verbose 'ANSI escape sequences detected - sanitizing'
            $sanitized = $sanitized -replace '\x1b\[[0-9;]*[a-zA-Z]', ''
        }

        # Remove other dangerous control characters
        # Preserve: \n (0x0A), \r (0x0D), \t (0x09)
        # Remove: 0x00-0x08, 0x0B-0x0C, 0x0E-0x1F, 0x7F-0x9F
        $sanitized = $sanitized -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]', '?'

        # Check output length
        if ($sanitized.Length -gt $MaxLength) {
            $warnings += "Output truncated (exceeded $MaxLength characters)"
            $sanitized = $sanitized.Substring(0, $MaxLength) + "`n... [output truncated]"
        }

        # Check line count
        $lines = $sanitized -split '\r?\n'
        if ($lines.Count -gt $MaxLines) {
            $warnings += "Output truncated (exceeded $MaxLines lines)"
            $sanitized = ($lines | Select-Object -First $MaxLines) -join "`n"
            $sanitized += "`n... [output truncated]"
        }

        # Write warnings if any were collected
        foreach ($warning in $warnings) {
            Write-Warning "Output validation: $warning"
        }

        return $sanitized
    }
}
#endregion

#region Utility Functions - Available to all tasks
function Get-ProjectRoot {
    <#
    .SYNOPSIS
        Finds the project root directory by looking for .git directory
    .DESCRIPTION
        Recursively searches upward from the starting path to find the project root,
        identified by the presence of a .git directory
    .PARAMETER StartPath
        The path to start searching from. Defaults to the current location.
    .EXAMPLE
        $root = Get-ProjectRoot
        Gets the project root starting from the current location
    .EXAMPLE
        $root = Get-ProjectRoot -StartPath $PSScriptRoot
        Gets the project root starting from a specific directory
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [string]$StartPath
    )

    # Default to current location if not specified or if PSScriptRoot is empty
    if ([string]::IsNullOrWhiteSpace($StartPath)) {
        $StartPath = Get-Location
    }

    $projectRoot = $StartPath
    do {
        Write-Verbose "$($MyInvocation.MyCommand.Name): Checking for .git in $projectRoot"
        if (Test-Path (Join-Path $projectRoot '.git')) {
            return $projectRoot
        }
        $parent = Split-Path -Parent $projectRoot
        if ($parent -eq $projectRoot) {
            # We've reached the root of the filesystem
            break
        }
        $projectRoot = $parent
    } while ($projectRoot)

    # If no .git directory found, return the original start path
    return $StartPath
}

function Get-GitStatus {
    <#
    .SYNOPSIS
        Gets the current git repository status
    .DESCRIPTION
        Checks git availability, repository status, and index cleanliness.
        Returns structured data without side effects (no Write-Host/Write-Error).
        This is a pure utility function that can be used by any task.
    .EXAMPLE
        $status = Get-GitStatus
        if ($status.IsClean) {
            Write-Host "Git is clean" -ForegroundColor Green
        } else {
            Write-Host "Git has changes: $($status.Status)" -ForegroundColor Yellow
        }
    .OUTPUTS
        PSCustomObject with the following properties:
        - IsClean: $true if no uncommitted changes, $false if dirty, $null if error
        - Status: Output from 'git status --porcelain' or $null
        - HasGit: $true if git command is available, $false otherwise
        - InRepo: $true if current directory is in a git repository, $false otherwise
        - ErrorMessage: Description of error if any, $null otherwise
    #>
    [CmdletBinding()]
    param()

    # Check if git is available
    $gitCommand = Get-Command git -ErrorAction SilentlyContinue
    if (-not $gitCommand) {
        return [PSCustomObject]@{
            IsClean      = $null
            Status       = $null
            HasGit       = $false
            InRepo       = $false
            ErrorMessage = "Git is not installed or not in PATH"
        }
    }

    # Check if we're in a git repository
    $null = git rev-parse --git-dir 2>$null
    if ($LASTEXITCODE -ne 0) {
        return [PSCustomObject]@{
            IsClean      = $null
            Status       = $null
            HasGit       = $true
            InRepo       = $false
            ErrorMessage = "Not in a git repository"
        }
    }

    # Get git status
    # SECURITY: Log external command execution (P0 - Security Event Logging)
    Write-SecurityLog -Event "CommandExecution" -Details "Executing: git status --porcelain" -Severity "Info"

    $status = git status --porcelain 2>$null

    # Determine if clean and return result
    $isClean = [string]::IsNullOrWhiteSpace($status)

    return [PSCustomObject]@{
        IsClean      = $isClean
        Status       = $status
        HasGit       = $true
        InRepo       = $true
        ErrorMessage = $null
    }
}

function Get-BoltUtilities {
    <#
    .SYNOPSIS
        Returns a hashtable of utility functions available to tasks
    .DESCRIPTION
        This function exports utility functions that can be injected into task execution contexts
    #>
    return @{
        'Get-ProjectRoot' = ${function:Get-ProjectRoot}
        'Get-GitStatus'   = ${function:Get-GitStatus}
    }
}


function Find-BoltConfigFile {
    <#
    .SYNOPSIS
        Finds the bolt.settings.json (legacy: bolt.config.json) file for the project
    .DESCRIPTION
        Searches for bolt.settings.json starting from the configured .build directory,
        searching upward until the first config file is found or reaching the project root.
    .PARAMETER ScriptRoot
        The effective script root (project root) to start searching from
    .PARAMETER TaskDirectory
        The task directory name (default: .build) to start the search
    .OUTPUTS
        The full path of the config file, or $null if there is none
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    # Preferred name first; legacy name kept for backward compatibility.
    # bolt.settings.json sorts after bolt.ps1 so tab completion of "bo" lands on the script.
    $configFileNames = @("bolt.settings.json", "bolt.config.json")

    # Start searching from the task directory location
    $searchPath = Join-Path $ScriptRoot $TaskDirectory

    # If task directory doesn't exist, start from script root
    if (-not (Test-Path $searchPath)) {
        $searchPath = $ScriptRoot
    }

    # Search upward for config file
    $currentPath = $searchPath
    $configPath = $null

    while ($currentPath) {
        foreach ($configFileName in $configFileNames) {
            $potentialConfig = Join-Path $currentPath $configFileName

            if (Test-Path $potentialConfig) {
                $configPath = $potentialConfig
                Write-Verbose "Found config file: $configPath"
                break
            }
        }
        if ($configPath) { break }

        # Stop at project root (where ScriptRoot points)
        if ($currentPath -eq $ScriptRoot) {
            break
        }

        # Move up one directory
        $parentPath = Split-Path $currentPath -Parent

        # Stop if we can't go up further or reached root
        if (-not $parentPath -or $parentPath -eq $currentPath) {
            break
        }

        $currentPath = $parentPath
    }

    # If no config found, check at script root as fallback
    if (-not $configPath) {
        foreach ($configFileName in $configFileNames) {
            $fallbackConfig = Join-Path $ScriptRoot $configFileName
            if (Test-Path $fallbackConfig) {
                $configPath = $fallbackConfig
                Write-Verbose "Found config file at script root: $configPath"
                break
            }
        }
    }

    return $configPath
}


function Get-BoltConfigFile {
    <#
    .SYNOPSIS
        Loads the bolt.settings.json (legacy: bolt.config.json) file from the project root
    .DESCRIPTION
        Finds the config file with Find-BoltConfigFile and parses it.

        Returns an empty hashtable if the config file doesn't exist.
        Logs warnings for malformed JSON but doesn't fail.
    .PARAMETER ScriptRoot
        The effective script root (project root) to start searching from
    .PARAMETER TaskDirectory
        The task directory name (default: .build) to start the search
    .OUTPUTS
        Hashtable containing user-defined variables from the config file
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    $configPath = Find-BoltConfigFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Return empty hashtable if config doesn't exist
    if (-not $configPath) {
        Write-Verbose "No bolt.settings.json or bolt.config.json found, using empty configuration"
        return @{}
    }

    # Load and parse the config file
    try {
        $configContent = Get-Content -Path $configPath -Raw -ErrorAction Stop
        $config = $configContent | ConvertFrom-Json -AsHashtable -ErrorAction Stop

        Write-Verbose "Loaded config from: $configPath"
        return $config
    }
    catch {
        Write-Warning "Failed to load config from '$configPath': $_"
        Write-Warning "Using empty configuration. Please check the JSON syntax."
        return @{}
    }
}


function Test-BoltSettingsJson {
    <#
    .SYNOPSIS
        Checks settings JSON against bolt.settings.schema.json
    .DESCRIPTION
        Returns one message per problem, each naming the offending path (for example
        "... at '/Environment'"). Returns nothing when the JSON is valid.

        Invalid JSON syntax is always reported. The schema check is skipped, with a
        verbose message, when bolt.settings.schema.json is not next to bolt.ps1 or when
        this PowerShell cannot evaluate the schema, so it never blocks a working setup.
    .PARAMETER Json
        The settings JSON text to check
    .OUTPUTS
        String messages, one per problem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Json
    )

    if (-not (Test-Json -Json $Json -ErrorAction SilentlyContinue)) {
        return 'Cannot parse the JSON.'
    }

    $schemaPath = Join-Path -Path $PSScriptRoot -ChildPath 'bolt.settings.schema.json'
    if (-not (Test-Path -Path $schemaPath)) {
        Write-Verbose "Schema file not found at '$schemaPath', skipping schema validation"
        return
    }

    try {
        $schemaErrors = $null
        $null = Test-Json -Json $Json -SchemaFile $schemaPath -ErrorVariable schemaErrors -ErrorAction SilentlyContinue
    }
    catch {
        Write-Verbose "Schema validation is not available in this PowerShell: $_"
        return
    }

    foreach ($schemaError in $schemaErrors) {
        $schemaError.Exception.Message -replace '^The JSON is not valid with the schema:\s*', ''
    }
}


function Test-BoltSettingsFile {
    <#
    .SYNOPSIS
        Checks the project's settings file against the schema
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    .OUTPUTS
        $null when there is no settings file, otherwise an object with FileName and Errors
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    $configPath = Find-BoltConfigFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory
    if (-not $configPath) {
        return $null
    }

    $raw = Get-Content -Path $configPath -Raw -ErrorAction SilentlyContinue
    return [PSCustomObject]@{
        FileName = Split-Path -Path $configPath -Leaf
        Errors   = @(Test-BoltSettingsJson -Json "$raw")
    }
}


function Save-BoltConfigFile {
    <#
    .SYNOPSIS
        Saves the configuration hashtable to bolt.settings.json
    .DESCRIPTION
        Persists the configuration hashtable to bolt.settings.json in the project root.
        Creates the file if it doesn't exist, overwrites if it does.
        Uses ConvertTo-Json with -Depth 10 to handle nested objects.
    .PARAMETER Config
        The configuration hashtable to save
    .PARAMETER ScriptRoot
        The effective script root (project root) where config will be saved
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,

        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot
    )

    # Keep writing to a legacy bolt.config.json if that is what the project already uses
    $configPath = Join-Path $ScriptRoot "bolt.settings.json"
    $legacyPath = Join-Path $ScriptRoot "bolt.config.json"
    if (-not (Test-Path $configPath) -and (Test-Path $legacyPath)) {
        $configPath = $legacyPath
    }

    try {
        $jsonContent = $Config | ConvertTo-Json -Depth 10
        Set-Content -Path $configPath -Value $jsonContent -Encoding UTF8 -ErrorAction Stop

        Write-Verbose "Saved config to: $configPath"
        return $true
    }
    catch {
        Write-Error "Failed to save config to '$configPath': $_"
        return $false
    }
}


function Test-BoltSucceeded {
    <#
    .SYNOPSIS
        Tells whether a result is exactly one boolean $true
    .DESCRIPTION
        Add-BoltVariable and Remove-BoltVariable return $true or $false. If a later change made one
        of them also write other output, the caller would get an array, and an array is truthy.
        Only a single [bool] $true counts as success here.
    .PARAMETER Result
        The value a function returned
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [object]$Result
    )

    return ($Result -is [bool] -and $Result)
}


function Add-BoltVariable {
    <#
    .SYNOPSIS
        Adds or updates a variable in the Bolt configuration
    .DESCRIPTION
        Adds or updates a variable in bolt.settings.json. Supports dot notation for nested properties
        (e.g., "Colors.Header" to set a nested property). Validates parent object types and warns
        when overriding built-in variables.

        - Auto-creates parent objects when parent is undefined
        - Throws error if parent is a primitive type (string, number, etc.)
        - Warns when overriding built-in variables (ProjectRoot, TaskDirectory, etc.)
    .PARAMETER Name
        Variable name (supports dot notation for nested properties)
    .PARAMETER Value
        Variable value (string)
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    # Warn if overriding built-in variables
    $builtInVars = @('ProjectRoot', 'TaskDirectory', 'TaskDirectoryPath', 'TaskScriptRoot', 'TaskName', 'Colors', 'GitRoot', 'GitBranch')
    $rootVarName = ($Name -split '\.')[0]

    if ($builtInVars -contains $rootVarName) {
        Write-Warning "Variable '$Name' overrides a built-in variable. This may affect task behavior."
    }

    # Load current config
    $config = Get-BoltConfigFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Handle dot notation for nested properties
    if ($Name -match '\.') {
        $parts = $Name -split '\.'
        $current = $config

        # Navigate/create parent objects
        for ($i = 0; $i -lt ($parts.Count - 1); $i++) {
            $part = $parts[$i]

            if (-not $current.ContainsKey($part)) {
                # Create parent object if it doesn't exist
                $current[$part] = @{}
                Write-Verbose "Created parent object: $part"
            }
            elseif ($current[$part] -isnot [hashtable] -and $current[$part] -isnot [System.Collections.IDictionary]) {
                # Parent exists but is not an object - this is an error
                $parentPath = ($parts[0..$i] -join '.')
                throw "Cannot set '$Name': parent '$parentPath' is a primitive value ($(($current[$part]).GetType().Name)). Remove the parent variable first or use a different name."
            }

            $current = $current[$part]
        }

        # Set the final property
        $finalKey = $parts[-1]
        $current[$finalKey] = $Value
        Write-Verbose "Set $Name = $Value"
    }
    else {
        # Simple variable (no dot notation)
        $config[$Name] = $Value
        Write-Verbose "Set $Name = $Value"
    }

    # Refuse to write settings that do not match the schema
    $schemaErrors = @(Test-BoltSettingsJson -Json ($config | ConvertTo-Json -Depth 10))
    if ($schemaErrors.Count -gt 0) {
        throw "Cannot set '$Name': the resulting settings do not match the schema:`n  - $($schemaErrors -join "`n  - ")"
    }

    # Save config
    $saved = Save-BoltConfigFile -Config $config -ScriptRoot $ScriptRoot

    if ($saved) {
        # Invalidate cache so next task execution picks up new config
        $script:CachedConfigJson = $null
        Write-Verbose "Configuration cache invalidated"

        Write-Host "Variable '$Name' set to '$Value'" -ForegroundColor Green
        return $true
    }
    else {
        return $false
    }
}


function Remove-BoltVariable {
    <#
    .SYNOPSIS
        Removes a variable from the Bolt configuration
    .DESCRIPTION
        Removes a variable from bolt.settings.json. Supports dot notation for nested properties.
        Cascade deletes empty parent objects after removing the variable.
    .PARAMETER Name
        Variable name (supports dot notation for nested properties)
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    .PARAMETER FailureReason
        Optional. On a $false result it is set to 'NotFound' (the name does not exist) or
        'NotSaved' (the settings file could not be saved). The return value stays $true or $false.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build",

        [Parameter(Mandatory = $false)]
        [ref]$FailureReason
    )

    # Load current config
    $config = Get-BoltConfigFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Handle dot notation for nested properties
    if ($Name -match '\.') {
        $parts = $Name -split '\.'
        $current = $config
        $parents = @()

        # Navigate to the property
        for ($i = 0; $i -lt ($parts.Count - 1); $i++) {
            $part = $parts[$i]

            if (-not $current.ContainsKey($part)) {
                Write-Warning "Variable '$Name' does not exist in configuration"
                if ($FailureReason) { $FailureReason.Value = 'NotFound' }
                return $false
            }

            $parents += @{ Object = $current; Key = $part }
            $current = $current[$part]
        }

        # Remove the final property
        $finalKey = $parts[-1]

        if (-not $current.ContainsKey($finalKey)) {
            Write-Warning "Variable '$Name' does not exist in configuration"
            if ($FailureReason) { $FailureReason.Value = 'NotFound' }
            return $false
        }

        $current.Remove($finalKey)
        Write-Verbose "Removed $Name"

        # Cascade delete empty parents
        for ($i = $parents.Count - 1; $i -ge 0; $i--) {
            $parent = $parents[$i]
            $childObj = $parent.Object[$parent.Key]

            if ($childObj -is [hashtable] -and $childObj.Count -eq 0) {
                $parent.Object.Remove($parent.Key)
                Write-Verbose "Removed empty parent: $($parent.Key)"
            }
            else {
                break  # Stop if parent is not empty
            }
        }
    }
    else {
        # Simple variable (no dot notation)
        if (-not $config.ContainsKey($Name)) {
            Write-Warning "Variable '$Name' does not exist in configuration"
            if ($FailureReason) { $FailureReason.Value = 'NotFound' }
            return $false
        }

        $config.Remove($Name)
        Write-Verbose "Removed $Name"
    }

    # Refuse to write settings that do not match the schema
    $schemaErrors = @(Test-BoltSettingsJson -Json ($config | ConvertTo-Json -Depth 10))
    if ($schemaErrors.Count -gt 0) {
        throw "Cannot remove '$Name': the resulting settings do not match the schema:`n  - $($schemaErrors -join "`n  - ")"
    }

    # Save config
    $saved = Save-BoltConfigFile -Config $config -ScriptRoot $ScriptRoot

    if ($saved) {
        # Invalidate cache so next task execution picks up updated config
        $script:CachedConfigJson = $null
        Write-Verbose "Configuration cache invalidated"

        Write-Host "Variable '$Name' removed" -ForegroundColor Green
        return $true
    }
    else {
        if ($FailureReason) { $FailureReason.Value = 'NotSaved' }
        return $false
    }
}


# Script-level variable for caching serialized config JSON
$script:CachedConfigJson = $null


function Get-BoltConfig {
    <#
    .SYNOPSIS
        Builds the complete Bolt configuration object
    .DESCRIPTION
        Returns a PSCustomObject containing built-in variables merged with user-defined
        variables from bolt.settings.json. Includes performance caching - the serialized
        JSON is computed once per bolt.ps1 invocation and reused for all tasks.

        Built-in variables:
        - ProjectRoot: Absolute path to project root
        - TaskDirectory: Name of task directory (e.g., ".build")
        - TaskDirectoryPath: Absolute path to task directory
        - TaskScriptRoot: Directory of current task script (runtime only)
        - TaskName: Name of current task (runtime only)
        - Colors: Standard color scheme (Header, Success, Error, Warning, Info)
        - GitRoot: Git repository root (if in a repo)
        - GitBranch: Current git branch (if in a repo)
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    .PARAMETER TaskScriptRoot
        The directory of the current task script (injected at runtime)
    .PARAMETER TaskName
        The name of the current task (injected at runtime)
    .OUTPUTS
        PSCustomObject with built-in and user-defined variables
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build",

        [Parameter(Mandatory = $false)]
        [string]$TaskScriptRoot = $null,

        [Parameter(Mandatory = $false)]
        [string]$TaskName = $null
    )

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    # Load user-defined variables from config file
    $userConfig = Get-BoltConfigFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Build configuration object with built-ins
    $config = @{
        # Project structure
        ProjectRoot = $ScriptRoot
        TaskDirectory = $TaskDirectory
        TaskDirectoryPath = Join-Path $ScriptRoot $TaskDirectory

        # Task context (runtime values, may be null during non-task operations)
        TaskScriptRoot = $TaskScriptRoot
        TaskName = $TaskName

        # Standard color scheme
        Colors = @{
            Header = 'Cyan'
            Success = 'Green'
            Error = 'Red'
            Warning = 'Yellow'
            Info = 'Gray'
        }
    }

    # Add Git information if available
    try {
        $gitRoot = git rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitRoot) {
            $config['GitRoot'] = $gitRoot.Trim()
        }

        $gitBranch = git rev-parse --abbrev-ref HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitBranch) {
            $config['GitBranch'] = $gitBranch.Trim()
        }
    }
    catch {
        # Git not available or not in a repo - skip git variables
        Write-Verbose "Git information not available: $_"
    }

    # Merge user-defined variables (user config overrides built-ins if conflicts exist)
    foreach ($key in $userConfig.Keys) {
        if ($config.ContainsKey($key)) {
            Write-Verbose "User config overrides built-in variable: $key"
        }
        $config[$key] = $userConfig[$key]
    }

    $stopwatch.Stop()
    Write-Verbose "Configuration built in $($stopwatch.ElapsedMilliseconds)ms"

    # Convert to PSCustomObject for clean JSON serialization
    return [PSCustomObject]$config
}


function Get-CachedBoltConfigJson {
    <#
    .SYNOPSIS
        Returns cached or newly serialized Bolt configuration JSON
    .DESCRIPTION
        Caches the serialized JSON string for performance. The config is computed once
        per bolt.ps1 invocation and reused for all task executions.
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    .OUTPUTS
        JSON string representation of the configuration
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    # Return cached version if available
    if ($script:CachedConfigJson) {
        Write-Verbose "Using cached configuration JSON"
        return $script:CachedConfigJson
    }

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    # Build config without task-specific context (will be injected per task)
    $config = Get-BoltConfig -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Serialize to JSON
    $script:CachedConfigJson = $config | ConvertTo-Json -Depth 10 -Compress

    $stopwatch.Stop()
    Write-Verbose "Configuration serialized and cached in $($stopwatch.ElapsedMilliseconds)ms"

    return $script:CachedConfigJson
}


function Show-BoltVariables {
    <#
    .SYNOPSIS
        Displays all Bolt configuration variables
    .DESCRIPTION
        Shows both built-in variables (provided by Bolt) and user-defined variables
        (from bolt.settings.json) in an organized format.
    .PARAMETER ScriptRoot
        The effective script root (project root)
    .PARAMETER TaskDirectory
        The task directory name (default: .build)
    .OUTPUTS
        Formatted output showing categorized variables
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptRoot,

        [Parameter(Mandatory = $false)]
        [string]$TaskDirectory = ".build"
    )

    Write-Host "`nBolt Configuration Variables" -ForegroundColor Cyan
    Write-Host "Script usage: `$BoltConfig.VariableName`n" -ForegroundColor Cyan

    # Warn (but still list) when the settings file does not match the schema
    $settingsCheck = Test-BoltSettingsFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory
    if ($settingsCheck -and $settingsCheck.Errors.Count -gt 0) {
        Write-Warning "$($settingsCheck.FileName) does not match the schema (bolt.settings.schema.json):`n  - $($settingsCheck.Errors -join "`n  - ")"
    }

    # Get full config
    $config = Get-BoltConfig -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory

    # Define built-in variable names
    $builtInNames = @(
        'ProjectRoot',
        'TaskDirectory',
        'TaskDirectoryPath',
        'TaskScriptRoot',
        'TaskName',
        'Colors',
        'GitRoot',
        'GitBranch'
    )

    # Categorize variables (config is PSCustomObject, use PSObject.Properties)
    $builtInVars = @{}
    $userVars = @{}

    foreach ($property in $config.PSObject.Properties) {
        $key = $property.Name
        $value = $property.Value

        if ($builtInNames -contains $key) {
            $builtInVars[$key] = $value
        }
        else {
            $userVars[$key] = $value
        }
    }
    # Display built-in variables
    Write-Host "Built-in Variables:" -ForegroundColor Yellow
    if ($builtInVars.Count -eq 0) {
        Write-Host "  (none)" -ForegroundColor Gray
    }
    else {
        foreach ($key in ($builtInVars.Keys | Sort-Object)) {
            $value = $builtInVars[$key]
            if ($null -eq $value) {
                Write-Host "  $key = `$null" -ForegroundColor Gray
            }
            elseif ($value -is [hashtable]) {
                Write-Host "  $key = @{" -ForegroundColor Gray
                foreach ($subKey in ($value.Keys | Sort-Object)) {
                    Write-Host "    $subKey = $($value[$subKey])" -ForegroundColor DarkGray
                }
                Write-Host "  }" -ForegroundColor Gray
            }
            else {
                Write-Host "  $key = $value" -ForegroundColor Gray
            }
        }
    }

    # Display user-defined variables
    Write-Host "User-Defined Variables:" -ForegroundColor Yellow
    if ($userVars.Count -eq 0) {
        Write-Host "  (none - create bolt.settings.json to add variables)" -ForegroundColor Gray
    }
    else {
        foreach ($key in ($userVars.Keys | Sort-Object)) {
            $value = $userVars[$key]
            if ($null -eq $value) {
                Write-Host "  $key = `$null" -ForegroundColor Gray
            }
            elseif ($value -is [hashtable]) {
                Write-Host "  $key = @{" -ForegroundColor Gray
                foreach ($subKey in ($value.Keys | Sort-Object)) {
                    Write-Host "    $subKey = $($value[$subKey])" -ForegroundColor DarkGray
                }
                Write-Host "  }" -ForegroundColor Gray
            }
            else {
                Write-Host "  $key = $value" -ForegroundColor Gray
            }
        }
    }
}


function Invoke-CheckGitIndex {
    <#
    .SYNOPSIS
        Checks if the git index is clean
    .DESCRIPTION
        Verifies there are no uncommitted changes in the git repository.
        This task uses Get-GitStatus utility function and provides user-friendly output.
    #>
    [CmdletBinding()]
    param()

    Write-Host "Checking git index status..." -ForegroundColor Cyan

    # Use the pure utility function to get git status
    $gitStatus = Get-GitStatus

    # Handle errors
    if ($null -ne $gitStatus.ErrorMessage) {
        Write-Error $gitStatus.ErrorMessage
        return $false
    }

    # Check if clean
    if ($gitStatus.IsClean) {
        Write-Host "✓ Git index is clean - no uncommitted changes" -ForegroundColor Green
        return $true
    } else {
        Write-Host "✗ Git index is dirty - uncommitted changes detected:" -ForegroundColor Red
        Write-Host ""

        # SECURITY: Validate git output before display (P0 - Output Validation)
        $rawGitOutput = (git status --short 2>&1) -join "`n"
        $sanitizedOutput = Test-CommandOutput -Output $rawGitOutput
        Write-Host $sanitizedOutput

        Write-Host ""
        Write-Warning "Please commit or stash your changes before proceeding"
        return $false
    }
}

function Get-CoreTasks {
    <#
    .SYNOPSIS
        Returns metadata for all core tasks built into this script
    #>
    return @{
        'check-index' = @{
            Names        = @('check-index', 'check')
            Description  = 'Checks if the git index is clean (no uncommitted changes)'
            Dependencies = @()
            Function     = 'Invoke-CheckGitIndex'
            IsCore       = $true
        }
        'check'       = @{
            Names        = @('check-index', 'check')
            Description  = 'Checks if the git index is clean (no uncommitted changes)'
            Dependencies = @()
            Function     = 'Invoke-CheckGitIndex'
            IsCore       = $true
        }
    }
}

function Get-ProjectTasks {
    <#
    .SYNOPSIS
        Discovers and loads project-specific tasks from .build directory
    #>
    param(
        [string]$BuildPath,
        [string]$Namespace = $null
    )

    $tasks = @{}

    if (-not (Test-Path -Path $BuildPath)) {
        return $tasks
    }

    # Function to parse task metadata from script files
    function Get-TaskMetadata {
        param(
            $FilePath,
            $TaskNamespace
        )

        $lines = Get-Content -Path $FilePath -First 30 -ErrorAction SilentlyContinue
        $content = $lines -join "`n"
        $metadata = @{
            Names                  = @()
            Description            = ''
            Dependencies           = @()
            ScriptPath             = $FilePath
            IsCore                 = $false
            UsedFilenameFallback   = $false
            Namespace              = $TaskNamespace
        }

        # Extract task names
        if ($content -match '(?m)^#\s*TASK:\s*(.+)$') {
            $taskNames = $Matches[1] -split ',' | ForEach-Object {
                $taskName = $_.Trim()

                # SECURITY: Validate task name format (P0 - Task Name Validation)
                if ($taskName -cnotmatch '^[a-z0-9][a-z0-9\-]*$') {
                    Write-Warning "Invalid task name format '$taskName' in $FilePath (only lowercase letters, numbers, and hyphens allowed)"
                    return $null
                }

                # Enforce reasonable length
                if ($taskName.Length -gt 50) {
                    Write-Warning "Task name too long (max 50 chars): $taskName"
                    return $null
                }

                return $taskName
            } | Where-Object { $null -ne $_ }

            if ($taskNames.Count -gt 0) {
                $metadata.Names = @($taskNames)
            }
        } else {
            # if there is no TASK tag, use the noun portion of the filename as the task name
            # Extract task name: Invoke-My-Custom-Task -> my-custom-task
            # Split on '-', skip first part (verb), join remaining with '-', convert to lowercase
            $parts = (Get-Item -Path $FilePath).BaseName -split '-'
            if ($parts.Count -gt 1) {
                $taskName = ($parts[1..($parts.Count-1)] -join '-').ToLower()
            } else {
                $taskName = $parts[0].ToLower()
            }
            $metadata.Names = @($taskName)

            # Mark that this task used filename fallback (no # TASK: metadata)
            $metadata.UsedFilenameFallback = $true

            # Warn about filename fallback unless disabled via environment variable
            if (-not $env:BOLT_NO_FALLBACK_WARNINGS) {
                $fileName = Split-Path -Path $FilePath -Leaf
                Write-Warning "Task file '$fileName' does not have a # TASK: metadata tag. Using filename fallback to derive task name '$taskName'. To disable this warning, set: `$env:BOLT_NO_FALLBACK_WARNINGS = 1"
            }
        }

        # Extract description
        if ($content -match '(?m)^#\s*DESCRIPTION:[ \t]*([^\r\n]*)') {
            $metadata.Description = $Matches[1].Trim()
        }

        # Extract dependencies
        if ($content -match '(?m)^#\s*DEPENDS:(.*)$') {
            $depString = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($depString)) {
                $metadata.Dependencies = @($depString -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            }
        }

        return $metadata
    }

    # Load tasks from directory (only process Invoke-*.ps1 files)
    $buildFiles = Get-ChildItem -Path $BuildPath -Filter "Invoke-*.ps1" -File -Force
    foreach ($file in $buildFiles) {
        $metadata = Get-TaskMetadata -FilePath $file.FullName -TaskNamespace $Namespace
        foreach ($name in $metadata.Names) {
            $tasks[$name] = $metadata
        }
    }

    return $tasks
}

function Get-ProjectTasksFromMultipleDirectories {
    <#
    .SYNOPSIS
        Discovers tasks from multiple namespaced subdirectories under .build/
    .DESCRIPTION
        Scans for subdirectories under .build/ (e.g., .build/bicep, .build/golang), extracts namespace from
        subdirectory names, and collects all tasks with namespace-prefixed names (e.g., bicep-lint, golang-test).
    .PARAMETER ScriptRoot
        The root directory to scan for build directories
    .RETURNS
        Hashtable of tasks with namespace-prefixed names
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ScriptRoot
    )

    $allProjectTasks = @{}

    # Check if .build directory exists
    $defaultBuildPath = Join-Path -Path $ScriptRoot -ChildPath '.build'
    if (-not (Test-Path -Path $defaultBuildPath -PathType Container)) {
        return $allProjectTasks
    }

    # First, scan for tasks directly in .build/ (root level, no namespace)
    $rootTasks = Get-ProjectTasks -BuildPath $defaultBuildPath -Namespace $null
    foreach ($taskName in $rootTasks.Keys) {
        $allProjectTasks[$taskName] = $rootTasks[$taskName]
    }

    # Find all subdirectories under .build/ as namespaces
    $namespacedDirs = Get-ChildItem -Path $defaultBuildPath -Directory -Force -ErrorAction SilentlyContinue
    foreach ($dir in $namespacedDirs) {
        # Extract namespace from directory name (bicep, golang, etc.)
        $namespace = $dir.Name
        
        # Validate namespace format (lowercase letters, numbers, hyphens only)
        # Use -cmatch for case-sensitive matching
        if ($namespace -cmatch '^[a-z0-9][a-z0-9\-]*$') {
            # Get tasks from this namespace directory
            $tasks = Get-ProjectTasks -BuildPath $dir.FullName -Namespace $namespace
            
            # Prefix each task name with namespace
            foreach ($taskName in $tasks.Keys) {
                $taskMetadata = $tasks[$taskName]
                $prefixedTaskName = "$namespace-$taskName"
                
                # Update the task metadata to include the prefixed name
                $taskMetadata.Names = @($prefixedTaskName)
                
                # Add to all tasks with prefixed name
                $allProjectTasks[$prefixedTaskName] = $taskMetadata
            }
        }
        else {
            Write-Warning "Skipping directory '$($dir.Name)' - namespace contains invalid characters (only lowercase letters, numbers, and hyphens allowed)"
        }
    }

    return $allProjectTasks
}

function Get-AllTasks {
    <#
    .SYNOPSIS
        Returns all available tasks (core + project-specific)
    .DESCRIPTION
        When using the default '.build' directory, automatically discovers tasks from
        all namespaced directories (.build, .build-bicep, .build-golang, etc.).
        When using a custom -TaskDirectory, only loads tasks from that specific directory.
    #>
    param(
        [string]$TaskDirectory,
        [string]$ScriptRoot = $PSScriptRoot
    )

    $allTasks = @{}

    # Get core tasks
    $coreTasks = Get-CoreTasks
    foreach ($key in $coreTasks.Keys) {
        $allTasks[$key] = $coreTasks[$key]
    }

    # Determine if we're using the default .build directory or a custom directory
    $isDefaultDirectory = ($TaskDirectory -eq '.build')

    if ($isDefaultDirectory) {
        # Use multi-directory discovery for default .build
        # This automatically scans .build, .build-bicep, .build-golang, etc.
        $projectTasks = Get-ProjectTasksFromMultipleDirectories -ScriptRoot $ScriptRoot
    }
    else {
        # Custom directory specified - use single directory discovery
        # SECURITY: Runtime path validation (P1 - Runtime Path Validation)
        # This is defense-in-depth: parameter validation should catch most issues,
        # but we validate again at runtime to ensure resolved paths stay within project

        # Resolve the full path
        if ([System.IO.Path]::IsPathRooted($TaskDirectory)) {
            $buildPath = $TaskDirectory
        } else {
            $buildPath = Join-Path -Path $ScriptRoot -ChildPath $TaskDirectory
        }

        # Get the resolved absolute paths for comparison
        $resolvedPath = [System.IO.Path]::GetFullPath($buildPath)
        $projectRoot = [System.IO.Path]::GetFullPath($ScriptRoot)

        # Ensure the resolved path is within project directory
        if (-not $resolvedPath.StartsWith($projectRoot, [StringComparison]::OrdinalIgnoreCase)) {
            Write-Warning "TaskDirectory resolves outside project directory: $TaskDirectory"
            Write-Warning "Project root: $projectRoot"
            Write-Warning "Resolved path: $resolvedPath"
            throw "TaskDirectory must resolve to a path within the project directory"
        }

        $projectTasks = Get-ProjectTasks -BuildPath $resolvedPath -Namespace $null
    }

    # Project tasks override core tasks if there's a naming conflict
    foreach ($key in $projectTasks.Keys) {
        if ($allTasks.ContainsKey($key)) {
            Write-Warning "Project task '$key' is overriding core task"
        }
        $allTasks[$key] = $projectTasks[$key]
    }

    return $allTasks
}

function Show-TaskOutline {
    <#
    .SYNOPSIS
        Displays the task dependency tree without executing tasks
    #>
    param(
        [string[]]$TaskNames,
        [hashtable]$AllTasks,
        [bool]$SkipDependencies = $false
    )

    function Resolve-DependencyWithNamespace {
        <#
        .SYNOPSIS
            Resolves a dependency name to an actual task, respecting namespace priority
        #>
        param(
            [string]$DependencyName,
            [string]$CurrentNamespace,
            [hashtable]$Tasks
        )

        # If current task has a namespace, first try namespace-prefixed dependency
        if ($CurrentNamespace) {
            $namespacedDep = "$CurrentNamespace-$DependencyName"
            if ($Tasks.ContainsKey($namespacedDep)) {
                return $namespacedDep
            }
        }

        # Fall back to non-namespaced dependency
        if ($Tasks.ContainsKey($DependencyName)) {
            return $DependencyName
        }

        # Not found
        return $null
    }

    function Get-ExecutionOrder {
        param(
            [string]$TaskName,
            [hashtable]$Tasks,
            [hashtable]$Visited = @{},
            [System.Collections.ArrayList]$Order
        )

        if ($Visited.ContainsKey($TaskName)) {
            return
        }

        $Visited[$TaskName] = $true

        if ($Tasks.ContainsKey($TaskName)) {
            $taskInfo = $Tasks[$TaskName]

            # Process dependencies first with namespace awareness
            foreach ($dep in $taskInfo.Dependencies) {
                $resolvedDep = Resolve-DependencyWithNamespace -DependencyName $dep -CurrentNamespace $taskInfo.Namespace -Tasks $Tasks
                if ($resolvedDep) {
                    Get-ExecutionOrder -TaskName $resolvedDep -Tasks $Tasks -Visited $Visited -Order $Order
                }
            }

            # Add current task
            [void]$Order.Add($TaskName)
        }
    }

    function Show-DependencyTree {
        param(
            [string]$TaskName,
            [hashtable]$Tasks,
            [int]$Indent = 0,
            [bool]$IsLast = $true,
            [string]$Prefix = ""
        )

        $taskInfo = $Tasks[$TaskName]
        $primaryName = $taskInfo.Names[0]

        # Determine tree characters
        if ($Indent -eq 0) {
            $branch = ""
            $connector = ""
        } else {
            $branch = if ($IsLast) { "└── " } else { "├── " }
            $connector = if ($IsLast) { "    " } else { "│   " }
        }

        # Display task name with description
        $taskDisplay = $primaryName
        if (-not [string]::IsNullOrWhiteSpace($taskInfo.Description)) {
            Write-Host "$Prefix$branch" -NoNewline -ForegroundColor Gray
            Write-Host $taskDisplay -NoNewline -ForegroundColor Cyan
            Write-Host " ($($taskInfo.Description))" -ForegroundColor Gray
        } else {
            Write-Host "$Prefix$branch" -NoNewline -ForegroundColor Gray
            Write-Host $taskDisplay -ForegroundColor Cyan
        }

        # Show dependencies recursively
        if ($taskInfo.Dependencies.Count -gt 0 -and -not $SkipDependencies) {
            $depCount = $taskInfo.Dependencies.Count
            for ($i = 0; $i -lt $depCount; $i++) {
                $dep = $taskInfo.Dependencies[$i]
                $isLastDep = ($i -eq $depCount - 1)

                # Resolve dependency with namespace awareness
                $resolvedDep = Resolve-DependencyWithNamespace -DependencyName $dep -CurrentNamespace $taskInfo.Namespace -Tasks $Tasks

                if ($resolvedDep) {
                    Show-DependencyTree -TaskName $resolvedDep -Tasks $Tasks -Indent ($Indent + 1) -IsLast $isLastDep -Prefix "$Prefix$connector"
                } else {
                    # Missing dependency
                    $depBranch = if ($isLastDep) { "└── " } else { "├── " }
                    Write-Host "$Prefix$connector$depBranch" -NoNewline -ForegroundColor Gray
                    Write-Host $dep -NoNewline -ForegroundColor Red
                    Write-Host " (NOT FOUND)" -ForegroundColor Red
                }
            }
        } elseif ($SkipDependencies -and $taskInfo.Dependencies.Count -gt 0) {
            Write-Host "$Prefix$connector" -NoNewline -ForegroundColor Gray
            Write-Host "(Dependencies skipped: $($taskInfo.Dependencies -join ', '))" -ForegroundColor Yellow
        }
    }

    # Header
    Write-Host ""
    Write-Host "Task execution plan for: " -NoNewline -ForegroundColor Cyan
    Write-Host ($TaskNames -join ', ') -ForegroundColor White

    if ($SkipDependencies) {
        Write-Host "(Dependencies will be skipped with -Only flag)" -ForegroundColor Yellow
    }

    Write-Host ""

    # Show dependency tree for each task
    foreach ($taskName in $TaskNames) {
        if ($AllTasks.ContainsKey($taskName)) {
            Show-DependencyTree -TaskName $taskName -Tasks $AllTasks
            Write-Host ""
        } else {
            Write-Host "$taskName " -NoNewline -ForegroundColor Red
            Write-Host "(NOT FOUND)" -ForegroundColor Red
            Write-Host ""
        }
    }

    # Calculate and show execution order
    $executionOrder = New-Object System.Collections.ArrayList
    $visited = @{}

    foreach ($taskName in $TaskNames) {
        if ($AllTasks.ContainsKey($taskName)) {
            if ($SkipDependencies) {
                [void]$executionOrder.Add($taskName)
            } else {
                Get-ExecutionOrder -TaskName $taskName -Tasks $AllTasks -Visited $visited -Order $executionOrder
            }
        }
    }

    if ($executionOrder.Count -gt 0) {
        Write-Host "Execution order:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $executionOrder.Count; $i++) {
            Write-Host "  $($i + 1). $($executionOrder[$i])" -ForegroundColor White
        }
        Write-Host ""
    }
}

function Test-TaskMetadata {
    <#
    .SYNOPSIS
        Validates task file metadata and structure
    .DESCRIPTION
        Checks task files for required metadata (TASK, DESCRIPTION) and proper exit codes.
        Returns a hashtable with validation results.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FilePath
    )

    $result = @{
        FilePath = $FilePath
        FileName = Split-Path -Path $FilePath -Leaf
        TaskName = $null
        HasTaskMetadata = $false
        HasDescription = $false
        DescriptionValue = $null
        HasExitCode = $false
        HasDependsMetadata = $false
        DependenciesValue = $null
        TaskNameValid = $true
        Issues = @()
        Status = 'Pass'
    }

    try {
        # Read first 30 lines for metadata
        $lines = Get-Content -Path $FilePath -First 30 -ErrorAction Stop
        $content = $lines -join "`n"

        # Read entire file to check for exit codes
        $fullContent = Get-Content -Path $FilePath -Raw -ErrorAction Stop

        # Check for TASK metadata
        if ($content -match '(?m)^#\s*TASK:\s*(.+)$') {
            $result.HasTaskMetadata = $true
            $taskNames = $Matches[1].Trim()
            $result.TaskName = $taskNames -split ',' | ForEach-Object { $_.Trim() } | Select-Object -First 1

            # Validate task name format
            $firstTaskName = $result.TaskName
            if ($firstTaskName -cnotmatch '^[a-z0-9][a-z0-9\-]*$') {
                $result.TaskNameValid = $false
                $result.Issues += "Invalid task name format: '$firstTaskName' (only lowercase letters, numbers, and hyphens allowed)"
                $result.Status = 'Fail'
            }
            if ($firstTaskName.Length -gt 50) {
                $result.TaskNameValid = $false
                $result.Issues += "Task name too long: '$firstTaskName' (max 50 characters)"
                $result.Status = 'Fail'
            }
        }
        else {
            # Check if using filename fallback
            $parts = (Get-Item -Path $FilePath).BaseName -split '-'
            if ($parts.Count -gt 1) {
                $result.TaskName = ($parts[1..($parts.Count-1)] -join '-').ToLower()
            } else {
                $result.TaskName = $parts[0].ToLower()
            }
            $result.Issues += "Missing TASK metadata (using filename fallback: '$($result.TaskName)')"
            if ($result.Status -eq 'Pass') {
                $result.Status = 'Warning'
            }
        }

        # Check for DESCRIPTION metadata
        if ($content -match '(?m)^#\s*DESCRIPTION:[ \t]*([^\r\n]*)') {
            $result.HasDescription = $true
            $result.DescriptionValue = $Matches[1].Trim()
            
            # Check if description is placeholder or empty
            if ([string]::IsNullOrWhiteSpace($result.DescriptionValue) -or 
                $result.DescriptionValue -match 'TODO|Add description') {
                $result.Issues += "Description is placeholder or empty"
                if ($result.Status -eq 'Pass') {
                    $result.Status = 'Warning'
                }
            }
        }
        else {
            $result.Issues += "Missing DESCRIPTION metadata"
            if ($result.Status -eq 'Pass') {
                $result.Status = 'Warning'
            }
        }

        # Check for DEPENDS metadata (presence check, not required to have dependencies)
        if ($content -match '(?m)^#\s*DEPENDS:(.*)$') {
            $result.HasDependsMetadata = $true
            $depString = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($depString)) {
                $result.DependenciesValue = $depString
            }
        }
        else {
            $result.Issues += "Missing DEPENDS metadata"
            if ($result.Status -eq 'Pass') {
                $result.Status = 'Warning'
            }
        }

        # Check for exit code
        if ($fullContent -match '(?m)^\s*exit\s+[01]\s*$') {
            $result.HasExitCode = $true
        }
        else {
            $result.Issues += "Missing explicit exit code (exit 0 or exit 1)"
            if ($result.Status -eq 'Pass') {
                $result.Status = 'Warning'
            }
        }

    }
    catch {
        $result.Status = 'Error'
        $result.Issues += "Error reading file: $_"
    }

    return $result
}

function Show-ValidationReport {
    <#
    .SYNOPSIS
        Displays validation results in a formatted report
    .DESCRIPTION
        Shows validation results for all task files in a table format with color-coding.
        When a settings file exists, it is also checked against bolt.settings.schema.json
        and any problem counts as a failure.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$AllTasks,
        
        [Parameter(Mandatory)]
        [string]$TaskDirectory,

        [Parameter(Mandatory = $false)]
        [string]$ScriptRoot
    )

    Write-Host ""
    Write-Host "Task Validation Report" -ForegroundColor Cyan
    Write-Host ("=" * 80) -ForegroundColor Gray
    Write-Host ""

    # Check the settings file against the schema (skipped when there is no settings file)
    $settingsFailed = $false
    $settingsCheck = if ($ScriptRoot) { Test-BoltSettingsFile -ScriptRoot $ScriptRoot -TaskDirectory $TaskDirectory } else { $null }
    if ($settingsCheck) {
        $settingsFailed = $settingsCheck.Errors.Count -gt 0
        Write-Host "Settings: " -NoNewline -ForegroundColor Gray
        Write-Host $settingsCheck.FileName -NoNewline -ForegroundColor White
        Write-Host " | " -NoNewline -ForegroundColor Gray
        if ($settingsFailed) {
            Write-Host "✗ FAIL" -ForegroundColor Red
            foreach ($settingsError in $settingsCheck.Errors) {
                Write-Host "  Issue: " -NoNewline -ForegroundColor Yellow
                Write-Host $settingsError -ForegroundColor Gray
            }
        }
        else {
            Write-Host "✓ PASS" -ForegroundColor Green
        }
        Write-Host ""
    }

    # Get all unique task files (excluding core tasks)
    $taskFiles = @{}
    foreach ($taskKey in $AllTasks.Keys) {
        $taskInfo = $AllTasks[$taskKey]
        if (-not $taskInfo.IsCore -and $taskInfo.ScriptPath) {
            $taskFiles[$taskInfo.ScriptPath] = $taskInfo
        }
    }

    if ($taskFiles.Count -eq 0) {
        Write-Host "No project tasks found in '$TaskDirectory' directory." -ForegroundColor Yellow
        Write-Host ""
        if ($settingsFailed) {
            return 1
        }
        return
    }

    # Validate each task file
    $validationResults = @()
    foreach ($filePath in $taskFiles.Keys) {
        $validationResults += Test-TaskMetadata -FilePath $filePath
    }

    # Display results in table format
    $passCount = 0
    $warningCount = 0
    $failCount = if ($settingsFailed) { 1 } else { 0 }

    foreach ($result in $validationResults | Sort-Object FileName) {
        # Status indicator with color
        $statusDisplay = switch ($result.Status) {
            'Pass' { 
                $passCount++
                "✓ PASS"
            }
            'Warning' { 
                $warningCount++
                "⚠ WARN"
            }
            'Fail' { 
                $failCount++
                "✗ FAIL"
            }
            'Error' { 
                $failCount++
                "✗ ERROR"
            }
        }

        $statusColor = switch ($result.Status) {
            'Pass' { 'Green' }
            'Warning' { 'Yellow' }
            'Fail' { 'Red' }
            'Error' { 'Red' }
        }

        # Task info line
        Write-Host "File: " -NoNewline -ForegroundColor Gray
        Write-Host $result.FileName -NoNewline -ForegroundColor White
        Write-Host " | Task: " -NoNewline -ForegroundColor Gray
        Write-Host $result.TaskName -NoNewline -ForegroundColor White
        Write-Host " | " -NoNewline -ForegroundColor Gray
        Write-Host $statusDisplay -ForegroundColor $statusColor

        # Metadata checks
        Write-Host "  TASK: " -NoNewline -ForegroundColor Gray
        Write-Host $(if ($result.HasTaskMetadata) { "✓" } else { "✗" }) -ForegroundColor $(if ($result.HasTaskMetadata) { "Green" } else { "Red" })
        
        Write-Host "  DESCRIPTION: " -NoNewline -ForegroundColor Gray
        Write-Host $(if ($result.HasDescription) { "✓" } else { "✗" }) -NoNewline -ForegroundColor $(if ($result.HasDescription) { "Green" } else { "Red" })
        if ($result.HasDescription -and $result.DescriptionValue) {
            Write-Host " ($($result.DescriptionValue.Substring(0, [Math]::Min(50, $result.DescriptionValue.Length)))...)" -ForegroundColor DarkGray
        } else {
            Write-Host ""
        }

        Write-Host "  DEPENDS: " -NoNewline -ForegroundColor Gray
        Write-Host $(if ($result.HasDependsMetadata) { "✓" } else { "✗" }) -NoNewline -ForegroundColor $(if ($result.HasDependsMetadata) { "Green" } else { "Red" })
        if ($result.DependenciesValue) {
            Write-Host " ($($result.DependenciesValue))" -ForegroundColor DarkGray
        } else {
            Write-Host ""
        }

        Write-Host "  Exit Code: " -NoNewline -ForegroundColor Gray
        Write-Host $(if ($result.HasExitCode) { "✓" } else { "✗" }) -ForegroundColor $(if ($result.HasExitCode) { "Green" } else { "Red" })

        # Show issues if any
        if ($result.Issues.Count -gt 0) {
            foreach ($issue in $result.Issues) {
                Write-Host "  Issue: " -NoNewline -ForegroundColor Yellow
                Write-Host $issue -ForegroundColor Gray
            }
        }

        Write-Host ""
    }

    # Summary
    Write-Host ("=" * 80) -ForegroundColor Gray
    Write-Host "Summary: " -NoNewline -ForegroundColor Cyan
    Write-Host "$($validationResults.Count) task file(s) validated" -ForegroundColor White
    Write-Host "  " -NoNewline
    Write-Host "✓ Pass: $passCount" -NoNewline -ForegroundColor Green
    Write-Host "  " -NoNewline
    Write-Host "⚠ Warnings: $warningCount" -NoNewline -ForegroundColor Yellow
    Write-Host "  " -NoNewline
    Write-Host "✗ Failures: $failCount" -ForegroundColor Red
    Write-Host ""

    # Return exit code based on failures
    if ($failCount -gt 0) {
        return 1
    }
    return 0
}

function Invoke-Task {
    <#
    .SYNOPSIS
        Executes a task with dependency resolution
    #>
    param(
        [hashtable]$TaskInfo,
        [hashtable]$AllTasks,
        [array]$Arguments,
        [hashtable]$ExecutedTasks = @{},
        [bool]$SkipDependencies = $false
    )

    $primaryName = $TaskInfo.Names[0]

    # Check if already executed (prevent circular dependencies)
    if ($ExecutedTasks.ContainsKey($primaryName)) {
        return $true
    }

    # Mark as executed BEFORE processing dependencies to prevent circular loops
    $ExecutedTasks[$primaryName] = $true

    # Execute dependencies first (unless skipped)
    if ($TaskInfo.Dependencies.Count -gt 0) {
        if ($SkipDependencies) {
            Write-Host "Skipping dependencies for '$primaryName': $($TaskInfo.Dependencies -join ', ')" -ForegroundColor Yellow
        } else {
            Write-Host "Dependencies for '$primaryName': $($TaskInfo.Dependencies -join ', ')" -ForegroundColor Gray
            foreach ($dep in $TaskInfo.Dependencies) {
                # Resolve dependency with namespace priority
                # If current task has a namespace, first try namespace-prefixed dependency
                $resolvedDep = $null
                $depTaskInfo = $null

                if ($TaskInfo.Namespace) {
                    # Try namespace-prefixed dependency first (e.g., golang-format)
                    $namespacedDep = "$($TaskInfo.Namespace)-$dep"
                    if ($AllTasks.ContainsKey($namespacedDep)) {
                        $resolvedDep = $namespacedDep
                        $depTaskInfo = $AllTasks[$namespacedDep]
                        Write-Verbose "Resolved dependency '$dep' to namespaced task '$namespacedDep'"
                    }
                }

                # Fall back to non-namespaced dependency if not found in namespace
                if (-not $resolvedDep -and $AllTasks.ContainsKey($dep)) {
                    $resolvedDep = $dep
                    $depTaskInfo = $AllTasks[$dep]
                    if ($TaskInfo.Namespace) {
                        Write-Verbose "Dependency '$dep' not found in namespace '$($TaskInfo.Namespace)', using root-level task"
                    }
                }

                if ($depTaskInfo) {
                    Write-Host "`nExecuting dependency: $resolvedDep" -ForegroundColor Yellow
                    $depResult = Invoke-Task -TaskInfo $depTaskInfo -AllTasks $AllTasks -Arguments $Arguments -ExecutedTasks $ExecutedTasks
                    if (-not $depResult) {
                        Write-Host "Dependency '$resolvedDep' failed" -ForegroundColor Red
                        # Stop on dependency failure unless ErrorAction permits continuing
                        if ($ErrorActionPreference -eq 'Stop') {
                            return $false
                        }
                        Write-Host "Continuing despite dependency failure due to -ErrorAction $ErrorActionPreference..." -ForegroundColor Yellow
                    }
                } else {
                    Write-Warning "Dependency '$dep' not found, skipping"
                }
            }
            Write-Host ""
        }
    }

    # Execute the task
    if ($TaskInfo.IsCore) {
        # SECURITY: Log core task execution (P0 - Security Event Logging)
        Write-SecurityLog -Event "TaskExecution" -Details "Core task: $primaryName" -Severity "Info"

        # Execute core task function
        $result = & $TaskInfo.Function

        # Log completion
        $status = if ($result) { "succeeded" } else { "failed" }
        Write-SecurityLog -Event "TaskCompletion" -Details "Core task: $primaryName ($status)" -Severity $(if ($result) { "Info" } else { "Error" })

        return $result
    } else {
        # SECURITY: Log task execution (P0 - Security Event Logging)
        Write-SecurityLog -Event "TaskExecution" -Details "Task: $primaryName, Script: $($TaskInfo.ScriptPath)" -Severity "Info"

        # Execute external script with utility functions injected
        try {
            # SECURITY: Validate script path before interpolation (P0 - Path Sanitization)
            $scriptPath = $TaskInfo.ScriptPath

            # Check for dangerous characters that could enable code injection
            if ($scriptPath -match '[`$();{}\[\]|&<>]') {
                throw "Script path contains potentially dangerous characters: $scriptPath"
            }

            # Validate path is within project directory
            $fullScriptPath = [System.IO.Path]::GetFullPath($scriptPath)
            $projectRoot = [System.IO.Path]::GetFullPath($script:EffectiveScriptRoot)

            if (-not $fullScriptPath.StartsWith($projectRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -and $fullScriptPath -ne $projectRoot) {
                throw "Script path is outside project directory: $scriptPath"
            }

            # Get utility functions from Bolt
            $utilities = Get-BoltUtilities

            # Build function definitions for injection
            $utilityDefinitions = @()
            foreach ($util in $utilities.GetEnumerator()) {
                $funcDef = $util.Value.ToString()
                $utilityDefinitions += "function $($util.Key) { $funcDef }"
            }

            # Get Bolt configuration with task context
            $taskScriptRoot = [System.IO.Path]::GetDirectoryName($TaskInfo.ScriptPath)
            $boltConfig = Get-BoltConfig -ScriptRoot $script:EffectiveScriptRoot -TaskDirectory $TaskDirectory -TaskScriptRoot $taskScriptRoot -TaskName $primaryName

            # Serialize config to JSON for injection
            $configJson = $boltConfig | ConvertTo-Json -Depth 10 -Compress

            # Escape single quotes in JSON for PowerShell string literal
            $configJsonEscaped = $configJson -replace "'", "''"

            $stopwatchConfig = [System.Diagnostics.Stopwatch]::StartNew()
            Write-Verbose "Configuration prepared for task '$primaryName' in $($stopwatchConfig.ElapsedMilliseconds)ms"

            # Auto-import shared modules (*.psm1) located alongside the task script
            $moduleImports = @()
            $sharedModules = Get-ChildItem -Path $taskScriptRoot -Filter '*.psm1' -File -Force -ErrorAction SilentlyContinue | Sort-Object Name
            foreach ($module in $sharedModules) {
                $fullModulePath = [System.IO.Path]::GetFullPath($module.FullName)
                if (-not $fullModulePath.StartsWith($projectRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
                    Write-Warning "Skipping shared module outside project directory: $($module.FullName)"
                    continue
                }
                $modulePathEscaped = $fullModulePath -replace "'", "''"
                $moduleImports += "Import-Module -Name '$modulePathEscaped' -Force -DisableNameChecking"
                Write-Verbose "Auto-importing shared module: $($module.Name)"
            }

            # Create the complete script that:
            # 1. Injects BoltConfig object
            # 2. Defines utility functions
            # 3. Sets up task context variables
            # 4. Imports shared *.psm1 modules from the task directory
            # 5. Executes the original task script
            $scriptContent = @"
# Injected Bolt configuration
`$BoltConfig = '$configJsonEscaped' | ConvertFrom-Json

# Injected Bolt utility functions
$($utilityDefinitions -join "`n")

# Set task context variables
`$TaskScriptRoot = '$taskScriptRoot'

# Auto-imported shared modules
$($moduleImports -join "`n")

# Execute the original task script in the context of its directory
Push-Location `$TaskScriptRoot
try {
    . '$($TaskInfo.ScriptPath)' @Arguments
} finally {
    Pop-Location
}
"@

            $scriptBlock = [ScriptBlock]::Create($scriptContent)

            # Execute with the injected functions and context
            & $scriptBlock

        } catch {
            Write-Error "Error executing task '$primaryName': $_"
            Write-SecurityLog -Event "TaskCompletion" -Details "Task: $primaryName (failed with error: $_)" -Severity "Error"
            return $false
        }

        # Check exit code
        if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) {
            Write-SecurityLog -Event "TaskCompletion" -Details "Task: $primaryName (failed with exit code: $LASTEXITCODE)" -Severity "Error"
            return $false
        }

        Write-SecurityLog -Event "TaskCompletion" -Details "Task: $primaryName (succeeded)" -Severity "Info"
        return $true
    }
}

# Handle parameter sets
switch ($PSCmdlet.ParameterSetName) {
    'Help' {
        # Default behavior when no parameters - show available tasks
        Write-Host "Bolt! Build orchestration for PowerShell" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "Usage:" -ForegroundColor Yellow
        Write-Host "  .\bolt.ps1 <task> [task2 task3...] [arguments]" -ForegroundColor Gray
        Write-Host "  .\bolt.ps1 <task>,<task2>,<task3> [arguments]  (comma-separated)" -ForegroundColor Gray
        Write-Host "  .\bolt.ps1 <task> -Only [arguments]  (skip dependencies)" -ForegroundColor Gray
        Write-Host "  .\bolt.ps1 -ListTasks  (or -Help)" -ForegroundColor Gray
        Write-Host "  .\bolt.ps1 -NewTask <name>" -ForegroundColor Gray
        Write-Host ""

        # Show available tasks
        $ListTasks = $true
    }
}

# The project root is the folder that holds bolt.ps1 (Bolt is one script, ADR 0009)
$script:EffectiveScriptRoot = $PSScriptRoot

# Discover all available tasks
$availableTasks = Get-AllTasks -TaskDirectory $TaskDirectory -ScriptRoot $EffectiveScriptRoot

# SECURITY: Log TaskDirectory usage if non-default (P0 - Security Event Logging)
if ($TaskDirectory -ne ".build") {
    Write-SecurityLog -Event "TaskDirectoryUsage" -Details "TaskDirectory: $TaskDirectory" -Severity "Info"
}

# Handle CreateTask parameter set
if ($PSCmdlet.ParameterSetName -eq 'CreateTask') {
    Write-Host "Creating new task: $NewTask" -ForegroundColor Cyan

    # Detect namespace prefix if task name contains dashes
    $namespace = $null
    $taskBaseName = $NewTask.ToLower()
    $targetDirectory = $TaskDirectory
    
    # Check if task name has a namespace prefix (e.g., bicep-all → namespace: bicep, task: all)
    # Use non-greedy match to only capture the first segment before the first dash
    if ($NewTask -match '^([a-z0-9][a-z0-9\-]*?)-(.+)$') {
        $potentialNamespace = $Matches[1]
        $potentialTaskName = $Matches[2]
        
        # Check if this namespace exists as a subdirectory under .build/
        if ($TaskDirectory -eq ".build") {
            $namespacePath = Join-Path -Path $EffectiveScriptRoot -ChildPath ".build" | Join-Path -ChildPath $potentialNamespace
            if (Test-Path -Path $namespacePath -PathType Container) {
                # Namespace subdirectory exists, use it
                $namespace = $potentialNamespace
                $taskBaseName = $potentialTaskName
                $targetDirectory = Join-Path -Path ".build" -ChildPath $namespace
                Write-Host "Detected namespace '$namespace' - creating task in .build/$namespace/" -ForegroundColor Gray
            }
        }
    }

    # Ensure task directory exists
    $buildPath = Join-Path -Path $EffectiveScriptRoot -ChildPath $targetDirectory
    if (-not (Test-Path -Path $buildPath)) {
        New-Item -Path $buildPath -ItemType Directory -Force | Out-Null
        Write-Host "Created $targetDirectory directory" -ForegroundColor Gray
    }

    # Generate filename: Invoke-TaskName.ps1 (with proper capitalization)
    $taskNameCapitalized = (Get-Culture).TextInfo.ToTitleCase($taskBaseName)
    $fileName = "Invoke-$taskNameCapitalized.ps1"
    $filePath = Join-Path -Path $buildPath -ChildPath $fileName

    # Determine the full task name (with namespace prefix if applicable)
    $fullTaskName = if ($namespace) { "$namespace-$taskBaseName" } else { $taskBaseName }

    # Create task file template
    $template = @"
# TASK: $taskBaseName
# DESCRIPTION: TODO: Add description for this task
# DEPENDS:

Write-Host "Running $taskBaseName task..." -ForegroundColor Cyan

# TODO: Implement task logic here

Write-Host "✓ Task completed successfully" -ForegroundColor Green
exit 0
"@

    # SECURITY: Use atomic file creation to prevent race conditions (P2 - Atomic File Creation)
    # Use -NoClobber to fail if file exists (atomic check-and-create)
    try {
        $template | Out-File -FilePath $filePath -Encoding UTF8 -NoClobber -ErrorAction Stop

        # SECURITY: Log file creation event (P0 - Security Event Logging)
        Write-SecurityLog -Event "FileCreation" -Details "Created task file: $fileName in $targetDirectory" -Severity "Info"
    }
    catch [System.IO.IOException] {
        Write-Error "Task file already exists: $fileName"
        exit 1
    }
    catch {
        Write-Error "Failed to create task file: $_"
        exit 1
    }

    Write-Host ""
    Write-Host "✓ Created task file: $fileName" -ForegroundColor Green
    Write-Host "  Location: $filePath" -ForegroundColor Gray
    if ($namespace) {
        Write-Host "  Namespace: $namespace" -ForegroundColor Gray
        Write-Host "  Full task name: $fullTaskName" -ForegroundColor Gray
    }
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Yellow
    Write-Host "  1. Edit $fileName to implement your task logic" -ForegroundColor Gray
    Write-Host "  2. Update the DESCRIPTION and DEPENDS metadata as needed" -ForegroundColor Gray
    Write-Host "  3. Run '.\bolt.ps1 $fullTaskName' to execute your task" -ForegroundColor Gray
    # bolt.ps1 registered the completer at the top of this run, and the completer re-reads the task
    # folder on every Tab, so the new task completes right away in the shell that ran this. Only a
    # separate process (pwsh -File bolt.ps1 ...) loses its registration when it exits.
    Write-Host "  4. Tab completion picks up the new task. If you ran this in a separate pwsh process, run '.\bolt.ps1' once in your own shell first" -ForegroundColor Gray

    exit 0
}

# Handle ListVariables parameter set
if ($PSCmdlet.ParameterSetName -eq 'ListVariables') {
    Show-BoltVariables -ScriptRoot $EffectiveScriptRoot -TaskDirectory $TaskDirectory
    exit 0
}

# Handle AddVariable parameter set
if ($PSCmdlet.ParameterSetName -eq 'AddVariable') {
    Write-Host "Adding variable: $Name = $Value" -ForegroundColor Cyan

    try {
        # Capture the result: it tells whether the file was saved, and must not reach the output
        $added = Add-BoltVariable -Name $Name -Value $Value -ScriptRoot $EffectiveScriptRoot -TaskDirectory $TaskDirectory
    }
    catch {
        Write-Error "Failed to add variable: $_"
        exit 1
    }

    # Add-BoltVariable returns $false when the save fails without throwing (for example with -ErrorAction Continue)
    if (-not (Test-BoltSucceeded -Result $added)) {
        Write-Error "Failed to add variable '$Name': the settings file could not be saved" -ErrorAction Continue
        exit 1
    }

    Write-Host "✓ Variable '$Name' added successfully" -ForegroundColor Green
    Write-Host "  Run '.\bolt.ps1 -ListVariables' to see all variables" -ForegroundColor Gray
    exit 0
}

# Handle RemoveVariable parameter set
if ($PSCmdlet.ParameterSetName -eq 'RemoveVariable') {
    Write-Host "Removing variable: $VariableName" -ForegroundColor Cyan

    try {
        # Capture the result: it tells whether the variable was removed, and must not reach the output
        $removeFailure = [ref]''
        $removed = Remove-BoltVariable -Name $VariableName -ScriptRoot $EffectiveScriptRoot -TaskDirectory $TaskDirectory -FailureReason $removeFailure
    }
    catch {
        Write-Error "Failed to remove variable: $_"
        exit 1
    }

    # Remove-BoltVariable returns $false when the name does not exist or the save fails without throwing
    if (-not (Test-BoltSucceeded -Result $removed)) {
        $why = switch ($removeFailure.Value) {
            'NotFound' { 'it does not exist in the settings' }
            'NotSaved' { 'the settings file could not be saved' }
            default { 'the remove did not complete' }
        }
        Write-Error "Failed to remove variable '$VariableName': $why" -ErrorAction Continue
        exit 1
    }

    Write-Host "✓ Variable '$VariableName' removed successfully" -ForegroundColor Green
    Write-Host "  Run '.\bolt.ps1 -ListVariables' to see remaining variables" -ForegroundColor Gray
    exit 0
}

# Handle ValidateTasks parameter set
if ($PSCmdlet.ParameterSetName -eq 'ValidateTasks') {
    $exitCode = Show-ValidationReport -AllTasks $availableTasks -TaskDirectory $TaskDirectory -ScriptRoot $EffectiveScriptRoot
    exit $exitCode
}

# Handle ListTasks parameter set
if ($PSCmdlet.ParameterSetName -eq 'ListTasks' -or $ListTasks) {
    Write-Host "Available tasks:" -ForegroundColor Cyan
    Write-Host ""

    $uniqueTasks = @{}
    foreach ($taskKey in $availableTasks.Keys) {
        $taskInfo = $availableTasks[$taskKey]
        if ($null -eq $taskInfo) {
            Write-Warning "Task key '$taskKey' has null value"
            continue
        }
        if ($taskInfo -isnot [hashtable]) {
            Write-Warning "Task '$taskKey' is not a hashtable (type: $($taskInfo.GetType().Name))"
            continue
        }
        if (-not $taskInfo.ContainsKey('Names')) {
            Write-Warning "Task '$taskKey' missing Names property"
            continue
        }
        $names = $taskInfo['Names']
        if ($null -eq $names -or $names.Count -eq 0) {
            Write-Warning "Task '$taskKey' has empty Names"
            continue
        }
        $primaryName = $names[0]
        if (-not $uniqueTasks.ContainsKey($primaryName)) {
            $uniqueTasks[$primaryName] = $taskInfo
        }
    }

    foreach ($taskName in ($uniqueTasks.Keys | Sort-Object)) {
        $taskInfo = $uniqueTasks[$taskName]
        $aliases = $taskInfo['Names'] | Where-Object { $_ -ne $taskName }
        
        # Determine source label
        if ($taskInfo['IsCore']) {
            $source = "core"
        }
        elseif ($taskInfo['Namespace']) {
            $source = "project:$($taskInfo['Namespace'])"
        }
        else {
            $source = "project"
        }

        Write-Host "  $taskName" -ForegroundColor Green -NoNewline
        if ($aliases.Count -gt 0) {
            Write-Host " (aliases: $($aliases -join ', '))" -ForegroundColor Gray -NoNewline
        }
        Write-Host " [$source]" -ForegroundColor DarkGray

        if ($taskInfo['Description']) {
            Write-Host "    $($taskInfo['Description'])" -ForegroundColor Gray
        }

        if ($taskInfo['Dependencies'].Count -gt 0) {
            Write-Host "    Dependencies: $($taskInfo['Dependencies'] -join ', ')" -ForegroundColor DarkGray
        }
        Write-Host ""
    }

    exit 0
}

# Handle TaskExecution parameter set
if ($PSCmdlet.ParameterSetName -eq 'TaskExecution') {
    # Parse task list - support comma-separated or space-separated tasks
    $taskList = @()
    $remainingArgs = @()
    $collectingTasks = $true

    # Process Task parameter - could be array or single string with commas
    foreach ($taskArg in $Task) {
    if ($taskArg -match ',') {
        # Comma-separated tasks in a single string
        $taskList += $taskArg -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    } else {
        $taskList += $taskArg.Trim()
    }
}

# Check Arguments for additional tasks or actual arguments
foreach ($arg in $Arguments) {
    if ($collectingTasks) {
        # Check if this looks like a task name (exists in available tasks) or contains comma
        if ($arg -match ',') {
            # Comma-separated tasks
            $taskList += $arg -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        } elseif ($availableTasks.ContainsKey($arg)) {
            # Valid task name
            $taskList += $arg
        } else {
            # Not a task, must be an argument
            $collectingTasks = $false
            $remainingArgs += $arg
        }
    } else {
        $remainingArgs += $arg
    }
}

# Named arguments are not passed to tasks (ADR 0006). Splatting a string array binds by
# position, so `bolt.ps1 deploy -Environment prod` would set the task's first parameter to
# the text "-Environment" and pass the rest on as extra positional values, with no error for a
# task without [CmdletBinding()]. Stop instead. Only strings that look like a parameter name are rejected (a hyphen or a typographic
# dash, one or two, then a letter); "prod" or "-1" are still positional values.
$namedArgs = @($remainingArgs | Where-Object -FilterScript { $_ -match '^[-\u2013\u2014\u2015]{1,2}[\p{L}_]' })
if ($namedArgs.Count -gt 0) {
    Write-Error ("Bolt does not pass named arguments to tasks, so it stopped before running anything. " +
        "Rejected: $($namedArgs -join ', '). " +
        "Put the value in bolt.settings.json (tasks read it as `$BoltConfig) or set an environment variable before the run, " +
        "for example `$env:DEPLOY_ENV = 'prod'; .\bolt.ps1 deploy. See docs/usage.md, Task Parameter Limitations.")
    exit 1
}

# Handle -Outline flag (before validation so we can show missing tasks)
if ($Outline) {
    Show-TaskOutline -TaskNames $taskList -AllTasks $availableTasks -SkipDependencies $Only
    exit 0
}

# Validate all tasks exist
foreach ($taskName in $taskList) {
    if (-not $availableTasks.ContainsKey($taskName)) {
        Write-Error "Task '$taskName' not found. Available tasks: $($availableTasks.Keys | Sort-Object -Unique | Join-String -Separator ', ')"
        exit 1
    }
}

function Write-Separator {
        <#
        .SYNOPSIS
            Writes a horizontal separator line
        .DESCRIPTION
            Displays a horizontal line of repeated characters in the specified color
        .PARAMETER Character
            The character to repeat for the separator line. Defaults to '='
        .PARAMETER Length
            The length of the separator line. Defaults to 60
        .PARAMETER Color
            The foreground color for the separator. Defaults to 'DarkGray'
        #>
        [CmdletBinding()]
        param(
            [string]$Character = '=',
            [int]$Length = 60,
            [System.ConsoleColor]$Color = 'DarkGray'
        )

        Write-Host ($Character * $Length) -ForegroundColor $Color
    }

# Execute all tasks in sequence
$executedTasks = @{}
$allSucceeded = $true
$failedTasks = @()

foreach ($taskName in $taskList) {
    $taskInfo = $availableTasks[$taskName]

    Write-Host "Executing task: $taskName" -ForegroundColor Cyan
    if ($taskInfo.Description) {
        Write-Host "Description: $($taskInfo.Description)" -ForegroundColor Gray
    }
    Write-Host ""

    # Execute the task with dependency resolution
    $result = Invoke-Task -TaskInfo $taskInfo -AllTasks $availableTasks -Arguments $remainingArgs -ExecutedTasks $executedTasks -SkipDependencies $Only

    if (-not $result) {
        Write-Host "`nTask '$taskName' failed" -ForegroundColor Red
        $allSucceeded = $false
        $failedTasks += $taskName

        # Check if we should stop on error (default behavior)
        if ($ErrorActionPreference -eq 'Stop') {
            break
        }
        # Otherwise continue to next task (when ErrorAction is Continue, SilentlyContinue, or Ignore)
        Write-Host "Continuing to next task due to -ErrorAction $ErrorActionPreference..." -ForegroundColor Yellow
    } else {
        Write-Host "`nTask '$taskName' completed successfully" -ForegroundColor Green
    }

    if ($taskList.Count -gt 1 -and $taskName -ne $taskList[-1]) {
        Write-Host ""
        Write-Separator -Character "=" -Length 60 -Color DarkGray
        Write-Host ""
    }
}

# Summary if there were failures
if (-not $allSucceeded) {
    Write-Host ""
    Write-Separator -Character "=" -Length 60 -Color Red
    Write-Host "Build completed with failures" -ForegroundColor Red
    Write-Host "Failed tasks: $($failedTasks -join ', ')" -ForegroundColor Red
    Write-Separator -Character "=" -Length 60 -Color Red
    exit 1
}

} # End TaskExecution parameter set

exit 0
