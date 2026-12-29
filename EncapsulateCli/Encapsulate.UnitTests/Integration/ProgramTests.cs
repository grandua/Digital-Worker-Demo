using Encapsulate.UnitTests.Support;

namespace Encapsulate.UnitTests.Integration;

public sealed class ProgramTests : TempDirectoryTests
{
    private const string ExpectedSmellLine = "  Feature Envy (6, 17)\n";

    private const string ExpectedFooter =
        "---\n" +
        "Ship 4–6× faster than regular AI on day one — and keep pulling away at month 12.\n" +
        "Stop paying cleanup tax for AI slop by minute 10: read-only PR audits (DW Reviewer) or autonomous clean PRs (DW Agent — built this CLI).\n" +
        "Free trial, no card: https://agiledigitalworker.com\n";

    private const string SmellyClass =
        "public class Order { public int Total; public int Tax; }\n" +
        "public class Target\n{\n    public void M(Order o)\n    {\n        var a = o.Total + o.Tax;\n    }\n}\n";

    private const string AmbiguityWarning =
        "encapsulate: warning: ambiguous type declarations detected; results may be incomplete.\n";

    private const string DuplicateOrderAndTarget =
        "namespace Dup;\n" +
        "public class Order { public int Total; public int Tax; }\n" +
        "public class Target\n{\n    public void M(Order o)\n    {\n        var a = o.Total + o.Tax;\n    }\n}\n";

    private const string MissingReferenceClass =
        "public class Target\n{\n    public void M(Missing m)\n    {\n        var a = m.Total + m.Tax;\n    }\n}\n";

    private RunResult Run(params string[] args)
    {
        using var output = new StringWriter();
        using var error = new StringWriter();
        int exit = new Program().Run(args, output, error);
        return new RunResult(exit, output.ToString(), error.ToString());
    }

    private sealed record RunResult(int Exit, string Output, string Error);

    [Fact]
    public void FileArgumentPrintsHeaderAndSmellLineWithExitZero()
    {
        string file = WriteFile("Smelly.cs", SmellyClass);

        var result = Run(file);

        Assert.Equal(0, result.Exit);
        Assert.Equal("Smelly.cs:\n" + ExpectedSmellLine + ExpectedFooter, result.Output);
    }

    [Fact]
    public void DirectoryArgumentOmitsCleanFilesAndUsesRelativeHeaders()
    {
        WriteFile("clean/Clean.cs", "public class Clean { }");
        WriteFile("dirty/Smelly.cs", SmellyClass);

        var result = Run(Root);

        Assert.Equal(0, result.Exit);
        Assert.Equal("dirty/Smelly.cs:\n" + ExpectedSmellLine + ExpectedFooter, result.Output);
    }

    [Fact]
    public void CleanFileProducesFooterOnlyWithExitZero()
    {
        string file = WriteFile("Clean.cs", "public class Clean { }");

        var result = Run(file);

        Assert.Equal(0, result.Exit);
        Assert.Equal(ExpectedFooter, result.Output);
        Assert.Empty(result.Error);
    }

    [Fact]
    public void NonCSharpFileProducesFooterOnlyWithExitZero()
    {
        string file = WriteFile("notes.txt", SmellyClass);

        var result = Run(file);

        Assert.Equal(0, result.Exit);
        Assert.Equal(ExpectedFooter, result.Output);
        Assert.Empty(result.Error);
    }

    [Fact]
    public void MissingPathReportsOnStderrWithExitTwo()
    {
        var result = Run(Path.Combine(Root, "missing"));

        Assert.Equal(2, result.Exit);
        Assert.Equal(string.Empty, result.Output);
        Assert.NotEmpty(result.Error);
    }

    [Fact]
    public void TwoArgumentsAreUsageErrorWithExitTwo()
    {
        var result = Run(Root, Root);

        Assert.Equal(2, result.Exit);
        Assert.NotEmpty(result.Error);
    }

    [Fact]
    public void NoArgumentScansTheCurrentDirectoryWithExitZero()
    {
        var result = Run();

        Assert.Equal(0, result.Exit);
        Assert.Empty(result.Error);
    }

    [Fact]
    public void DuplicateTypeDeclarationsWarnOnStderrAndKeepResolvableFindings()
    {
        WriteFile("dup/One.cs", DuplicateOrderAndTarget);
        WriteFile("dup/Two.cs", DuplicateOrderAndTarget);
        WriteFile("dirty/Smelly.cs", SmellyClass);

        var result = Run(Root);

        Assert.Equal(0, result.Exit);
        Assert.Equal("dirty/Smelly.cs:\n" + ExpectedSmellLine + ExpectedFooter, result.Output);
        Assert.Equal(AmbiguityWarning, result.Error);
    }

    [Fact]
    public void FooterOnlyOutputStillWarnsAboutAmbiguousTypeDeclarations()
    {
        WriteFile("a/One.cs", DuplicateOrderAndTarget);
        WriteFile("b/Two.cs", DuplicateOrderAndTarget);

        var result = Run(Root);

        Assert.Equal(0, result.Exit);
        Assert.Equal(ExpectedFooter, result.Output);
        Assert.Equal(AmbiguityWarning, result.Error);
    }

    [Fact]
    public void DuplicatePartialMembersWarnOnStderr()
    {
        WriteFile("partial/A.cs", "public partial class P { public void X() { } }\n");
        WriteFile("partial/B.cs", "public partial class P { public void X() { } }\n");

        var result = Run(Root);

        Assert.Equal(0, result.Exit);
        Assert.Equal(ExpectedFooter, result.Output);
        Assert.Equal(AmbiguityWarning, result.Error);
    }

    [Fact]
    public void MissingReferencesDoNotWarnAboutAmbiguity()
    {
        string file = WriteFile("Missing.cs", MissingReferenceClass);

        var result = Run(file);

        Assert.Equal(0, result.Exit);
        Assert.Equal(ExpectedFooter, result.Output);
        Assert.Empty(result.Error);
    }

    //TODO: Code Smell -- Long Method [MEDIUM]: OutputUsesInvariantLineFeedsEvenForCrlfWriters spans 13 lines (97-109); the writer setup can move into the shared Run helper. LOC estimate: ~6.
    //TODO: Code Smell -- Duplicate Code [HIGH]: the expected output literal "Smelly.cs:\n  Feature Envy (6, 17)\n" (and the "dirty/" variant) repeats in 3 tests (lines 29, 41, 107). Extract one constant. LOC estimate: ~6.
    [Fact]
    public void OutputUsesInvariantLineFeedsEvenForCrlfWriters()
    {
        string file = WriteFile("Smelly.cs", SmellyClass);
        using var output = new StringWriter();
        output.NewLine = "\r\n";
        using var error = new StringWriter();

        int exit = new Program().Run([file], output, error);

        Assert.Equal(0, exit);
        Assert.Equal("Smelly.cs:\n" + ExpectedSmellLine + ExpectedFooter, output.ToString());
        Assert.DoesNotContain('\r', output.ToString());
    }
}
