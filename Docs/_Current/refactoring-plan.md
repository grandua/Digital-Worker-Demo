# Refactoring Plan: Encapsulate CLI self-scan (Feature Envy, Primitive Obsession)

Workflow session: b66a0b959a744ecd9d5d1732e17f5dd0 (/refactor).
Scope: EncapsulateCli/Encapsulate/** production code only. Tests are not changed (no rule or test changes).
Replaces the previous audit plan (kept only in its findings table, which is superseded by this file).

## Gate
- Baseline tests: `dotnet test Encapsulate.slnx` = 132 passed (verified).
- Baseline scan: `dotnet EncapsulateCli/Encapsulate/bin/Debug/net10.0/encapsulate.dll EncapsulateCli/Encapsulate`
  = 18 findings (saved to Docs/_Current/encapsulate-scan-baseline.txt). The global `encapsulate` tool is not installed; the built DLL is used.
- Keep rule: a step is kept only if (a) `dotnet test Encapsulate.slnx` = 132 passed and (b) the scan total drops. Otherwise revert.
- Constraints: methods <= 10 lines, <= 3 parameters, no new statics, no gratuitous wrappers.
- Scan note: the scanner ignores tuple receivers, so tuple-based fixes do not reduce its count (recorded in triage).

## Steps (one named refactoring each)

| Step | Named refactoring | Target finding(s) | Expected effect |
|---|---|---|---|
| P1 | Move Method: chained receiver start decision moves from ChainedMemberAccess.ReceiverStart into MemberAccess.ChainedReceiverStart | ChainedMemberAccess.cs:14 (Feature Envy on `instance`); removes the duplicated `instance.JoinsConditionally \|\| IsConditionalBinding(...)` condition (M-13) | -1 finding, duplicate condition gone |
| P2 | Move Method: chained receiver key decision moves into MemberAccess.ChainedReceiverKey | ChainedMemberAccess.cs:27 (Feature Envy on `instance`) | -1 finding |
| P3 | Triage (no code change expected): Receiver.CreateFinding, CallSite.ToFinding, Report.FormatLine, Program.Run, Counted.Start, MemberAccess.Start, CodeUnit | see triage note | recorded in Docs/_Current/encapsulate-triage.md |

Further steps are added only if P1/P2 keep the gate. Each candidate is evaluated against the gate before it is kept.

## Step details

### P1: ChainedReceiverStart
- Add to MemberAccess (internal, no parameters):
  `ChainedReceiverStart => JoinsConditionally || IsConditionalBinding(MemberSyntax) ? ConditionalOf(Source).Operation.Syntax : MemberSyntax;`
- ChainedMemberAccess.ReceiverStart becomes `For(Member.Instance!).ChainedReceiverStart`.
- Remove the TODO lines that this step resolves (ChainedMemberAccess.cs:8 and :20 are addressed in P1/P2).

### P2: ChainedReceiverKey
- Add to MemberAccess (internal, no parameters), body identical to the current ChainedMemberAccess.ReceiverKey logic with `this` in place of `instance`.
- ChainedMemberAccess.ReceiverKey becomes `For(Member.Instance!).ChainedReceiverKey`.

## Rules applied to every step
- Behavior is preserved exactly; each step is run through `dotnet test Encapsulate.slnx` and the scan.
- Revert on any test failure or on a non-decreasing finding total.
