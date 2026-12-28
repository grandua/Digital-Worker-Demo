using Microsoft.CodeAnalysis;

namespace Encapsulate.Data;

/// <summary>A member access whose receiver is another member access (`o.B.Total` reads through `o.B`).</summary>
public sealed class ChainedMemberAccess(IOperation operation) : MemberAccess(operation)
{
    protected override SyntaxNode ReceiverStart => For(Member.Instance!).ChainedReceiverStart;

    // The receiver key of a chained access is the key of its receiver (plan R1), with the indexer shape checked first.
    public override string ReceiverKey => For(Member.Instance!).ChainedReceiverKey;
}
