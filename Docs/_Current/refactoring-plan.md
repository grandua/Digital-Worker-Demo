# Refactoring Plan: encapsulate (code-smell audit, EncapsulateCli layout)

Workflow: /find-smells-and-plan-refactoring (Audit Mode: TODO comments only, no code/behavior changes).
Scope: unstaged/untracked changes per `git status --porcelain`: EncapsulateCli/Encapsulate/** and EncapsulateCli/Encapsulate.UnitTests/** (moved from Encapsulate/** and Encapsulate.UnitTests/**), plus Encapsulate.slnx. Docs/_Current planning files are not review targets.
Baseline: `dotnet build EncapsulateCli/Encapsulate.UnitTests/Encapsulate.UnitTests.csproj` succeeds with 0 warnings after the TODO edits (comment-only change).
This file replaces the prior session's plan. Its line references pointed at the pre-move layout (Encapsulate/Domain/Codebase.cs, Report.Distinct/OrderBy) and are no longer valid; C-1 and C-2 from that plan do not hold in the current code (see section 4).

Severity thresholds applied: CRITICAL (architecture layer violations, domain external deps, circular deps); HIGH (methods >20 lines, >3 params outside constructors, Feature Envy, non-constant static members, duplicate code >2 occurrences, duplicate switch / repeated discriminator read in >2 methods); MEDIUM (methods 11-20 lines, naming, message chains 3+ dots, and other smells by judgement); LOW (comment clarity).

## 1. Inspection pre-pass (T0)

- ReSharper InspectCode scoped pre-pass (`--include **/SourceTreeTests.cs`, `-e=WARNING`, `--no-build`) reported zero findings. The existing `Docs/_Current/inspect.sarif` contains 0 results and was reused as the pre-pass evidence (no re-run in this session).
- `AddSingleton` registrations: none in the CLI projects. No DI container is used.

## 2. Layer and dependency check (CRITICAL)

- Domain (`Domain/*.cs`: Receiver, ReceiverAccess, ReceiverKeyExtensions, SmellFinding, SmellKind, SourceFile): uses only `System` types. No Roslyn, I/O or environment access. PASS.
- Data (`Data/*.cs`): Roslyn wrappers, file-system reads (SourceTree) and assembly-path reads (Codebase.TrustedReferences). Data is the infrastructure layer by design. PASS.
- Presentation (`Presentation/Report.cs`): formats Domain findings only. PASS.
- Composition root (`Program.cs`) depends on Data and Presentation.
- Dependency direction: Program -> Data -> Domain; Program -> Presentation -> Domain. No cycles. PASS.
- CRITICAL findings: none.

## 3. Findings

Line numbers refer to the current files. Each finding has a `//TODO: Code Smell -- ...` comment at the location. "LOC estimate" counts the lines the fix touches. "not estimated" where the design is open.

### HIGH (refactor ASAP)

| ID | Smell | File:line | Snippet | LOC estimate |
|---|---|---|---|---|
| H-1 | Feature Envy | Data/CodeUnit.cs:49-52 | `Receiver.EnviedFrom(accesses.Where(a => a.IsCountable).GroupBy(a => a.ReceiverKey, a => a.ToReceiverAccess()), path)` (0 internal calls) | ~6 |
| H-2 | Feature Envy | Data/CallSite.cs:29-33 | `group.MinBy(c => c.Start)`, `SmellFinding.At(path, (first.Start.Line, first.Start.Character), ...)` | ~8 |
| H-3 | Feature Envy | Data/CallSite.cs:100 (Counted.Start) | `Origin.GetLocation().GetLineSpan().StartLinePosition` | ~6 |
| H-4 | Feature Envy | Data/MemberAccess.cs:51 (Start) | `ReceiverStart.GetLocation().GetLineSpan().StartLinePosition` (3 external calls, 0 internal) | ~4 |
| H-5 | Feature Envy | Data/ChainedMemberAccess.cs:8-17, 19-29 | ReceiverStart and ReceiverKey read `instance.JoinsConditionally`, `IsIndexerAccess`, `MemberSyntax`, `MemberName`, `ReceiverKey` and decide the key | ~15 |
| H-6 | Feature Envy | Domain/Receiver.cs:27-31 (CreateFinding) | `first.Line`, `first.Column`, `SmellFinding.At(...)` vs 1 internal read | ~6 |
| H-7 | Feature Envy (accepted at P4-b, still over threshold) | Presentation/Report.cs:15-16 | `FormattableString.Invariant($"  {DisplayName(finding.Kind)} ({finding.Line}, {finding.Column})")` | ~6 |
| H-8 | Static member (non-constant; borderline factory, flagged conservatively) | Domain/Receiver.cs:18-21 | `public static IEnumerable<SmellFinding> EnviedFrom(...)` | ~8 |
| H-9 | Duplicate code, 3 occurrences | Data/ConditionalMemberAccess.cs:8, :10; Data/ChainedMemberAccess.cs:14 | `ConditionalOf(...).Operation.Syntax` | ~6 |
| H-10 | Duplicate switch / repeated discriminator (IConditionalAccessOperation type read in 3 methods) | Data/MemberAccess.cs:21 (For), :93 (ConditionalOf); Data/CallSite.cs:86 (Unwrap) | see section 4 | not estimated |
| H-11 | Duplicate switch / repeated discriminator (SmellKind read in 4 methods) | Presentation/Report.cs:18-23; Support/Analysis.cs:81; Domain/AnalysisUnitTests.cs:116, :126 | see section 4 | ~10 |
| H-12 | Duplicate code, >2 occurrences (test assertion pattern) | Domain/FeatureEnvyRuleTests.cs:70, 80, 98, 181; Domain/PrimitiveObsessionRuleTests.cs:69, 79, 89, 99, 153 | `Assert.Equal([analysis.Locate(source, "...", kind)], findings)` (and single-finding form) | ~10 |
| H-13 | Duplicate code, >2 occurrences (test assertion pattern) | Domain/FeatureEnvyRuleTests.cs:88, 118, 160, 169; Domain/PrimitiveObsessionRuleTests.cs:59, 135, 143; Domain/AnalysisUnitTests.cs:106 | `Assert.Equal(0, analysis.CountOf(findings, SmellKind.X))` | ~8 |
| H-14 | Duplicate code, 3 occurrences (test expected output) | Integration/ProgramTests.cs:29, 41, 107 | `"Smelly.cs:\n  Feature Envy (6, 17)\n"` (and `dirty/` variant) | ~6 |
| H-15 | Long method >20 lines (test, 21-line span, 13 of which are an embedded raw-string fixture) | Domain/FeatureEnvyRuleTests.cs:41-61 | `EscapedMethodNamedNameofDoesNotSuppressAccesses` | ~6 |
| H-16 | Long method >20 lines (test, 23-line span, two literal arrays) | Domain/SmellFindingTests.cs:8-30 | `OrdersByPathThenLineThenColumnThenKind` | ~8 |

### MEDIUM (refactor when convenient)

| ID | Smell | File:line | Snippet | LOC estimate |
|---|---|---|---|---|
| M-1 | Long method 11-20 lines (12 lines) | Data/CodeUnit.cs:36-47 | `CollectFindings()` | ~6 |
| M-2 | Long method 11 lines | Data/MemberAccess.cs:70-80 | `IsInsideNameOf` | ~5 |
| M-3 | Long method 11 lines | Data/MemberAccess.cs:102-112 | `NormalizedTextOf` | ~6 |
| M-4 | Long method 11 lines | Data/SourceTree.cs:27-37 | `TryRead` | ~5 |
| M-5 | Long method 13-14 lines (test) | Integration/SourceTreeTests.cs:11-25 | `ScansDirectoriesRecursively...` | ~6 |
| M-6 | Long method 13 lines (test) | Integration/ProgramTests.cs:97-109 | `OutputUsesInvariantLineFeedsEvenForCrlfWriters` | ~6 |
| M-7 | Long method 14 lines (test) | Integration/CorpusRegressionTests.cs:21-34 | `LinkEndpointsReportsOneFeatureEnvyAndOnePrimitiveObsessionLine` | ~5 |
| M-8 | Long method 14 lines (test) | Domain/PrimitiveObsessionRuleTests.cs:103-116 | `ConstructorInitializerCallsAreSites` | ~4 |
| M-9 | Long method 16 lines (test) | Domain/AnalysisUnitTests.cs:28-43 | `EventFieldInitializerReportsFeatureEnvyAndPrimitiveObsessionForSameReceiver` | ~4 |
| M-10 | Message chain (3 dots) | Data/MemberAccess.cs:51; Data/CallSite.cs:100 | `GetLocation().GetLineSpan().StartLinePosition` | ~4 (same fix as H-4) |
| M-11 | Duplicate code, 2 occurrences (below HIGH threshold) | Data/CallSite.cs:57-65 vs Data/MemberAccess.cs:115-123 | parenthesis-peeling loop; CallSite version never reads `this` | ~8 |
| M-12 | Duplicate code, 2 occurrences (below HIGH threshold) | Data/CallSite.cs:29-33 vs Domain/Receiver.cs:27-31 | earliest-position-to-SmellFinding logic | ~8 (same fix as H-2/H-6) |
| M-13 | Duplicate condition, 2 occurrences | Data/ChainedMemberAccess.cs:13 and :25 | `instance.JoinsConditionally || IsConditionalBinding(instance.MemberSyntax)` | ~4 |
| M-14 | Speculative generality (unused members) | Data/MemberAccess.cs:41 (Line), :43 (Column) | no callers | ~4 |
| M-15 | Speculative generality (parameter always one value) | Domain/Receiver.cs:27 | `CreateFinding(string path, SmellKind kind)`: only caller passes FeatureEnvy | ~4 |
| M-16 | Speculative generality / dead file | Encapsulate.UnitTests/ZzProbeTests.cs | empty file (0 bytes) | ~0 (delete) |
| M-17 | Speculative generality / duplicate wrapper (test) | Integration/SourceTreeTests.cs:8-9 | `Write(...)` wraps base `WriteFile` | ~4 |
| M-18 | Primitive Obsession / Data Clump | Domain/SmellFinding.cs:7-8 (At); Data/MemberAccess.cs:39 | `(filePath, (line, column), kind)`; `(int Line, int Column)` tuple | ~15 (SourcePosition value type) |
| M-19 | Primitive Obsession | Domain/Receiver.cs:4 | `string key` receiver key | ~12 |
| M-20 | Naming: hides behavior | Data/MemberAccess.cs:90 | `ConditionalOf(owner)` returns the enclosing conditional access (ancestor walk); rename `EnclosingConditionalAccess` | ~6 |
| M-21 | Naming: misleading | Data/CallSite.cs:52-54 | `IsWrittenOrAncestorArgument` | ~3 |
| M-22 | Naming: misleading (base fixture named as a test) | Encapsulate.UnitTests/Support/TempDirectoryTests.cs:4 | abstract base ending in "Tests" | ~6 |
| M-23 | Naming: unclear verb-form name | Domain/Receiver.cs:18 and Data/CodeUnit.cs:49 | `EnviedFrom`, `EnviedAccessFindings` (fold into H-1/H-8 rename) | ~4 |

### LOW (nice to have: comment clarity)

| ID | Location | Issue | LOC estimate |
|---|---|---|---|
| L-1 | Data/MemberAccess.cs:49-50 | comment cites "M-8 decision" | ~2 |
| L-2 | Data/MemberAccess.cs:66-69 | comment cites "P3-a" and explains a reverted attempt | ~6 |
| L-3 | Data/MemberAccess.cs:100-101 | comment cites "plan P6-c" | ~2 |
| L-4 | Data/CallSite.cs:79-81 | comment cites "plan P6-c / M-3 decision" (covered by the duplicate-switch TODO nearby) | ~2 |
| L-5 | Data/SourceTree.cs:48 | comment cites "plan R9" | ~1 |
| L-6 | Data/Codebase.cs:9 | XML summary cites "plan R11" | ~1 |
| L-7 | Presentation/Report.cs:8-9 | comment cites "H-4 remainder" and "P4-b" | ~2 |
| L-8 | Program.cs:14-15 | comment cites "plan P7-a" | ~2 |
| L-9 | Encapsulate.UnitTests/Domain/FeatureEnvyRuleTests.cs:163, :173 | "Characterization (refactoring plan P1-a)" comments | ~1 |
| L-10 | Encapsulate.UnitTests/Integration/CorpusRegressionTests.cs:6 | summary cites "plan §6 corpus" | ~1 |

### Existing TODO left unchanged

- Encapsulate.UnitTests/Integration/CorpusRegressionTests.cs:7 `//TODO: Framework Design -- Sealing ...` (not part of this audit's categories; no "Ignore" instruction present; left as is).

## 4. Repeated discriminator table (step 1.l)

Counted by grep over the whole CLI tree (bin/obj excluded), comment lines excluded.

### 4a. SmellKind (enum) reads

| Site (file, method) | Reads | Outcome chosen |
|---|---|---|
| Presentation/Report.cs, DisplayName | 2 arms (switch) | display name |
| Support/Analysis.cs, OfKind | 1 (filter) | test filter |
| Domain/AnalysisUnitTests.cs, DuplicateTypeNamesInTwoFilesDoNotStopAnalysis | 1 (lambda) | count of kind |
| Domain/AnalysisUnitTests.cs, TopLevelStatementsInTwoFilesEachFormTheirOwnUnit | 1 (lambda) | count of kind |
| **Total** | **5 reads in 4 methods** | repeated (>2 methods) |

Note: production code selects behavior on SmellKind only in Report.DisplayName. Constructions (`new SmellFinding(..., SmellKind.X)`) are not reads and are not counted.

### 4b. Roslyn type/enum discriminators

| Discriminator | Site (file, method) | Reads | Outcome chosen | Repeated? |
|---|---|---|---|---|
| IConditionalAccessOperation (type) | Data/MemberAccess.cs, For (arm, line 21) | 1 | select ConditionalMemberAccess kind | yes (3 methods) |
| | Data/MemberAccess.cs, ConditionalOf (while, line 93) | 1 | walk to enclosing conditional access | |
| | Data/CallSite.cs, Unwrap (arm, line 86) | 1 | unwrap WhenNotNull | |
| InstanceReferenceKind / IInstanceReferenceOperation | Data/MemberAccess.cs, For (line 22); HasExplicitInstance (line 36) | 2 methods | kind selection; explicit-instance test | no (2 methods) |
| IPropertyReferenceOperation.Property.IsIndexer | Data/MemberAccess.cs, IsCountable (line 29); IsIndexerAccess (line 62) | 2 methods | exclude indexers | no (2 methods) |
| ArgumentKind | Data/CallSite.cs, IsExplicitArgument (line 40); IsExpandedParams (line 47) | 2 methods | explicit / expanded params | no (2 methods) |
| ParenthesizedExpressionSyntax | Data/MemberAccess.cs, UnwrapParentheses (line 118); Data/CallSite.cs, OutermostParenthesisOrSelf (line 60) | 2 methods | peel parentheses | no (2 methods; see M-11) |
| CompilationUnitSyntax / GlobalStatementSyntax | Data/CodeUnit.cs, IsAnalysisUnit (line 28); RootOperations (line 56) | 2 methods each | analysis unit / root operations | no (2 methods) |

## 5. Considered and not flagged

- Factory methods excluded from the static rule: SourceTree.FromArguments, CodeUnit.For, MemberAccess.For, SmellFinding.At.
- `Program.Main` (required static entry point).
- `ReceiverKeyExtensions` (static class with an extension method on `string`; allowed by the guideline).
- Constants: Receiver.RepetitionThreshold, ThisKey, BaseKey; Codebase.ImplicitGlobalUsings; Program.InvalidUsage; Analysis.TargetPath, Prelude.
- Long Parameter List: no non-constructor method has more than 3 parameters in the CLI code (Program.Run has 3). Test helper `Util.Four(int a, int b, int c, int d)` lives inside the Prelude string literal (fixture data), not in the code.
- Duplicate switch: no discriminator is read in more than 2 methods except the rows in section 4 flagged above.
- ReSharper item from the earlier plan (ConvertClosureToMethodGroup in SourceTree) is not reproduced in the current code.

## 6. Observations (not counted as smells)

- Codebase.Units calls `compilation.GetSemanticModel(tree)` once per descendant node; possible hot-path cost. Not a listed smell; measure before changing.
- CorpusRegressionTests depends on sibling directories (UrlShortener/, Calculator/) above the test binary. Environment coupling, not a listed smell.
- Two `OfType<GlobalStatementSyntax>()` expressions (CodeUnit.cs:28 and :56) are a 2-occurrence duplicate; below the threshold.
- Probe leftovers (ZzProbeTests.cs) suggest a cleanup pass; see M-16.

## 7. Next steps (for a later refactoring workflow, not part of this audit)

1. Delete ZzProbeTests.cs (M-16) and remove MemberAccess.Line/Column (M-14).
2. Introduce a SyntaxNode start-position extension and a SourcePosition value type (H-4, H-2, H-6, M-10, M-12, M-18); this removes most Feature Envy and the message chain.
3. Extract test assertion helpers in Support/Analysis.cs (H-12, H-13) and a shared expected-output constant in ProgramTests (H-14).
4. Decide on SmellKind display names (H-11) and on the IConditionalAccessOperation discriminator (H-10) before adding any new smell kind.
