---
title: Decisions
nav_order: 7
has_children: true
permalink: /adr/
---

# Decision log

Architecture decision records (ADRs) for Bolt. Each record captures one decision: the context, what was decided, and the consequences. Newer records can supersede older ones, but old records stay so the reasoning is never lost.

Records are numbered in the order their decisions landed on `main`. The date on each record is that landing date, taken from git history, with the commit or pull request that introduced it. Most of these decisions were first written down in `architecture.md`, the old product requirements document, `IMPLEMENTATION.md`, or the changelog, and the records carry that original rationale.

| # | Decision | Type | Status | Landed | Commit / PR |
|:--|:---------|:-----|:-------|:-------|:------------|
| [0001](0001-local-first-execution.md) | Local-first: same commands locally and in CI | Principle | Accepted | 2025-10-17 | `318fb66` |
| [0002](0002-zero-dependency-orchestration.md) | Zero-dependency orchestration | Principle | Accepted | 2025-10-17 | `300df27` |
| [0003](0003-namespace-aware-dependencies.md) | Namespace-aware dependency resolution | Decision | Accepted | 2026-01-06 | `55d1d2b` |
| [0004](0004-no-automatic-build-caching.md) | No automatic build caching | Non-goal | Accepted | 2026-01-12 | #90 |
| [0005](0005-sequential-task-execution.md) | Sequential task execution | Non-goal | Accepted | 2026-01-12 | #90 |
| [0006](0006-no-task-arguments-via-cli.md) | No task argument passing via the CLI | Non-goal | Accepted | 2026-01-12 | #90, #93 |
| [0007](0007-discover-tasks-by-filename.md) | Discover tasks by `Invoke-*.ps1` filename | Decision | Accepted | 2026-01-27 | #108 |
| [0008](0008-one-scripted-installer.md) | One URL, one scripted installer | Decision | Accepted | 2026-12-07 | #143, #153 |
| [0009](0009-bolt-is-one-script.md) | Bolt is one script, not a module | Decision | Accepted | 2026-12-13 | #175, #184, #186, #187, #188 |

**Type** shows what kind of record it is: a *Principle* is a guiding rule, a *Decision* is a choice between real alternatives, and a *Non-goal* is something Bolt deliberately will not do. Scan the Type column for Non-goal to see everything that is out of scope.

## When to add a record

Add a record only for a decision that meets all three:
- it is about how Bolt itself behaves or is built (not the documentation site or its hosting),
- it is hard to reverse or affects users or contributors, and
- someone could plausibly undo it by accident.

Features, renames, and bug fixes belong in the changelog and the usage guide, not here. Not every change needs a record.

## How to add one

Copy the newest record, take the next number, and fill in Status, Date, Context, Decision, and Consequences. Add **Alternatives** (what else was considered, or what to do instead) whenever there are real ones, and a **Do not reintroduce** line when the decision exists to stop something from coming back. Add a row to the table above.

If a decision is replaced, set the old record's status to `Superseded by NNNN` instead of editing its text. If a proposal is turned down, record it with status `Rejected` so it is not proposed again.
