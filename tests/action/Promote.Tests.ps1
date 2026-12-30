#Requires -Version 7.0
# Move-ActionMajorTag.ps1 against a local bare repository standing in for origin, and a stub gh on PATH.
# Never touches a real remote or the GitHub API.

BeforeAll {
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Move = Join-Path $script:Repo 'scripts/encapsulate-action/Move-ActionMajorTag.ps1'
    $script:StubDir = Join-Path $TestDrive 'stub-bin'
    $script:GhDir = Join-Path $TestDrive 'gh-state'
    New-Item -ItemType Directory -Force -Path $script:StubDir, $script:GhDir | Out-Null

    # Stub gh: `gh release view <tag> --json ...` prints <tag>.json, or fails when <tag>.fail exists or no file exists.
    $ghStub = @'
#!/bin/sh
tag="$3"
if [ -f "$STUB_GH_DIR/$tag.fail" ]; then echo "gh: failure" >&2; exit 1; fi
if [ -f "$STUB_GH_DIR/$tag.json" ]; then cat "$STUB_GH_DIR/$tag.json"; exit 0; fi
echo "release not found" >&2
exit 1
'@
    $ghPath = Join-Path $script:StubDir 'gh'
    Set-Content -LiteralPath $ghPath -Value $ghStub -NoNewline -Encoding utf8NoBOM
    & /bin/chmod +x $ghPath
    $script:OriginalPath = $env:PATH
    $env:PATH = "$script:StubDir$([IO.Path]::PathSeparator)$env:PATH"
    $env:STUB_GH_DIR = $script:GhDir

    function Invoke-Git {
        param([Parameter(ValueFromRemainingArguments)] [string[]] $GitArgs)
        $output = & git -C $script:Work -c user.name=test -c user.email=test@example.test @GitArgs
        if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed" }
        $output
    }

    function Add-Commit([string] $Message) {
        Add-Content -LiteralPath (Join-Path $script:Work 'history.txt') -Value $Message
        Invoke-Git add -A | Out-Null
        Invoke-Git commit -q -m $Message | Out-Null
        (Invoke-Git rev-parse HEAD).Trim()
    }

    function Publish {
        Invoke-Git push -q origin HEAD:refs/heads/main --tags | Out-Null
    }

    function New-Scenario {
        $id = [guid]::NewGuid().ToString('N').Substring(0, 8)
        $script:Bare = Join-Path $TestDrive "origin-$id.git"
        $script:Work = Join-Path $TestDrive "work-$id"
        $script:Summary = Join-Path $TestDrive "summary-$id.md"
        $script:GhDir = Join-Path $TestDrive "gh-$id"
        New-Item -ItemType Directory -Force -Path $script:GhDir | Out-Null
        $env:STUB_GH_DIR = $script:GhDir
        & git init -q --bare -b main $script:Bare
        & git init -q -b main $script:Work
        Invoke-Git remote add origin $script:Bare | Out-Null
        Add-Commit 'base' | Out-Null
        Publish
    }

    # A stable action tag with a published, non-prerelease, non-draft GitHub release.
    function New-ActionTag([string] $Name, [string] $Commit) {
        Invoke-Git tag $Name $Commit | Out-Null
        Set-Release -Tag $Name -Draft $false -Prerelease $false
    }

    function Set-Release([string] $Tag, [bool] $Draft, [bool] $Prerelease) {
        $json = '{"isDraft":' + $Draft.ToString().ToLower() + ',"isPrerelease":' + $Prerelease.ToString().ToLower() + '}'
        Set-Content -LiteralPath (Join-Path $script:GhDir "$Tag.json") -Value $json -NoNewline -Encoding utf8NoBOM
    }

    function Set-MajorTag([string] $Commit) {
        Invoke-Git tag -f v1 $Commit | Out-Null
        Invoke-Git push -q -f origin refs/tags/v1:refs/tags/v1 | Out-Null
    }

    function Get-RemoteMajor {
        $sha = & git -C $script:Bare rev-parse -q --verify 'refs/tags/v1^{commit}' 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        ($sha | Select-Object -First 1).Trim()
    }

    function Get-CommitOf([string] $Name) {
        (Invoke-Git rev-parse "$Name^{commit}").Trim()
    }

    function Invoke-Move([string] $Target, [string] $VerifiedSha) {
        $env:GITHUB_STEP_SUMMARY = $script:Summary
        $output = & pwsh -NoProfile -File $script:Move -TargetTag $Target -VerifiedSha $VerifiedSha -RepoPath $script:Work -Remote origin 2>&1
        [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output | Out-String) }
    }

    # Target at the commit the tag names, as a workflow would pass it.
    function Invoke-MoveFor([string] $Target) {
        Invoke-Move -Target $Target -VerifiedSha (Get-CommitOf $Target)
    }

    # Installs a pre-receive hook on the bare origin that rejects the first $Reject pushes.
    # With $RaceSha, the first rejection also moves v1 there, as a competing release would.
    function Set-RejectingHook([int] $Reject, [string] $RaceSha = '') {
        $hook = Join-Path $script:Bare 'hooks/pre-receive'
        $count = Join-Path $script:Bare 'pushes.count'
        # Git forbids ref updates inside the push quarantine, so the hook clears the quarantine variables for the update.
        $race = if ($RaceSha) { "env -u GIT_QUARANTINE_PATH -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES git update-ref refs/tags/v1 $RaceSha" } else { ':' }
        $body = @"
#!/bin/sh
cat > /dev/null
n=0
[ -f "$count" ] && n=`$(cat "$count")
n=`$((n + 1))
echo `$n > "$count"
if [ `$n -le $Reject ]; then $race; echo "rejected by test hook" >&2; exit 1; fi
exit 0
"@
        Set-Content -LiteralPath $hook -Value $body -NoNewline -Encoding utf8NoBOM
        & /bin/chmod +x $hook
    }

    function Get-PushCount {
        $count = Join-Path $script:Bare 'pushes.count'
        if (-not (Test-Path -LiteralPath $count)) { return 0 }
        [int] (Get-Content -LiteralPath $count -Raw).Trim()
    }

    function Start-Side([string] $From) {
        Invoke-Git checkout -q -b side $From | Out-Null
        $commit = Add-Commit 'side'
        Invoke-Git checkout -q main | Out-Null
        $commit
    }
}

