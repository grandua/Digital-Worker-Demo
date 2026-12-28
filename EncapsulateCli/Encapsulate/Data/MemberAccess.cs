using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using Microsoft.CodeAnalysis.Operations;
using Microsoft.CodeAnalysis.Text;

using Encapsulate.Domain;

namespace Encapsulate.Data;

/// <summary>
/// One field or property access wrapped from a Roslyn operation. It owns the receiver-key rules
/// (plan R1-R3, R7) and reports at the start of its receiver expression (plan R15).
/// The receiver kind is selected once by <see cref="For"/>; each kind overrides only the behavior that differs.
/// </summary>
public abstract class MemberAccess(IOperation operation)
{
    /// <summary>Selects the receiver kind of an access; the only place that reads the receiver-kind discriminators.</summary>
    public static MemberAccess For(IOperation operation) => operation switch
    {
        IMemberReferenceOperation { Instance: IConditionalAccessInstanceOperation } => new ConditionalMemberAccess(operation),
        IMemberReferenceOperation { Instance: IInstanceReferenceOperation { ReferenceKind: InstanceReferenceKind.ContainingTypeInstance } } => new ContainingInstanceMemberAccess(operation),
        IMemberReferenceOperation { Instance: IMemberReferenceOperation } => new ChainedMemberAccess(operation),
        _ => new PlainMemberAccess(operation),
    };

    public bool IsCountable => operation switch
    {
        IPropertyReferenceOperation { Property.IsIndexer: true } => false,
        IMemberReferenceOperation member => HasExplicitInstance(member.Instance) && !IsInsideNameOf,
        _ => false,
    };

    /// <summary>Whether the access carries a written receiver: not absent and not an implicit receiver or pattern input.</summary>
    private bool HasExplicitInstance(IOperation? instance) =>
        instance is not (null or IInstanceReferenceOperation { ReferenceKind: InstanceReferenceKind.ImplicitReceiver or InstanceReferenceKind.PatternInput });

    //TODO: Code Smell -- Feature Envy + Primitive Obsession [triage T-9, won't-fix]: ToReceiverAccess reads Start (Roslyn LinePosition) twice and passes two ints; ReceiverAccess is a Domain type that cannot take a Roslyn struct. See Docs/_Current/encapsulate-triage.md.
    /// <summary>The domain-side view of this access: only the zero-based receiver start position.</summary>
    public ReceiverAccess ToReceiverAccess() => new(Start.Line, Start.Character);

    public ITypeSymbol? ReceiverType => Member.Instance?.Type;

    /// <summary>Whether this access counts before same-type filtering: countable and not on a tuple receiver (tuple receivers are never reported).</summary>
    public bool IsCountableNonTuple => IsCountable && ReceiverType?.IsTupleType != true;

    public virtual string ReceiverKey => NormalizedTextOf(Member.Instance!.Syntax);

    protected IMemberReferenceOperation Member => (IMemberReferenceOperation)operation;

    //TODO: Code Smell -- Message Chain [MEDIUM]: `ReceiverStart.GetLocation().GetLineSpan().StartLinePosition` is a 3-dot chain (same chain in CallSite.cs:100). Introduce a SyntaxNode extension for the start position. LOC estimate: ~4.
    //TODO: Code Smell -- Feature Envy [HIGH]: Start makes 3 external Roslyn calls and no internal call beyond ReceiverStart. Same fix as the chain above. LOC estimate: ~4.
    // The GetLocation().GetLineSpan().StartLinePosition chain is the canonical Roslyn position idiom (M-8 decision:
    // accepted); a helper would only wrap this framework call, used twice with no logic between the links.
    private LinePosition Start => ReceiverStart.GetLocation().GetLineSpan().StartLinePosition;

    protected virtual SyntaxNode ReceiverStart => Member.Instance!.Syntax;

    /// <summary>Whether this access joins its receiver with `?.` (only the conditional kind does).</summary>
    internal virtual bool JoinsConditionally => false;

    internal SyntaxNode MemberSyntax => Member.Syntax;

    internal string MemberName => Member.Member.Name;

    internal bool IsIndexerAccess => Member is IPropertyReferenceOperation { Property.IsIndexer: true };

    internal IOperation Source => operation;

    /// <summary>Where this access's receiver starts when this access is itself the receiver of a chained access.</summary>
    internal SyntaxNode ChainedReceiverStart =>
        JoinsConditionally || IsConditionalBinding(MemberSyntax) ? ConditionalOf(Source).Operation.Syntax : MemberSyntax;

