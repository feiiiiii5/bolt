# AGENTS.md

Shared instructions for AI coding agents in this repo (Claude Code, Cursor, GitHub Copilot and others). Read this first.

`.github/copilot-instructions.md` holds longer reference material and points back here. Rules live in this file only. Do not copy them into the Copilot file.

## 1. Accuracy first

- Verify before you state a fact: read the file, run the command, or check the source. Do not make up URLs, file paths, function names, parameters, settings, workflows or GitHub features.
- Say what you checked and what you did not. "I did not check X" is a good answer. Do not say "done" when part of it was not tested.
- Report results as they are. If a test fails or a step was skipped, say so and show the output.
- Do not answer questions about this repo from memory. Check, then answer.
- Docs, README and CHANGELOG get the same care. Check each claim against the code or a command's output before you write it.

## 2. Do only what was asked

- Do not run commands in the user's own environments (a WSL distro, a container, another machine, their home directory) unless they ask. Offering is fine.
- Never run a recursive delete on a path built from a variable you have not printed and checked. For scratch work, use a hard-coded folder under the temp directory and refuse to delete anything outside it.
- Merge a PR only when the user tells you to in the current conversation (for example "squash merge #165"). Otherwise leave merging to the user.
- Push a release tag only after an explicit go-ahead. Preview it first with `.\New-GitTag.ps1 -WhatIf`.
- Never print, log or commit a secret or token. Do not commit `.env` files.
- Do not add paid CI resources (larger runners, minutes on a private repo) without the user's approval. Cost is a gate for any CI change. This repo is public, and standard GitHub-hosted runners are free for public repos.

## 3. Git and pull requests

- Never commit to `main`. Work on a topic branch. A git worktree is preferred over `git checkout`: see `.claude/skills/git-worktree/SKILL.md`. Path pattern: `../bolt-wt-<branch name with / replaced by ->`.
- Branch prefixes: `feature/`, `bugfix/`, `documentation/`, `hotfix/`, `test/`. Release prep PRs use `release/`.
- Check the branch with `git branch --show-current` before you commit. One topic per branch.
- No force pushes to shared branches. No `git reset --hard` on shared branches.
- Write multi-line commit, PR and issue text to a file and pass the file (`gh pr create --body-file`, `gh issue create --body-file`). Quoting it inline has corrupted PR bodies on Windows.
- Write the failing test first, then the fix.
- Before you ask to merge, check that CI is green on both Linux and Windows (`gh pr checks <number> --watch`).
- When the user says to merge, squash and delete the branch with `gh pr merge <number> --squash --delete-branch`. The repo setting "Automatically delete head branches" stays off, so the flag is what removes the remote branch.
  - `gh` cannot delete a local branch that a worktree has checked out. Remove the worktree first (`git worktree remove <path>`), or delete the remote branch afterwards with `git push origin --delete <branch>`.
  - The rule in section 2 still holds: ask before every merge, in the current conversation.
- Put follow-up work in a GitHub issue. Small fixes can roll into the next PR.

## 4. PowerShell