AfterAll {
    $env:PATH = $script:OriginalPath
}

# Case tables live at file scope because -ForEach needs them at discovery time.
# Expect: moved (exit 0, v1 at target), unchanged (exit 0, v1 as before), refused (non-zero, v1 as before).
$script:PromotionCases = @(
    @{ Name = 'creates v1 when none exists'; Expect = 'moved'
       Setup = { $c = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c; Publish }
       Target = 'action-v1.0.0' }
    @{ Name = 'moves v1 to a higher patch'; Expect = 'moved'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-MajorTag $c1
                 $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.0.1' $c2; Publish }
       Target = 'action-v1.0.1' }
    @{ Name = 'compares numerically: 1.10.0 moves over 1.9.0'; Expect = 'moved'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.9.0' $c1; Publish; Set-MajorTag $c1
                 $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.10.0' $c2; Publish }
       Target = 'action-v1.10.0' }
    @{ Name = 'same version on the same commit is a no-op'; Expect = 'unchanged'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-MajorTag $c1 }
       Target = 'action-v1.0.0' }
    @{ Name = 'a second tag on the same commit is a no-op'; Expect = 'unchanged'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; New-ActionTag 'action-v1.0.1' $c1; Publish; Set-MajorTag $c1 }
       Target = 'action-v1.0.1' }
    @{ Name = 'a lower version is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1
                 $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.1.0' $c2; Publish; Set-MajorTag $c2 }
       Target = 'action-v1.0.0' }
    @{ Name = 'v1 on a commit with no stable action tag is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish
                 $c2 = Add-Commit 'untagged'; Set-MajorTag $c2
                 $c3 = Add-Commit 'three'; New-ActionTag 'action-v1.1.0' $c3; Publish }
       Target = 'action-v1.1.0' }
    @{ Name = 'v1 whose tag has no GitHub release is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; Invoke-Git tag action-v1.0.0 $c1 | Out-Null; Publish; Set-MajorTag $c1
                 $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.1.0' $c2; Publish }
       Target = 'action-v1.1.0' }
    @{ Name = 'an annotated v1 is moved'; Expect = 'moved'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish
                 Invoke-Git tag -f -a v1 -m 'major' $c1 | Out-Null; Invoke-Git push -q -f origin refs/tags/v1:refs/tags/v1 | Out-Null
                 $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.0.1' $c2; Publish }
       Target = 'action-v1.0.1' }
    @{ Name = 'a prerelease target is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-Release -Tag 'action-v1.0.0' -Draft $false -Prerelease $true }
       Target = 'action-v1.0.0' }
    @{ Name = 'a draft target is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-Release -Tag 'action-v1.0.0' -Draft $true -Prerelease $false }
       Target = 'action-v1.0.0' }
    @{ Name = 'a target without a GitHub release is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; Invoke-Git tag action-v1.0.0 $c1 | Out-Null; Publish }
       Target = 'action-v1.0.0' }
    @{ Name = 'a failing gh call is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; New-Item -ItemType File -Force -Path (Join-Path $script:GhDir 'action-v1.0.0.fail') | Out-Null }
       Target = 'action-v1.0.0' }
    @{ Name = 'a target that no longer resolves to the verified commit is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.0.1' $c2; Publish }
       Target = 'action-v1.0.0'; VerifiedOverride = 'action-v1.0.1' }
    @{ Name = 'a prerelease-suffixed tag is not a valid target'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0-rc.1' $c1; Publish }
       Target = 'action-v1.0.0-rc.1' }
    @{ Name = 'action-v2.0.0 is not a valid target'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v2.0.0' $c1; Publish }
       Target = 'action-v2.0.0' }
    @{ Name = 'a CLI tag is not a valid target'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'v1.0.1' $c1; Publish }
       Target = 'v1.0.1' }
    @{ Name = 'a wrongly cased target is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish }
       Target = 'Action-v1.0.0'; VerifiedOverride = 'action-v1.0.0' }
    @{ Name = 'a target tag missing on origin is refused'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; Set-Release -Tag 'action-v1.0.0' -Draft $false -Prerelease $false; Publish }
       Target = 'action-v1.0.0'; VerifiedOverride = 'HEAD' }
    @{ Name = 'action-v1.0 is not a valid target'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0' $c1; Publish }
       Target = 'action-v1.0' }
    @{ Name = 'action-v1.01.0 is not a valid target'; Expect = 'refused'
       Setup = { $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.01.0' $c1; Publish }
       Target = 'action-v1.01.0' }
)

