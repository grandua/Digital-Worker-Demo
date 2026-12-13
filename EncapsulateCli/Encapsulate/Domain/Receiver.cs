namespace Encapsulate.Domain;

    //TODO: Code Smell -- Primitive Obsession [MEDIUM]: `string key` is a receiver key with domain meaning (ThisKey/BaseKey/normalized text); wrap it in a ReceiverKey value object. LOC estimate: ~12.
    /// <summary>The member accesses that share one receiver key. Feature Envy excludes the containing instance.</summary>
public sealed class Receiver(string key, IEnumerable<ReceiverAccess> accesses)
{
    /// <summary>The rule threshold both smell rules share: a receiver or argument must occur at least twice.</summary>
    public const int RepetitionThreshold = 2;

    /// <summary>Receiver key of an access on the containing instance, written implicitly or as `this`.</summary>
    public const string ThisKey = "this";

    /// <summary>Receiver key of an access on the base instance.</summary>
    public const string BaseKey = "base";

    private readonly IReadOnlyList<ReceiverAccess> occurrences = accesses.ToList();

    /// <summary>Selects the envied receivers from accesses grouped by receiver key; the envy rules live here.</summary>
    //TODO: Code Smell -- Static Member (non-constant) [HIGH]: EnviedFrom is a static computation over grouped accesses (borderline factory, flagged conservatively). Move to an instance on a grouping type or to a Domain service instance. LOC estimate: ~8.
    public static IEnumerable<SmellFinding> EnviedFrom(IEnumerable<IGrouping<string, ReceiverAccess>> grouped, string path) =>
        grouped.Select(group => new Receiver(group.Key, group))
            .Where(receiver => receiver.IsEnvied)
            .Select(receiver => receiver.CreateFinding(path, SmellKind.FeatureEnvy));

    private bool HasRepeatedAccess => occurrences.Count >= RepetitionThreshold;

    public bool IsEnvied => HasRepeatedAccess && !key.IsContainingInstance();

    //TODO: Code Smell -- Feature Envy [HIGH]: CreateFinding makes 3 external calls (first.Line, first.Column, SmellFinding.At) against 1 internal read of `occurrences`. Also Speculative Generality [MEDIUM]: the `kind` parameter always receives SmellKind.FeatureEnvy (only caller, line 21). LOC estimate: ~6.
    public SmellFinding CreateFinding(string path, SmellKind kind)
    {
        ReceiverAccess first = occurrences.MinBy(access => (access.Line, access.Column))!;
        return SmellFinding.At(path, (first.Line, first.Column), kind);
    }
}
