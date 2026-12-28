namespace Encapsulate.Domain;

/// <summary>One counted member access as a plain position fact: the zero-based line and column of its receiver start.</summary>
public sealed record ReceiverAccess(int Line, int Column) : IComparable<ReceiverAccess>
{
    /// <summary>Orders accesses by position: line first, then column.</summary>
    public int CompareTo(ReceiverAccess? other) =>
        other is null ? 1 : (Line, Column).CompareTo((other.Line, other.Column));

    /// <summary>Reports a finding of the given kind at this access's zero-based position.</summary>
    public SmellFinding ToFinding(string path, SmellKind kind) => SmellFinding.At(path, (Line, Column), kind);
}
