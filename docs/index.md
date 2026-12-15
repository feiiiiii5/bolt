---
title: Home
nav_order: 1
permalink: /
---

# Bolt! ⚡
{: .fs-9 }

Lightning-fast build orchestration for PowerShell. Cross-platform, with automatic task discovery and dependency resolution.
{: .fs-6 .fw-300 }

[Get started](#quick-start){: .btn .btn-primary .fs-5 .mb-4 .mb-md-0 .mr-2 }
[View on GitHub](https://github.com/motowilliams/bolt){: .btn .fs-5 .mb-4 .mb-md-0 }

---

Bolt is a self-contained PowerShell build system inspired by PSake, Make, and Rake. Bolt itself needs only **PowerShell 7.0+**. Your tasks use the tools already in your environment, such as Python, Go, Terraform, or Bicep.

## Why Bolt

- **Cross-platform:** runs the same on Windows, Linux, and macOS.
- **Zero-dependency orchestration:** no bundled tools or frameworks.
- **Automatic task discovery:** drop `Invoke-*.ps1` files in `.build/` with comment-based metadata. No registration needed.
- **Smart dependencies:** tasks declare dependencies that run in the right order.
- **Shared modules:** put `*.psm1` helpers next to your tasks and Bolt imports them automatically.
- **Package starters:** ready-made task sets for Python, Go, TypeScript, dotnet, Terraform, and Bicep.
- **Fast iteration:** use `-Only` to skip dependencies and `-Outline` to preview the plan.

## Quick start

```powershell
# Put bolt.ps1 in this directory.
# Answer y when it offers to create .build with a sample 'build' task.
# It also asks whether to save bolt.settings.schema.json (Enter means yes).
irm https://bolt.motowilliams.com | iex

# Run the sample build task
.\bolt.ps1 build
```

If you answered no, create the sample task later with `.\bolt.ps1 -NewTask build`.

On Linux or macOS with PowerShell 7 installed, `curl -fsSL https://bolt.motowilliams.com | sh` installs `bolt.ps1` the same way. It asks both questions when a terminal is available. Without one, it saves the settings schema and skips the sample task. Run `pwsh bolt.ps1 -NewTask build` to create one later. You can also download a release from [GitHub Releases](https://github.com/motowilliams/bolt/releases) and extract it.

To get another version, download it from [GitHub Releases](https://github.com/motowilliams/bolt/releases) and extract it. No script picks a release for you (see [ADR 0008](adr/0008-one-scripted-installer.md)). If the short URL is unreachable, the installer is also at `https://raw.githubusercontent.com/motowilliams/bolt/main/install.ps1`.

```powershell
.\bolt.ps1 -Help             # list available tasks
.\bolt.ps1 build -Outline    # preview the execution plan
.\bolt.ps1 build -Only       # skip dependencies
```

## Write a task

A task is a PowerShell script in `.build/` with a few comment lines. Bolt finds it automatically.

```powershell
# .build/Invoke-Deploy.ps1
# TASK: deploy
# DESCRIPTION: Deploys infrastructure to Azure
# DEPENDS: build

Write-Host "Deploying..." -ForegroundColor Cyan
exit 0
```

Need to reuse code? Drop a module such as `.build/Common.psm1` next to your tasks. Bolt imports every `*.psm1` in the task's directory before the task runs, so there are no `Import-Module` calls to maintain. See [Shared Modules](usage.md#shared-modules).

## Documentation

| Guide | What's in it |
|:------|:-------------|
| [Usage Guide](usage.md) | Parameter sets, creating tasks, execution behavior, configuration |
| [Architecture](architecture.md) | Design philosophy, internal flows, intentional limitations |
| [Ecosystem](ecosystem.md) | Package starters and manifest generation |
| [Testing](testing.md) | Running tests, coverage, CI/CD integration |
| [Security](security.md) | Security features, event logging, vulnerability reporting |
| [Decisions](adr/index.md) | Why Bolt works the way it does: a log of design decisions |

## More resources

- [Changelog](https://github.com/motowilliams/bolt/blob/main/CHANGELOG.md)
- [Contributing](https://github.com/motowilliams/bolt/blob/main/CONTRIBUTING.md)
- [Releases](https://github.com/motowilliams/bolt/releases)

Bolt is released under the [MIT License](https://github.com/motowilliams/bolt/blob/main/LICENSE).