    /// <summary>The receiver key this access contributes when it is the receiver of a chained access (indexer shape checked first).</summary>
    internal string ChainedReceiverKey =>
        IsIndexerAccess || !(JoinsConditionally || IsConditionalBinding(MemberSyntax))
            ? NormalizedTextOf(MemberSyntax)
            : $"{ReceiverKey}{(JoinsConditionally ? "?" : string.Empty)}.{MemberName}";

    //TODO: Code Smell -- Comment Clarity [LOW]: comments cite internal plan IDs (M-8, P3-a, P6-c) instead of stating intent; reword so the comment stands alone. LOC estimate: ~6.
    // The operation-level walks are kept on purpose: a syntax-ancestor ConditionalAccessExpressionSyntax lookup was
    // attempted for P3-a and reverted (Roslyn nests IConditionalAccessOperations without mirroring the nesting in
    // ConditionalAccessExpressionSyntax spans, so the syntax ancestor differs from the operation ancestor), and a
    // syntax-level nameof test would misclassify bare verbatim `@nameof` user methods.
    //TODO: Code Smell -- Long Method [MEDIUM]: IsInsideNameOf spans 11 lines (70-80). A LINQ-free ancestor walk; could be a single `Member.Ancestors().OfType<INameOfOperation>().Any()`-style helper. LOC estimate: ~5.
    private bool IsInsideNameOf
    {
        get
        {
            for (IOperation? current = Member; current is not null; current = current.Parent)
            {
                if (current is INameOfOperation) return true;
            }
            return false;
        }
    }

    protected bool IsConditionalBinding(SyntaxNode node) => node switch
    {
        MemberBindingExpressionSyntax => true,
        MemberAccessExpressionSyntax access => IsConditionalBinding(access.Expression),
        _ => false,
    };

    //TODO: Code Smell -- Naming [MEDIUM]: ConditionalOf returns the enclosing conditional access (an ancestor walk), so the name hides the behavior; rename to EnclosingConditionalAccess. Also Repeated Discriminator [HIGH]: `IConditionalAccessOperation` type is read in For (MemberAccess.cs:21), here, and CallSite.Unwrap (CallSite.cs:86). LOC estimate: ~6.
    /// <summary>The conditional access operation enclosing <paramref name="owner"/>'s expression.</summary>
    protected IConditionalAccessOperation ConditionalOf(IOperation owner)
    {
        IOperation current = owner;
        while (current is not IConditionalAccessOperation)
        {
            current = current.Parent ?? throw new InvalidOperationException("Conditional access instance outside a conditional access.");
        }
        return (IConditionalAccessOperation)current;
    }

    //TODO: Code Smell -- Feature Envy [triage T-10, won't-fix]: the member arm reads Roslyn MemberAccessExpressionSyntax.Expression and .Name twice; the owner is a Roslyn type. See Docs/_Current/encapsulate-triage.md.
    //TODO: Code Smell -- Long Method [MEDIUM]: NormalizedTextOf spans 11 lines (102-112) and carries a parenthesis-unwrap and a nested switch; split the switch arms into helpers. LOC estimate: ~6.
    // NormalizedTextOf and TokenTextOf stay here on purpose (plan P6-c): Roslyn has no public parenthesis-walking
    // API, a static syntax utility class is banned by the audit's static rule, and MemberAccess is their only Data-layer caller.
    protected string NormalizedTextOf(SyntaxNode node)
    {
        SyntaxNode unwrapped = UnwrapParentheses(node);
        return unwrapped switch
        {
            PostfixUnaryExpressionSyntax { RawKind: (int)SyntaxKind.SuppressNullableWarningExpression } forgiven => NormalizedTextOf(forgiven.Operand),
            MemberAccessExpressionSyntax { Expression: ThisExpressionSyntax } ownMember => TokenTextOf(ownMember.Name),
            MemberAccessExpressionSyntax member => $"{NormalizedTextOf(member.Expression)}.{TokenTextOf(member.Name)}",
            _ => TokenTextOf(unwrapped),
        };
    }

    /// <summary>The expression inside the outermost chain of parentheses, or the node itself.</summary>
    private SyntaxNode UnwrapParentheses(SyntaxNode node)
    {
        SyntaxNode current = node;
        while (current is ParenthesizedExpressionSyntax parenthesized)
        {
            current = parenthesized.Expression;
        }
        return current;
    }

    private string TokenTextOf(SyntaxNode node) => string.Concat(node.DescendantTokens().Select(token => token.Text));
}