- Bolt needs PowerShell 7.0 or later. Use PowerShell cmdlets in scripts, docs and examples. Do not assume Unix tools (`grep`, `sed`, `awk`, `cut`, `head`, `tail`) exist.
- Use named parameters, not positional ones. Exceptions: `Write-Host`, `Write-Error`, `Write-Verbose`, `Push-Location`, `Pop-Location`, and script blocks in a pipeline.
- Put `[CmdletBinding()]` on scripts and functions. Task scripts in `.build/` are exempt because bolt runs them with `&`.
- Never use `Invoke-Expression`.
- Build paths with `Join-Path`, never a hard-coded `/` or `\`. Use `-Force` with `Get-ChildItem` so hidden folders such as `.build` show up.
- Task scripts end with an explicit `exit 0` or `exit 1`. bolt checks `$LASTEXITCODE`.
- Run PSScriptAnalyzer with the project settings: `Invoke-ScriptAnalyzer -Path bolt.ps1 -Settings .vscode/PSScriptAnalyzerSettings.psd1`.
- `.gitignore` line 76 (`[Rr]elease/`) matches `.scripts/release/`. Tracked files there are fine. A new file there needs `git add -f`. `git add <ignored path>` aborts the whole add, so use `git add -u` for changes to tracked files.

## 5. How Bolt works

- `bolt.ps1` is the orchestrator. Tasks are `Invoke-*.ps1` files in `.build/` (or the folder given by `-TaskDirectory`). Packages in `packages/` hold starter task sets.
- A task declares itself in comments at the top of the file: `# TASK:`, `# DESCRIPTION:`, `# DEPENDS:`. Keep them in the first 20 lines. Tab completion reads 20 lines and task discovery reads 30.
- Core tasks (`check`, `check-index`) live in `bolt.ps1`. A project task with the same name wins.
- Plain strings after the task names are forwarded to tasks through `-Arguments` and bind by position. A named argument (`-Environment prod`), before or after the task names, is rejected with an error (#137), so nothing reaches a task by name. That is why the version switch is `-ShowVersion` and not `-Version`: a bolt parameter takes its name away from anything else. Think about this before you add a bolt parameter with a common name.
- Tab completion is registered when `bolt.ps1` runs once in a session. It re-reads the task folder on every Tab press and caches nothing.
- Non-goals. Do not suggest or build these: build caching (skipping tasks when inputs did not change) and running tasks in parallel.
- Bolt is one script. There is no module and no module builder (ADR 0009), so a feature change edits only `bolt.ps1`, its tests and the docs.
- `bolt.ps1` has exactly one version line: `$script:BoltVersion = '0.0.0-dev'`. The release build rewrites the copy in `release/Bolt/` with `.scripts/release/Set-ScriptVersion.ps1`. Do not edit it or add another. `.\bolt.ps1 -ShowVersion` prints it.

## 6. The installers and the Worker

- `install.ps1` runs through `irm ... | iex` in the caller's own session. So it never calls `exit`, has no `param` block, does not change `$ErrorActionPreference`, uses ASCII only (`iex` turns other characters into `?`), and fails with `throw`. Its header explains why.
- `install.sh` is for curl and wget users. It checks for `pwsh` and runs `install.ps1` through it. It reads answers from the terminal when one is available. With no terminal it uses both defaults. CI runs `shellcheck` on it.
- A Cloudflare Worker (`worker/`, deployed by `worker.yml`) sends `install.ps1` to PowerShell user agents and `install.sh` to curl and wget. Everything else goes to the docs site.
- The Worker's live tests (`worker/integration/live.integration.js`) look for marker text in the first lines of both installers (`PS1_MARKER`, `SH_MARKER`). If you change that header text, change the markers in the same PR.

## 7. Tests

- Fast tests: `Invoke-Pester -Tag Core`. Everything: `Invoke-Pester`, or the `Invoke-Tests.ps1` wrapper, which also finds tests under `packages/`.
- CI runs Core, then Bicep-Tasks, then the full suite, on `ubuntu-latest`, `windows-latest` and `macos-latest`.
- The macOS job uses `macos-latest` (arm64). The Intel Mac runner is not tested, and nobody has run `install.sh` by hand on a Mac. Say only what CI covers. That runner image has no Terraform or Go, so `ci.yml` installs them with Homebrew (see `.github/workflows/ci.md`).
- Pester 5 traps:
  - Mock bodies cannot read `$script:` variables. Use a `$global:` table.
  - `-like` treats the backtick as its wildcard escape. Use `.StartsWith()` to match text that contains one.
  - A single `Where-Object` match is a string, so `$x[0]` is its first character. Wrap it in `@()`.
- Do not put exact test counts in docs.

## 8. Docs, README and CHANGELOG

- A change in behavior updates the docs in the same PR: `README.md`, `docs/`, and `CHANGELOG.md`.
- Each workflow in `.github/workflows/*.yml` has a matching `.md` and a prompt named `.github/prompts/document.<name>.workflow.prompt.md`. Change the workflow, then update its `.md`. Known gap: `worker.yml` has neither.
- CHANGELOG follows Keep a Changelog. Add entries under `## [Unreleased]` with a bold summary and sub-bullets, in present tense. Entries do not link to PRs.
- Check that the `### Added`, `### Changed` or `### Fixed` heading you want exists under `## [Unreleased]`. If it does not, an edit can drop the entry under the previous release. Read the file after you edit it.
- To prepare a release: change `## [Unreleased]` into `## [X.Y.Z] - YYYY-MM-DD`, add a new empty `## [Unreleased]` above it, and update both compare links at the bottom. `New-GitTag.ps1` reads the first version heading after `[Unreleased]`.
- Pushing a `v*` tag runs `release.yml`. After it finishes, download the zip, check its SHA256, and run `bolt.ps1 -ShowVersion` from it. Then do a live install: `irm https://bolt.motowilliams.com | iex`.
- Writing style: simple words and short sentences. ASCII only, no em dashes. Avoid filler such as "comprehensive", "robust", "leverage" and "seamless". Show a code example instead of more words.

## 9. More detail

- `.github/copilot-instructions.md`: longer reference (task system, Bicep starter, CI, troubleshooting).
- `.claude/skills/`: skills shared by Claude Code, Cursor and Copilot (`git-worktree`).
- `.github/instructions/`: rules for specific paths (`package-starter-development`).
- `.github/prompts/`: reusable prompts (release, docs, package starters).
- `docs/` and `CONTRIBUTING.md`: user and contributor docs.
