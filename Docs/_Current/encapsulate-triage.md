# Encapsulate self-scan: residual findings triage

Scope: `EncapsulateCli/Encapsulate/**` production code. Tests were not changed.
Scanner: `dotnet EncapsulateCli/Encapsulate/bin/Debug/net10.0/encapsulate.dll EncapsulateCli/Encapsulate` (the global `encapsulate` tool is not installed).
Positions below are the scanner's 1-based `line, column` of the envied or polluting expression.

## Results

| Measure | Baseline | Now |
|---|---|---|
| Tests (`dotnet test Encapsulate.slnx`) | 132 passed | 132 passed |
| Findings (Feature Envy + Primitive Obsession) | 14 | 14 |

No finding was removed in this pass. The changes were dead-code removal and a comment repair (listed below), which the scanner does not measure.

## Changes made in this pass

| Change | File | Reason |
|---|---|---|
| Removed `MemberAccess.Line` and `Column` | `Data/MemberAccess.cs` | No callers (Speculative Generality). |
| Removed the constant `kind` parameter of `Receiver.CreateFinding` | `Domain/Receiver.cs` | Its only caller always passed `SmellKind.FeatureEnvy`. |
| Repaired the `Codebase` class summary | `Data/Codebase.cs` | A stray `<summary>` and a TODO sat inside the doc comment; the implicit-usings reason is now stated in words. |
| Recorded the classification of each residual | the source TODO at each site | Each residual has a `won't-fix` TODO naming its triage ID. |

## Residual findings

| ID | Finding | Position | Source TODO | Classification |
|---|---|---|---|---|
| T-1 | Feature Envy | `Data/CallSite.cs` 33:39 | CallSite.cs:29 | Won't fix |
| T-2 | Feature Envy | `Data/CallSite.cs` 46:40 | CallSite.cs:43 | Won't fix |
| T-3 | Feature Envy | `Data/CallSite.cs` 65:16 | CallSite.cs:59 | Won't fix |
| T-4 | Feature Envy | `Data/CallSite.cs` 75:41 | CallSite.cs:72 | Won't fix |
| T-5 | Feature Envy | `Data/CodeUnit.cs` 59:30 | CodeUnit.cs:56 | Won't fix |
| T-6 | Feature Envy | `Data/CodeUnit.cs` 47:37 | CodeUnit.cs:37 | Won't fix |
| T-7 | Feature Envy | `Data/CodeUnit.cs` 84:9 | CodeUnit.cs:82 | Won't fix |
| T-8 | Feature Envy + Primitive Obsession | `Data/Codebase.cs` 63:68 | Codebase.cs:62 | Won't fix |
| T-9 | Feature Envy + Primitive Obsession | `Data/MemberAccess.cs` 40:53 | MemberAccess.cs:38 | Won't fix |
| T-10 | Feature Envy | `Data/MemberAccess.cs` 128:72 | MemberAccess.cs:117 | Won't fix |
| T-11 | Feature Envy | `Presentation/Report.cs` 18:54 | Report.cs:16 | Won't fix |
| T-12 | Feature Envy | `Program.cs` 25:16 | Program.cs:14 | Won't fix |

Total: 14 findings (T-8 and T-9 each carry two).

## Reasons and rejected options

**T-1 (CallSite `ToFinding`, reads `Counted.Start`).** The envied owner is the Roslyn `LinePosition` struct, which Data cannot extend. Rejected: a Data-side helper that reads the struct, because it only moves the same reads. The duplicate of `Receiver.CreateFinding` was already removed.

**T-2 (CallSite `AppearsInSource`, reads `IArgumentOperation`).** The owner is a Roslyn interface. Rejected: wrapping the interface, because the rules forbid static helpers and a wrapper would only relocate the reads.

**T-3 (CallSite `OutermostParenthesisOrSelf`, walks `SyntaxNode.Parent`).** The owner is a Roslyn type. Rejected: a shared `SyntaxNode` helper, because it would have to be static; the rules allow static only for constants and primitive extensions. The parenthesis peeling duplicated in `MemberAccess` is recorded under the same decision.

**T-4 (CallSite `ValuesOf`, reads `IArgumentOperation.Value`).** The owner is a Roslyn interface. Rejected: the same wrapper as T-2.

**T-5 (CodeUnit lambda, `IsOnType` over a `MemberAccess`).** Rejected: moving `IsOnType` onto `MemberAccess` was tried and left the finding at the same count, so it was reverted.

**T-6 (CodeUnit `CollectFindings`, reads `AccessCollector`).** Rejected: moving finding assembly into the collector, because it would hand the collector the containing type and the semantic model.

**T-7 (CodeUnit `PropertyInitializer`, reads two Roslyn syntax nodes).** The owner is a Roslyn type. Rejected: the same wrapper reasoning as T-2.

**T-8 (Codebase `ParseSource`, reads `SourceFile` and passes strings to Roslyn).** Rejected: moving the parse onto `SourceFile` puts a Roslyn dependency in Domain, which breaks the layer rule. The envy only moved to `ParseText`, so the move was reverted.

**T-9 (MemberAccess `ToReceiverAccess`, reads the Roslyn `LinePosition` twice).** Rejected: passing the Roslyn struct to Domain, because `ReceiverAccess` is a Domain type and must not depend on Roslyn.

**T-10 (MemberAccess member arm, reads `MemberAccessExpressionSyntax`).** The owner is a Roslyn type. Rejected: the same wrapper reasoning as T-2.

**T-11 (Report `FormatLine`, reads three fields of `SmellFinding`).** Rejected: moving the line text onto the Domain record, because presentation formatting would sit in Domain.

**T-12 (Program `Run`, reads `SourceTree.Exists` and `SourceTree.Root`).** Rejected: moving the branch into `SourceTree`, because Data would then write the console message. The composition root must choose the branch.

**T-13 (SmellKind display switch, recorded in `Presentation/Report.cs`, not a current finding).** `DisplayName` is the only SmellKind display switch in production code, so there was no duplicate to consolidate. The other SmellKind reads are in test code, which this pass does not change, and they format no text. Rejected: moving display text onto the Domain enum (presentation in Domain), and a static extension method on the enum (outside the rules).
