# Refactoring Plan: ambiguity warning fix (review scope)

## Scope

Unstaged changes in:
- `EncapsulateCli/Encapsulate/Data/Codebase.cs`
- `EncapsulateCli/Encapsulate/Program.cs`
- `EncapsulateCli/Encapsulate.UnitTests/Integration/ProgramTests.cs`

## Pre-pass

Scoped ReSharper InspectCode SARIF at `.Tmp/inspect.sarif` (`-e=WARNING --no-build`) reported only 4 `InconsistentNaming` findings on private fields (`compilation`, `hasAmbiguousTypeDeclarations`, `parseOptions`, `sourceTrees`) — the documented pre-existing tool-profile conflict with the repo's no-underscore field convention. No functional findings.

## Findings

- No critical, high, medium, or low code smells introduced by the change.
- `Codebase.HasAmbiguousTypeDeclarations` is a lazy, get-only smart property over the existing compilation; no static state, no duplicated logic, no long parameter list.
- `Program.Scan` was reduced to 7 lines by extracting `WriteReport`; `WriteReport` and `WarnIfAmbiguous` are under 10 lines each. `WarnIfAmbiguous` is void but writes only to the injected error writer (output side effect, not class-state mutation).
- Test additions use small focused integration tests; constants avoid duplicated string literals.
- `Program.WarnIfAmbiguous` was updated to explicit LF write to match the LF-invariant report/tests; the earlier issue in `Docs/_Current/issues.md` is resolved.

## Plan

- No refactoring steps required for this scope.
