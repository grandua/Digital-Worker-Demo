# High-Level Plan: smell-detection fixes (Encapsulate CLI)

**Status: PLAN ONLY.** No implementation in this step. Project root: `EncapsulateCli/`.

## 1. Objective
Fix three detection issues in the Encapsulate CLI: (1) Feature Envy reported on same-type receivers, (2) tuple receivers reported by Feature Envy and Primitive Obsession, (3) local variable declarator initializers forming their own analysis units (double counting).

## 2. Scope
- In: `Encapsulate/Data/CodeUnit.cs`, `Encapsulate/Data/MemberAccess.cs`, `Encapsulate/Data/CallSite.cs`, `Encapsulate/README.md` (Rules), `Encapsulate.UnitTests/Domain/FeatureEnvyRuleTests.cs`, `Encapsulate.UnitTests/Domain/PrimitiveObsessionRuleTests.cs`, `Encapsulate.UnitTests/Domain/AnalysisUnitTests.cs`.
- Out: chained receivers, nested/outer-type subtleties, changes to existing PO same-type or `this`/`base` behavior, `SourceTreeTests` casing failure (pre-existing, unrelated), new classes.

## 3. Architecture impact
- No new classes, no new associations. Changes add members to existing types only.
- Flow (unchanged spine): Roslyn operation walk (`CodeUnit`) -> `MemberAccess` -> `CodeUnit.EnviedAccessFindings` (Feature Envy grouping) / `CallSite` (Primitive Obsession) -> `SmellFinding`.
- Lazy-class and CRC-card checks: not triggered (0 new classes).
- Layer rule: all changes stay in Data; Domain `Receiver`/`SmellFinding` untouched.
- Rules: no static members, no tuples or out parameters in new code, one parameter per method, derived values as computed properties.

## 4. Design decisions
| Topic | Decision |
|---|---|
| Item 1 receiver type | `MemberAccess.ReceiverType => Member.Instance?.Type` (static type of the written receiver). |
| Item 1 containing type | `CodeUnit` resolves the containing type symbol once (from the semantic model and unit scope); null for top-level statements. |
| Item 1 filter | Feature Envy only, in `CodeUnit.EnviedAccessFindings`: drop accesses whose `ReceiverType` equals the containing type via `SymbolEqualityComparer.Default` (so `Target?` matches `Target`). |
| Item 1 PO | Unchanged. Same-type and `this`/implicit receivers still count for PO. Containing type is NOT passed into `CallSite`. |
| Item 2 tuple check | `ReceiverType?.IsTupleType == true` (on `ITypeSymbol`, no cast). |
| Item 2 FE | Filter tuple receivers together with same-type receivers. |
| Item 2 PO | Filter only counted arguments whose outermost member's receiver is a tuple; expose receiver type on `MemberAccess`, read it in `CallSite.CountedArguments`. |
| Item 2 rule change | Deliberate: tuple element reads are never reported by either smell. |
| Item 3 | `IsAnalysisUnit`: add `VariableDeclaratorSyntax => false,` after the field/event declarator arm and before `_`. Field/property initializers remain units. |

## 5. TDD order
1. **Item 3 (smallest, red then green).** Add `ScanMethod("var a = o.Total; var b = o.Tax + o.Total;")` expecting exactly 1 Feature Envy (currently 2). Add `VariableDeclaratorSyntax => false` in `CodeUnit.IsAnalysisUnit`. Confirm `FieldInitializerCountsRepeatedAccessesAtTheThreshold` still passes. Run `dotnet test Encapsulate.slnx`.
2. **Item 1 (red then green).** Add `Target` class with fields `Total`/`Tax` and `int CompareTo(Target? other) => other.Total + other.Tax` expecting 0 Feature Envy (currently 1). Add a different-type control receiver expecting 1. Add `ReceiverType` on `MemberAccess`, containing-type resolution in `CodeUnit`, and the same-type filter in `EnviedAccessFindings`. Run tests.
3. **Item 2 (red then green).** Update `FeatureEnvyRuleTests` inline data `"var t = (1, 2); var a = t.Item1 + t.Item2;"` from 1 to 0. Add `PrimitiveObsessionRuleTests` case: `Util.Take(t.Item1, t.Item2)` with tuple `t` expecting 0. Add tuple filter to Feature Envy grouping and PO `CountedArguments`. Run tests.
4. **Docs.** Update `Encapsulate/README.md` "Rules": same-type receivers are not Feature Envy; tuple receivers are never reported by either smell.
5. **Dogfood.** `dotnet run --project Encapsulate -- Encapsulate`. `Domain/SmellFinding.cs` must report no findings; other files' findings remain.

## 6. Test cases
- Item 3: `ScanMethod` repeated accesses across two declarators -> 1 FE. Field initializer repeated accesses still counted (existing test).
- Item 1: `CompareTo(Target? other) => other.Total + other.Tax` -> 0 FE. Different-type receiver (e.g. `Order o` in `Target`) -> still 1 FE. Existing `this`/`base` tests unchanged.
- Item 2: `var t = (1, 2); var a = t.Item1 + t.Item2;` -> 0 FE (updated). `Util.Take(t.Item1, t.Item2)` -> 0 PO (new). Existing PO same-type/`this` tests unchanged.

## 7. Acceptance criteria
- `dotnet build Encapsulate.slnx` and `dotnet test Encapsulate.slnx` green (except pre-existing out-of-scope `SourceTreeTests` casing failure).
- `ScanMethod("var a = o.Total; var b = o.Tax + o.Total;")` yields exactly 1 FE.
- Same-type receiver FE suppressed; different-type FE still reported.
- Tuple receivers produce neither FE nor PO.
- PO behavior for `this`/implicit/same-type receivers unchanged.
- README Rules updated for Items 1 and 2.
- Dogfood: `Domain/SmellFinding.cs` has zero findings.

## 8. Risks
- Containing type resolution for nested or partial types may differ from expectations. Out of scope; direct receivers only.
- `ReceiverType` may be null for error-typed receivers; the filter must treat null as "not same-type" and "not tuple".
- Dogfood run may surface new findings in other files once Item 1 changes groupings; expected, verify only `SmellFinding.cs` is zero.

## 9. Assumptions
- `Member.Instance?.Type` is the static type for direct receivers in the Roslyn version pinned in the project.
- The `Analysis` test helper's prelude `Target` class does not collide with the new test `Target` (use a distinct class scope inside the test source).

## 10. Verification
1. `dotnet build EncapsulateCli/Encapsulate.slnx`
2. `dotnet test EncapsulateCli/Encapsulate.slnx`
3. `dotnet run --project EncapsulateCli/Encapsulate -- EncapsulateCli/Encapsulate` and confirm `Domain/SmellFinding.cs` has no findings.
