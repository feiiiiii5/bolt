---
title: 0009 Bolt is one script, not a module
parent: Decisions
nav_order: 9
---

# 0009. Bolt is one script, not a module

**Status:** Accepted | **Date:** 2026-12-13 (#175, #184, #186, #187, #188)

## Context

Bolt shipped in two forms: `bolt.ps1`, and a PowerShell module (`Bolt.psm1`, command `bolt`, function `Invoke-Bolt`) that `New-BoltModule.ps1` generated. The module existed because tools such as psake and Invoke-Build are modules. It was a convention, not a need.

The module did not wrap `bolt.ps1`. It had its own copy of the script's parameter list, its own help, its own completer, and its own table that forwarded each parameter to `bolt.ps1`. A change to the script did not reach it by itself. These problems came from that second copy:

- `bolt -ShowVersion` failed in the module, because the parameter was missing (#184).
- A failing task ended the caller's PowerShell session (#186).
- The variable switches needed a `.build` folder that the script does not need (#187).
- `-ErrorAction` was not passed on to `bolt.ps1` (#188).
- The completer missed namespaced tasks (#175).
- The module searched up the tree with a `-TaskDirectory` value before `bolt.ps1` checked it.

Keeping the two forms the same needed a rule in `AGENTS.md`, a test file, a build step, and a second edit in every feature change.

The maintainer runs `bolt.ps1` from the repository root and does not use the module.

## Decision

Bolt is one script, `bolt.ps1`.

- **The release zip holds** `bolt.ps1`, the settings schema and example, the documentation files, and `Download-Starter.ps1`. It no longer holds `Bolt.psm1`, `Bolt.psd1` or `New-BoltModule.ps1`.
- **`install.ps1` does not change.** It already searches the zip for `bolt.ps1`, so it works with the new layout.
- **The script keeps its own tab completer.** It registers when `bolt.ps1` runs once in a session.
- **Removed:** `New-BoltModule.ps1`, the module release scripts, the module tests, and the module mode inside `bolt.ps1`.

This is a breaking change for anyone who used `Import-Module Bolt` or the `bolt` command. They run `.\bolt.ps1` instead, or define their own alias.

## Alternatives

- **Keep the module and generate it from the script.** PowerShell can build a command's parameter block from a script's metadata. A prototype forwarded `-ErrorAction` and fixed the drift. The strict version made PowerShell reject a bad call before the module body ran, so `bolt ok -Name x` exited 0 under `pwsh -File`. A loose version kept exit 1. In both, #186, #187 and #175 still needed separate fixes in the module body. This keeps a second command to test and release for a form nobody uses.
- **A thin `bolt` function that finds a project's `bolt.ps1` and runs it.** It would remove the parameter copy, but it needs a script in every project, which is how Bolt already works without a module.

## Consequences

- There is no global `bolt` command and no run-from-a-subfolder lookup. Run `.\bolt.ps1` from the project root.
- #175, #186, #187 and #188 close as not planned.
- Releases up to 0.17.0 still contain the module. Their zips stay on GitHub Releases.
- The release build gets simpler: it copies files, stamps the version into `bolt.ps1`, and zips.
- The parity rule in `AGENTS.md` goes away. A feature change edits one place.

**Do not reintroduce** a second copy of the script's parameter list. If a module comes back, generate it from `bolt.ps1` and supersede this record first.

**Source:** #175, #184, #185 (the module `-ShowVersion` work), #186, #187, #188.
