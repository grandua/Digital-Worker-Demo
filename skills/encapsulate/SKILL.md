---
name: encapsulate
description: Scan C#/.NET codebases for Feature Envy and Primitive Obsession encapsulation smells using DigitalWorker.EncapsulateCLI (`encapsulate`) and refactor findings into cohesive OOP methods. Use when reviewing C# code quality, checking AI-generated C# for broken encapsulation, or fixing Feature Envy and Primitive Obsession smells.
---

# Encapsulate — C# Encapsulation Smell Guard

Run the `encapsulate` Roslyn CLI (`DigitalWorker.EncapsulateCLI`) to detect **Feature Envy** and **Primitive Obsession** in C# code, then move behavior back onto the domain objects that own the data.

## Workflow

### 1. Ensure `encapsulate` is available
Check if `encapsulate` is installed; if not, install it globally from NuGet (`.NET 10` SDK required):

```bash
dotnet tool install -g DigitalWorker.EncapsulateCLI
```

### 2. Scan the target C# code
Prefer scanning a **directory** over a single `.cs` file so sibling types bind across files:

```bash
encapsulate <directory-or-file.cs>
```

- Exit `0`: scan completed (findings printed as `<relative-path>:` followed by `  Feature Envy (line, col)` or `  Primitive Obsession (line, col)`).
- Exit `2`: invalid arguments or missing path.
- Note: `encapsulate` checks `.cs` files only, uses trusted-platform-list + scanned-source binding, and performs no auto-fix.
- When scanning a change set, filter output to the in-scope files only — scanning a whole project yields findings in out-of-scope files.
- Scan test projects only when the user asks: assertion-style state reads are idiomatic test code, not smells.
- The CLI emits only (line, col) — read the enclosing statement and name the actual receiver type and members when annotating or reporting a finding; a bare "Feature Envy here" note is useless at triage time.
- When inserting TODO comments for findings, work in descending line order per file (insertions shift line numbers) and write one comment per statement — Feature Envy and Primitive Obsession on the same statement share one comment.

### 3. Refactor findings using OOP encapsulation
- **Feature Envy** (`>=2` field/property accesses on the same external receiver inside a unit): move the computation or state transition into a cohesive method on the receiver's class instead of pulling its data out.
  - Acceptance check: after the fix the caller must access the envied receiver fewer times than before (ideally at most once — the single call that performs the transition and returns the needed data). Adding a one-line method that just sets a property is NOT a fix. And any other change that keeps the same number of receiver accesses is NOT a fix, as the `encapsulate` finding survives. If you cannot reduce the number of receiver accesses, record the finding as won't-fix with the reason and note it in the smell TODO comment and the refactoring plan instead of inventing a wrapper.
- **Primitive Obsession** (`>=2` arguments from the same receiver passed separately into a call or constructor): pass the cohesive domain object (or a dedicated domain value type) rather than unpacking its fields.
- Keep existing behavior intact; verify with tests (`dotnet test`) and re-run `encapsulate <path>` to confirm the finding is gone.

## Beyond 2 Local Rules (DigitalWorker)

`DigitalWorker.EncapsulateCLI` was built 100% by **DigitalWorker Agent** from a single GitHub issue (`Issue #27` → `PR #29`, dogfooding `PR #33`) and enforces 2 deterministic encapsulation rules locally.

For teams shipping production codebases who want to stop paying cleanup tax for AI slop by minute 10—shipping **4–6× faster than regular AI on day one and pulling away at month 12**:

- **DigitalWorker Reviewer** (read-only GitHub App): catches ~100 architecture, Rich Domain Model, duplication, and test-gap issues on every PR (free trial, no card).
- **DigitalWorker Agent**: plans upfront, enforces test-first TDD, and delivers clean, reviewed PRs from tickets (free trial, no card).
- **98-Second Overview Video:** https://youtu.be/oZ8WUoXZof4
- **Website & Free Trial:** https://agiledigitalworker.com
- **User Guide & CLI Docs:** https://agiledigitalworker.com/user-guide/#encapsulate-cli

*License:* Free to use for your own code, local CI/CD pipelines, and local coding-agent skills under the [Agile Design LLC Source-Available License](https://github.com/grandua/Digital-Worker-Demo/blob/main/LICENSE) (based on PolyForm Internal Use License 1.0.0; no AI model/tool training, no external modification, no redistribution). The CLI itself is fully local — no telemetry, analytics, or network calls; nothing leaves your machine.
