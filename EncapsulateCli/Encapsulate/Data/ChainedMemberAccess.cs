using Microsoft.CodeAnalysis;

namespace Encapsulate.Data;

/// <summary>A member access whose receiver is another member access (`o.B.Total` reads through `o.B`).</summary>
public sealed class ChainedMemberAccess(IOperation operation) : MemberAccess(operation)
{
    //TODO: Code Smell -- Feature Envy [HIGH]: ReceiverStart and ReceiverKey read 4+ members of `instance` (JoinsConditionally, IsIndexerAccess, MemberSyntax, MemberName, Source, ReceiverKey) and make the decision in this class; move the joined-key decision into MemberAccess. Also Duplicate Code [HIGH] for the `ConditionalOf(...).Operation.Syntax` expression (see ConditionalMemberAccess.cs:8). LOC estimate: ~15.
    protected override SyntaxNode ReceiverStart
    {
        get
        {
            MemberAccess instance = For(Member.Instance!);
            return instance.JoinsConditionally || IsConditionalBinding(instance.MemberSyntax)
                ? ConditionalOf(instance.Source).Operation.Syntax
                : instance.MemberSyntax;
        }
    }

    //TODO: Code Smell -- Duplicate Code [MEDIUM]: the condition `instance.JoinsConditionally || IsConditionalBinding(instance.MemberSyntax)` repeats in ReceiverStart (line 13) and here; fold into the instance decision from H-5. LOC estimate: ~4.
    // The receiver key of a chained access is the key of its receiver (plan R1), with the indexer shape checked first.
    public override string ReceiverKey
    {
        get
        {
            MemberAccess instance = For(Member.Instance!);
            return instance.IsIndexerAccess || !(instance.JoinsConditionally || IsConditionalBinding(instance.MemberSyntax))
                ? NormalizedTextOf(instance.MemberSyntax)
                : $"{instance.ReceiverKey}{(instance.JoinsConditionally ? "?" : string.Empty)}.{instance.MemberName}";
        }
    }
}
