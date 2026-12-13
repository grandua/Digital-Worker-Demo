using Encapsulate.Domain;

namespace Encapsulate.Presentation;

/// <summary>Groups the (already de-duplicated and ordered) findings into one header per file plus smell lines.</summary>
public sealed class Report(IReadOnlyList<SmellFinding> findings)
{
    //TODO: Code Smell -- Comment Clarity [LOW]: comment cites "H-4" and "P4-b" plan IDs; state the decision in plain words. LOC estimate: ~2.
    // H-4 remainder accepted at P4-b: grouping and the sort key live on SmellFinding; reading the three fields of a
    // data record to format its line is presentation, not envy.
    public IReadOnlyList<string> Render() => findings
        .GroupBy(finding => finding.FilePath)
        .SelectMany(group => new[] { $"{group.Key}:" }.Concat(group.Select(FormatLine)))
        .ToList();

    //TODO: Code Smell -- Feature Envy [HIGH]: FormatLine reads three fields of SmellFinding (Kind, Line, Column) and calls one internal method. The earlier decision (P4-b) accepted it, but it still meets the >threshold rule; kept active. Possible fix: SmellFinding.ToReportLine(). LOC estimate: ~6.
    private string FormatLine(SmellFinding finding) =>
        FormattableString.Invariant($"  {DisplayName(finding.Kind)} ({finding.Line}, {finding.Column})");

    //TODO: Code Smell -- Duplicate Switch (repeated discriminator) [HIGH]: SmellKind is read in 4 methods: Report.DisplayName (switch), Analysis.OfKind (test filter), AnalysisUnitTests.DuplicateTypeNamesInTwoFilesDoNotStopAnalysis (line 116), AnalysisUnitTests.TopLevelStatementsInTwoFilesEachFormTheirOwnUnit (line 126). Plan table in refactoring-plan.md. LOC estimate: ~10 (once SmellKind gains a display name or the test filters use a helper).
    private string DisplayName(SmellKind kind) => kind switch
    {
        SmellKind.FeatureEnvy => "Feature Envy",
        SmellKind.PrimitiveObsession => "Primitive Obsession",
        _ => throw new InvalidOperationException($"Unknown smell kind: {kind}"),
    };
}
