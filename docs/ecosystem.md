---
title: Ecosystem
nav_order: 4
---

# Bolt Ecosystem

This document describes Bolt's package starter system and its manifest generation tools.

## 📦 Package Starters

**Package starters** are pre-built task collections for specific toolchains and workflows. They provide ready-to-use task templates that you can install into your project's `.build/` directory.

### Available Package Starters

#### Python Starter Package

Python application development tasks for formatting, linting, testing, and building with Docker fallback support.

**Included Tasks:** `format` (alias `fmt`), `lint`, `test`, `build`

**Requirements:** Python 3.8+ ([Installation](https://www.python.org/downloads/)) or Docker ([Installation](https://docs.docker.com/get-docker/))

See [packages/.build-python/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-python/README.md) for detailed documentation, installation instructions, and usage examples.

#### Golang Starter Package

Go application development tasks for building, testing, and formatting Go code with Docker fallback support.

**Included Tasks:** `format` (alias `fmt`), `lint`, `test`, `build`

**Requirements:** Go 1.21+ CLI ([Installation](https://go.dev/doc/install)) or Docker ([Installation](https://docs.docker.com/get-docker/))

See [packages/.build-golang/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-golang/README.md) for detailed documentation, installation instructions, and usage examples.

#### TypeScript Starter Package

TypeScript/JavaScript application development tasks with automatic Docker fallback.

**Included Tasks:** `format` (alias `fmt`), `lint`, `test`, `build`

**Requirements:** Node.js 18+ with npm ([Installation](https://nodejs.org/)) or Docker ([Installation](https://docs.docker.com/get-docker/))

See [packages/.build-typescript/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-typescript/README.md) for detailed documentation, installation instructions, and usage examples.

#### dotnet (C#) Starter Package

dotnet/C# application development tasks with automatic Docker fallback.

**Included Tasks:** `format` (alias `fmt`), `restore`, `test`, `build`

**Requirements:** .NET SDK 6.0+ ([Installation](https://dotnet.microsoft.com/download)) or Docker ([Installation](https://docs.docker.com/get-docker/))

See [packages/.build-dotnet/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-dotnet/README.md) for detailed documentation, installation instructions, and usage examples.

#### Terraform Starter Package

Infrastructure-as-Code tasks for Terraform workflows with automatic Docker fallback.

**Included Tasks:** `format` (alias `fmt`), `validate`, `plan`, `apply` (alias `deploy`)

**Requirements:** Terraform CLI ([Installation](https://developer.hashicorp.com/terraform/downloads)) or Docker ([Installation](https://docs.docker.com/get-docker/))

See [packages/.build-terraform/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-terraform/README.md) for detailed documentation, installation instructions, and usage examples.

#### Bicep Starter Package

Infrastructure-as-Code tasks for Azure Bicep workflows.

**Included Tasks:** `format`, `lint`, `build`

**Requirements:** Azure Bicep CLI ([Installation](https://aka.ms/bicep-install))

See [packages/.build-bicep/README.md](https://github.com/motowilliams/bolt/blob/main/packages/.build-bicep/README.md) for detailed documentation, installation instructions, and usage examples.

See [`packages/README.md`](https://github.com/motowilliams/bolt/blob/main/packages/README.md) for details on available package starters.

**Want to create your own package starter?** See the comprehensive guides:
- **For AI-assisted development**: [`.github/prompts/create-package-starter.prompt.md`](https://github.com/motowilliams/bolt/blob/main/.github/prompts/create-package-starter.prompt.md)
- **For developer guidelines**: [`.github/instructions/package-starter-development.instructions.md`](https://github.com/motowilliams/bolt/blob/main/.github/instructions/package-starter-development.instructions.md)
- **Package details**: [`packages/README.md`](https://github.com/motowilliams/bolt/blob/main/packages/README.md#creating-your-own-package-starter)

### Using Multiple Package Starters (Multi-Namespace)

**New in v0.6.0**: You can now use multiple package starters simultaneously in the same project by organizing them in namespace subdirectories under `.build/`.

**Directory Structure:**
```
.build/
  ├── bicep/              # Bicep tasks
  │   ├── Invoke-Lint.ps1
  │   ├── Invoke-Format.ps1
  │   └── Invoke-Build.ps1
  └── golang/             # Golang tasks
      ├── Invoke-Lint.ps1
      ├── Invoke-Test.ps1
      └── Invoke-Build.ps1
```

**Installation:**
```powershell
# Create namespace subdirectories
New-Item -ItemType Directory -Path ".build/bicep" -Force
New-Item -ItemType Directory -Path ".build/golang" -Force

# Install Bicep tasks
Copy-Item -Path "packages/.build-bicep/Invoke-*.ps1" -Destination ".build/bicep/" -Force

# Install Golang tasks  
Copy-Item -Path "packages/.build-golang/Invoke-*.ps1" -Destination ".build/golang/" -Force
```

**Task Naming:**
Tasks are automatically prefixed with their namespace to prevent conflicts:
```powershell
# List all tasks - shows namespace prefixes
.\bolt.ps1 -ListTasks

# Output:
#   bicep-build [project:bicep]
#     Compiles Bicep to ARM JSON
#   bicep-format [project:bicep]
#     Formats Bicep files
#   bicep-lint [project:bicep]
#     Lints Bicep files
#   golang-build [project:golang]
#     Builds Go application
#   golang-lint [project:golang]
#     Lints Go code
#   golang-test [project:golang]
#     Runs Go tests
```

**Usage:**
```powershell
# Run Bicep tasks
.\bolt.ps1 bicep-lint
.\bolt.ps1 bicep-build

# Run Golang tasks
.\bolt.ps1 golang-test
.\bolt.ps1 golang-build

# Create new namespaced tasks (auto-detects namespace)
.\bolt.ps1 -NewTask bicep-deploy      # Creates .build/bicep/Invoke-Deploy.ps1
.\bolt.ps1 -NewTask golang-benchmark  # Creates .build/golang/Invoke-Benchmark.ps1
```

**Benefits:**
- ✅ Use Bicep for infrastructure AND Golang for application code in the same repo
- ✅ No task name conflicts between packages (automatic prefixing)
- ✅ Clear separation of concerns by namespace
- ✅ Works with tab completion and all Bolt features

## 📦 Module Manifest Generation

The `infra/` folder holds two standalone tools that generate PowerShell module manifests (`.psd1` files) for any PowerShell module. They are not part of Bolt itself: Bolt is one script, and the release package does not use them. They are useful for publishing a module to PowerShell Gallery or creating a distribution package.

### Generate Manifest Script

The `infra/generate-manifest.ps1` script analyzes existing PowerShell modules and creates properly formatted manifest files:

```powershell
# Generate manifest for a module file
.\infra\generate-manifest.ps1 -ModulePath "MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Build,DevOps"

# Generate manifest for a module directory
.\infra\generate-manifest.ps1 -ModulePath "MyModule/" -ModuleVersion "2.1.0" -Tags "Infrastructure,Azure"

# With additional metadata
.\infra\generate-manifest.ps1 -ModulePath "MyModule/MyModule.psm1" -ModuleVersion "3.0.0" -Tags "Build,Task,Orchestration" -ProjectUri "https://github.com/owner/repo" -LicenseUri "https://github.com/owner/repo/blob/main/LICENSE"
```

**Features:**
- **Automatic Analysis**: Imports module to discover exported functions, cmdlets, and aliases
- **Git Integration**: Automatically infers ProjectUri from git remote origin URL
- **Cross-Platform**: Works on Windows, Linux, and macOS
- **Validation**: Tests generated manifests for correctness
- **Flexible Input**: Accepts both `.psm1` files and module directories

### Docker-Based Generation

For isolated execution, use the Docker wrapper:

```powershell
# Generate manifest in PowerShell container (no host pollution)
.\infra\generate-manifest-docker.ps1 -ModulePath "MyModule/MyModule.psm1" -ModuleVersion "3.0.0" -Tags "Build,DevOps,Docker"
```

**Docker Benefits:**
- **Clean Environment**: No module pollution on host system
- **Consistent Results**: Same PowerShell version and environment every time
- **CI/CD Integration**: Perfect for automated build pipelines
- **Cross-Platform**: Works wherever Docker is available

### Usage Examples

**Local Development:**
```powershell
# Quick manifest generation for testing
.\infra\generate-manifest.ps1 -ModulePath ".\MyModule.psm1" -ModuleVersion "1.0.0" -Tags "Development"
```

**Publishing Workflow:**
```powershell
# 1. Generate the manifest next to the module
.\infra\generate-manifest.ps1 -ModulePath ".\dist\MyModule\MyModule.psm1" -ModuleVersion "2.0.0" -Tags "Build,PowerShell"

# 2. Publish to PowerShell Gallery
Publish-Module -Path ".\dist\MyModule" -NuGetApiKey $apiKey
```

### Parameters

**Required:**
- `-ModulePath`: Path to `.psm1` file or module directory
- `-ModuleVersion`: Semantic version (e.g., "1.0.0", "2.1.3-beta")
- `-Tags`: Comma-separated tags for PowerShell Gallery

**Optional:**
- `-ProjectUri`: Project homepage URL (auto-detected from git)
- `-LicenseUri`: License URL (auto-inferred from ProjectUri)
- `-ReleaseNotes`: Release notes for this version
- `-WorkspacePath`: Base path for module resolution (Docker: "/workspace", Local: ".")

### Output

The scripts generate:
- **Manifest file** (`.psd1`) in the same directory as the module
- **Validation results** confirming manifest correctness
- **Module metadata** summary (functions, aliases, version, GUID)

**Example output** (for a module named `MyModule` with one function, shortened):
```
✅ Found module file: .\MyModule\MyModule.psm1
✅ Successfully imported module: MyModule
Exported Functions (1):
  - Get-Thing
✅ Inferred ProjectUri from git: https://github.com/owner/repo
✅ Module manifest created: .\MyModule\MyModule.psd1
✅ Manifest is valid!
  Module Name: MyModule
  Version: 1.0.0
  GUID: b90d17e6-884d-4bb6-a5db-9cd846213f9e
```

---

[← Back to home](index.md)
