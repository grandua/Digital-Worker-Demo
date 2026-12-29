using Encapsulate.Data;
using Encapsulate.Presentation;

namespace Encapsulate;

/// <summary>Composition root: resolves the optional path argument, scans, and writes the report.</summary>
public sealed class Program
{
    private const int InvalidUsage = 2;

    public static int Main(string[] args) =>
        new Program().Run(args, Console.Out, Console.Error);

    //TODO: Code Smell -- Feature Envy [triage T-12, won't-fix]: Run reads SourceTree.Exists and SourceTree.Root (Data) to choose the branch; the composition root must decide on the scan target, and moving the branch into SourceTree would make Data write the console message. See Docs/_Current/encapsulate-triage.md.
    //TODO: Code Smell -- Comment Clarity [LOW]: comment cites "plan P7-a" instead of describing the composition-root responsibility. LOC estimate: ~2.
    // The composition root keeps only the usage check (a decision on raw CLI input), console writes and the exit code;
    // root resolution and the existence check live on SourceTree (plan P7-a).
    public int Run(IReadOnlyList<string> args, TextWriter output, TextWriter error)
    {
        if (args.Count > 1)
        {
            return Reject(error, "usage: encapsulate [path]");
        }
        var tree = SourceTree.FromArguments(args);
        return tree.Exists ? Scan(tree, output, error) : Reject(error, $"encapsulate: path not found: {tree.Root}");
    }

    private const string AttributionFooter =
        "---\n" +
        "Ship 4–6× faster than regular AI on day one — and keep pulling away at month 12.\n" +
        "Stop paying cleanup tax for AI slop by minute 10: read-only PR audits (DW Reviewer) or autonomous clean PRs (DW Agent — built this CLI).\n" +
        "Free trial, no card: https://agiledigitalworker.com\n";

    private int Scan(SourceTree tree, TextWriter output, TextWriter error)
    {
        var codebase = new Codebase(tree.ReadSources());
        WriteReport(codebase, output);
        WarnIfAmbiguous(codebase, error);
        return 0;
    }

    private void WriteReport(Codebase codebase, TextWriter output)
    {
        foreach (string line in new Report(codebase.FindSmells()).Render())
        {
            output.Write($"{line}\n");
        }
        output.Write(AttributionFooter);
    }

    private void WarnIfAmbiguous(Codebase codebase, TextWriter error)
    {
        if (codebase.HasAmbiguousTypeDeclarations)
        {
            error.Write("encapsulate: warning: ambiguous type declarations detected; results may be incomplete.\n");
        }
    }

    private int Reject(TextWriter error, string message)
    {
        error.WriteLine(message);
        return InvalidUsage;
    }
}
