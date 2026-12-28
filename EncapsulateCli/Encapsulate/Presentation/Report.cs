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

    //TODO: Code Smell -- Feature Envy [HIGH, triage T-11, won't-fix]: FormatLine reads three fields of SmellFinding. Moving the line text onto the Domain record would put presentation formatting in Domain (layer rule); P4 did not apply. See Docs/_Current/encapsulate-triage.md.
    private string FormatLine(SmellFinding finding) =>
        FormattableString.Invariant($"  {DisplayName(finding.Kind)} ({finding.Line}, {finding.Column})");

    //TODO: Code Smell -- Duplicate Switch (repeated discriminator) [HIGH, triage T-13, won't-fix]: DisplayName is the only SmellKind display switch in production code; no second copy exists to consolidate. The SmellKind reads in test code (Analysis.OfKind and the AnalysisUnitTests filters) are out of scope (no test changes) and do not format text. Moving display text onto the Domain enum would put presentation in Domain (layer rule), and a static extension on the enum is outside the rules. See Docs/_Current/encapsulate-triage.md.
    private string DisplayName(SmellKind kind) => kind switch
    {
        SmellKind.FeatureEnvy => "Feature Envy",
        SmellKind.PrimitiveObsession => "Primitive Obsession",
        _ => throw new InvalidOperationException($"Unknown smell kind: {kind}"),
    };
}
