using Microsoft.CodeAnalysis;

namespace Encapsulate.Data;

/// <summary>A member access whose receiver is a conditional access (`o?.B.Total` reads through `o?.B`).</summary>
public sealed class ConditionalMemberAccess(IOperation operation) : MemberAccess(operation)
{
    //TODO: Code Smell -- Duplicate Code [HIGH]: the expression `ConditionalOf(...).Operation.Syntax` appears 3 times (here at lines 8 and 10, and ChainedMemberAccess.cs:14); extract one helper on MemberAccess. LOC estimate: ~6.
    protected override SyntaxNode ReceiverStart => ConditionalOf(Member).Operation.Syntax;

    public override string ReceiverKey => NormalizedTextOf(ConditionalOf(Member).Operation.Syntax);

    internal override bool JoinsConditionally => true;
}
