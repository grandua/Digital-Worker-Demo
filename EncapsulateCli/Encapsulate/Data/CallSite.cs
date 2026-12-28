using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using Microsoft.CodeAnalysis.Operations;
using Microsoft.CodeAnalysis.Text;

using Encapsulate.Domain;

namespace Encapsulate.Data;

/// <summary>
/// The separate syntactic arguments of one invocation, object creation or constructor initializer.
/// Each argument contributes its outermost member access; reduced extension receivers, default values
/// and implicit arguments are not separate arguments.
/// </summary>
public sealed class CallSite(IEnumerable<IArgumentOperation> arguments)
{
    public IReadOnlyList<SmellFinding> CollectFindings(string path) => CountedArguments()
        .GroupBy(counted => counted.Access.ReceiverKey)
        .Where(group => group.Count() >= Receiver.RepetitionThreshold)
        .Select(group => ToFinding(group, path))
        .ToList();

    private IEnumerable<Counted> CountedArguments() => arguments
        .Where(IsSeparateArgument)
        .SelectMany(ValuesOf)
        .Select(value => new Counted(this, Unwrap(value), value))
        .Where(counted => counted.Access.IsCountableNonTuple);

    //TODO: Code Smell -- Feature Envy [HIGH, triage T-1, won't-fix]: ToFinding reads Counted.Start (Roslyn LinePosition struct) twice; the owner type is a Roslyn struct that Data cannot extend. See Docs/_Current/encapsulate-triage.md.
    private SmellFinding ToFinding(IGrouping<string, Counted> group, string path)
    {
        Counted first = group.MinBy(counted => counted.Start)!;
        return SmellFinding.At(path, (first.Start.Line, first.Start.Character), SmellKind.PrimitiveObsession);
    }

    private bool IsSeparateArgument(IArgumentOperation argument) =>
        IsExplicitArgument(argument) && AppearsInSource(argument);

    /// <summary>Whether the argument carries an explicitly written value rather than a filled-in default.</summary>
    private bool IsExplicitArgument(IArgumentOperation argument) =>
        argument.ArgumentKind is not ArgumentKind.DefaultValue;

    //TODO: Code Smell -- Feature Envy [triage T-2, won't-fix]: AppearsInSource reads IArgumentOperation (Roslyn) twice; the owner is a Roslyn interface Data cannot extend. See Docs/_Current/encapsulate-triage.md.
    /// <summary>Whether the argument appears in source as a separate written argument (expanded params, explicit, or written syntax).</summary>
    private bool AppearsInSource(IArgumentOperation argument) =>
        IsExpandedParams(argument) || !argument.IsImplicit || IsWrittenArgument(argument.Syntax);

    private bool IsExpandedParams(IArgumentOperation argument) =>
        argument.ArgumentKind is ArgumentKind.ParamArray or ArgumentKind.ParamCollection;

    private bool IsWrittenArgument(SyntaxNode syntax) =>
        IsWrittenOrAncestorArgument(OutermostParenthesisOrSelf(syntax));

    //TODO: Code Smell -- Naming [MEDIUM]: IsWrittenOrAncestorArgument checks "outermost is ArgumentSyntax or its parent is ArgumentSyntax"; the name does not say so. Rename (e.g. IsDirectArgumentNode). LOC estimate: ~3.
    /// <summary>Whether the outermost node is itself an argument or sits directly inside one.</summary>
    private bool IsWrittenOrAncestorArgument(SyntaxNode outermost) =>
        outermost is ArgumentSyntax || outermost.Parent is ArgumentSyntax;

    //TODO: Code Smell -- Feature Envy [triage T-3, won't-fix]: OutermostParenthesisOrSelf walks SyntaxNode.Parent (Roslyn type). Parenthesis peeling is duplicated with MemberAccess.NormalizedTextOf; a shared SyntaxNode helper would be static, which the rules forbid. See Docs/_Current/encapsulate-triage.md.
    //TODO: Code Smell -- Duplicate Code [MEDIUM, 2 occurrences]: OutermostParenthesisOrSelf repeats the parenthesis-peeling loop of MemberAccess.UnwrapParentheses (MemberAccess.cs:115); and it never reads `this` (Feature Envy on SyntaxNode), so it belongs in one shared SyntaxNode extension. LOC estimate: ~8.
    /// <summary>The outermost parenthesis around <paramref name="node"/>, or the node itself when it has none.</summary>
    private SyntaxNode OutermostParenthesisOrSelf(SyntaxNode node)
    {
        SyntaxNode current = node;
        while (current.Parent is ParenthesizedExpressionSyntax)
        {
            current = current.Parent;
        }
        return current;
    }

    //TODO: Code Smell -- Feature Envy [triage T-4, won't-fix]: ValuesOf reads IArgumentOperation.Value (Roslyn) twice; the owner is a Roslyn interface. See Docs/_Current/encapsulate-triage.md.
    private IEnumerable<IOperation> ValuesOf(IArgumentOperation argument) =>
        IsExpandedParams(argument)
            ? ExpandedElementsOf(Unwrap(argument.Value))
            : [argument.Value];

    private IEnumerable<IOperation> ExpandedElementsOf(IOperation value) => value switch
    {
        IArrayCreationOperation { Initializer: not null } array => array.Initializer!.ElementValues,
        ICollectionExpressionOperation collection => collection.Elements,
        _ => [value],
    };

    //TODO: Code Smell -- Duplicate Switch [HIGH]: the IConditionalAccessOperation type test is read here (line 86) and in MemberAccess.For and MemberAccess.ConditionalOf (3 methods); the sites choose different outcomes. Keep under review: record in the plan table. LOC estimate: not estimated.
    //TODO: Code Smell -- Comment Clarity [LOW]: the comment cites "plan P6-c / M-3 decision" for the Unwrap switch; state why one switch is kept. LOC estimate: ~2.
    // Unwrap stays a single 4-arm switch on purpose (plan P6-c / M-3 decision): it is the one operation-level
    // wrapper-peeling point (P2-b kept it as such — Roslyn has no public equivalent), its arms are disjoint wrap
    // kinds, and further extraction would only relocate the same three branches.
    private IOperation Unwrap(IOperation value) => value switch
    {
        IConversionOperation conversion => Unwrap(conversion.Operand),
        IParenthesizedOperation parenthesized => Unwrap(parenthesized.Operand),
        IConditionalAccessOperation { WhenNotNull: not null } conditional => Unwrap(conditional.WhenNotNull),
        _ => value,
    };

    /// <summary>
    /// One countable argument: the unwrapped member classifies the receiver, while the position
    /// reports at the start of the original argument value (plan R15), before casts and parentheses.
    /// </summary>
    private sealed class Counted(CallSite site, IOperation member, IOperation value)
    {
        public MemberAccess Access { get; } = MemberAccess.For(member);

        private readonly CallSite owner = site;

        //TODO: Code Smell -- Feature Envy [HIGH]: Counted.Start and Origin reach into the syntax tree (Origin calls owner.OutermostParenthesisOrSelf; Start chains GetLocation().GetLineSpan().StartLinePosition). Also Message Chain [MEDIUM] (3 dots, same as MemberAccess.cs:51). LOC estimate: ~6.
        public LinePosition Start => Origin.GetLocation().GetLineSpan().StartLinePosition;

        private SyntaxNode Origin => owner.OutermostParenthesisOrSelf(value.Syntax);
    }
}