Describe 'Move-ActionMajorTag.ps1 promotion' -Skip:$IsWindows {

    It '<Name>' -ForEach $script:PromotionCases {
        New-Scenario
        & $Setup
        $before = Get-RemoteMajor
        $verified = if ($VerifiedOverride) { Get-CommitOf $VerifiedOverride } else { Get-CommitOf $Target }
        $result = Invoke-Move -Target $Target -VerifiedSha $verified
        $after = Get-RemoteMajor
        switch ($Expect) {
            'moved' { $result.ExitCode | Should -Be 0 -Because $result.Output; $after | Should -Be (Get-CommitOf $Target) }
            'unchanged' { $result.ExitCode | Should -Be 0 -Because $result.Output; $after | Should -Be $before }
            'refused' { $result.ExitCode | Should -Not -Be 0 -Because $result.Output; $after | Should -Be $before }
        }
    }

    It 'creates v1 as a ref that a rerun treats as already promoted' {
        New-Scenario
        $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish
        (Invoke-MoveFor -Target 'action-v1.0.0').ExitCode | Should -Be 0
        $again = Invoke-MoveFor -Target 'action-v1.0.0'
        $again.ExitCode | Should -Be 0 -Because $again.Output
        Get-RemoteMajor | Should -Be $c1
    }

    It 'retries once after a rejected push, re-reading origin first' {
        New-Scenario
        $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish
        Set-RejectingHook -Reject 1
        $result = Invoke-MoveFor -Target 'action-v1.0.0'
        $result.ExitCode | Should -Be 0 -Because $result.Output
        Get-RemoteMajor | Should -Be $c1
        Get-PushCount | Should -Be 2
    }

    It 'refuses after two rejected pushes and leaves v1 unchanged' {
        New-Scenario
        $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish
        Set-RejectingHook -Reject 2
        $result = Invoke-MoveFor -Target 'action-v1.0.0'
        $result.ExitCode | Should -Not -Be 0 -Because $result.Output
        Get-RemoteMajor | Should -BeNullOrEmpty
        Get-PushCount | Should -Be 2
    }

    It 'refuses when a competing newer v1 appears between attempts' {
        New-Scenario
        $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-MajorTag $c1
        $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.1.0' $c2
        $c3 = Add-Commit 'three'; New-ActionTag 'action-v1.2.0' $c3; Publish
        Set-RejectingHook -Reject 1 -RaceSha $c3
        $result = Invoke-Move -Target 'action-v1.1.0' -VerifiedSha $c2
        $result.ExitCode | Should -Not -Be 0 -Because $result.Output
        Get-RemoteMajor | Should -Be $c3
    }

    It 'records the old and new SHA in the job summary' {
        New-Scenario
        $c1 = Add-Commit 'one'; New-ActionTag 'action-v1.0.0' $c1; Publish; Set-MajorTag $c1
        $c2 = Add-Commit 'two'; New-ActionTag 'action-v1.0.1' $c2; Publish
        $result = Invoke-MoveFor -Target 'action-v1.0.1'
        $result.ExitCode | Should -Be 0 -Because $result.Output
        $summary = Get-Content -LiteralPath $script:Summary -Raw
        $summary | Should -Match $c1
        $summary | Should -Match $c2
    }
}
