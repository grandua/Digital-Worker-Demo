# Framework Design Checklist Result: ambiguity warning fix

## Scope

- Changed files in scope: `EncapsulateCli/Encapsulate/Data/Codebase.cs`, `EncapsulateCli/Encapsulate/Program.cs`, `EncapsulateCli/Encapsulate.UnitTests/Integration/ProgramTests.cs`.
- Changed symbols: `Codebase.hasAmbiguousTypeDeclarations` (field), `Codebase.HasAmbiguousTypeDeclarations` (property), `Program.Scan` (signature), `Program.WriteReport` (method), `Program.WarnIfAmbiguous` (method), `ProgramTests` new test methods/constants.
- Profile: `naming-types` plus `member-extensibility-usage` for touched members.

## Sections in scope

- Naming Guidelines
- Type Design Guidelines
- Member Design Guidelines
- Designing for Extensibility
- Usage Guidelines
- Design Guidelines for Exceptions

## Outcome

- `[x]` Naming Guidelines: `hasAmbiguousTypeDeclarations` has no underscore prefix; `HasAmbiguousTypeDeclarations` is an affirmative boolean property; `WarnIfAmbiguous` is a verb phrase; no new types/enums/abbreviations.
- `[x]` Type Design Guidelines: no new types/structs/interfaces/static classes introduced; existing sealed classes unchanged in responsibility; no new enum.
- `[x]` Member Design Guidelines: `HasAmbiguousTypeDeclarations` is get-only; `WarnIfAmbiguous` takes 2 parameters; constructor initialization is minimal (`Lazy<bool>`); no new public fields, out/ref parameters, or extension methods.
- `[x]` Designing for Extensibility: no new abstractions, base classes, protected/virtual members, or sealing changes.
- `[x]` Usage Guidelines: no new collections/arrays/disposable resources; no behavior change to public collection APIs.
- `[x]` Design Guidelines for Exceptions: no new exceptions, catches, error codes, or exception-based control flow; `WarnIfAmbiguous` is `void`; `Program.Run`'s int exit code is the pre-existing CLI contract.

## Summary

- Passed: 6 sections (all in-scope items pass)
- Failed: 0
- Uncertain: 0
- N/A: guidelines within the selected sections that concern types/enums/structs/abstractions/collections/exceptions not introduced by this change
