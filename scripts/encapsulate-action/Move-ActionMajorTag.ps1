#Requires -Version 7.0
<#
.SYNOPSIS
    The only writer of the action major tag v1: moves it to a verified, published action-v1.MINOR.PATCH tag.
.DESCRIPTION
    Each attempt re-reads origin. The target must still resolve to VerifiedSha and have a published, stable
    GitHub release. v1 is created when absent, left alone when it already names VerifiedSha, and otherwise
    moved only to a numerically higher version than the highest published stable action tag it names. The push
    uses --force-with-lease with the object read from origin. After a failed push the ref is read again and the
    decision is repeated, at most twice in total. A refused move throws. Rollback is manual; see README.md.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $TargetTag,

    [Parameter(Mandatory)]
    [string] $VerifiedSha,

    [string] $RepoPath = '.',

    [string] $Remote = 'origin'
)

$ErrorActionPreference = 'Stop'

$script:Repo = (Resolve-Path -LiteralPath $RepoPath).Path
$script:MajorName = 'v1'
$script:StablePattern = '^action-v1\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
$script:Attempts = 2

function Invoke-Git {
    param([string[]] $GitArgs)
    $output = & git -C $script:Repo @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $LASTEXITCODE" }
    $output
}

# The object and peeled commit of a tag on origin, or $null when the tag is absent. Peeled lines need --tags, not a pattern.
function Get-RemoteTag {
    param([string] $Name)
    $lines = @(Invoke-Git @('ls-remote', '--tags', $Remote))
    $escaped = [regex]::Escape($Name)
    $object = $lines | Where-Object { $_ -cmatch "\srefs/tags/$escaped$" } | Select-Object -First 1
    if (-not $object) { return $null }
    $peeled = $lines | Where-Object { $_ -cmatch "\srefs/tags/$escaped\^\{\}$" } | Select-Object -First 1
    $objectSha = ($object -split '\s+')[0]
    $commit = if ($peeled) { ($peeled -split '\s+')[0] } else { $objectSha }
    [pscustomobject]@{ Name = $Name; Object = $objectSha; Commit = $commit }
}

function Sync-Remote {
    Invoke-Git @('fetch', '--tags', '--force', '--quiet', $Remote) | Out-Null
}

# True when a GitHub release for the tag is published: not a draft and not a prerelease. Throws when gh fails.
function Test-PublishedStableRelease {
    param([string] $Tag)
    $json = & gh release view $Tag --json isDraft,isPrerelease
    if ($LASTEXITCODE -ne 0) { throw "gh could not read the release for $Tag (exit $LASTEXITCODE)" }
    $state = $json | ConvertFrom-Json
    -not $state.isDraft -and -not $state.isPrerelease
}

function Get-StableVersion {
    param([string] $Name)
    if ($Name -cnotmatch $script:StablePattern) { throw "'$Name' is not a stable action-v1.MINOR.PATCH tag" }
    [version]::new(1, [int] $Matches[1], [int] $Matches[2])
}

# The published stable action-v1 tag with the highest version on the commit that v1 names; throws when there is none.
function Get-CurrentMajorVersion {
    param([string] $Commit)
    $candidates = foreach ($line in @(Invoke-Git @('for-each-ref', '--format=%(refname:short) %(objectname) %(*objectname)', 'refs/tags/action-v1.*'))) {
        $fields = $line -split '\s+'
        $tagCommit = if ($fields[2]) { $fields[2] } else { $fields[1] }
        if ($tagCommit -eq $Commit -and $fields[0] -cmatch $script:StablePattern) { $fields[0] }
    }
    $published = @($candidates | Where-Object { Test-PublishedStableRelease -Tag $_ })
    if ($published.Count -eq 0) { throw "v1 names no published stable action tag; refusing to move it" }
    $published | Sort-Object { Get-StableVersion $_ } -Descending | Select-Object -First 1
}

# Returns create, move or noop for the observed v1 (or $null). Throws when refused.
function Get-Decision {
    param([object] $Observed)
    if (-not $Observed) { return 'create' }
    if ($Observed.Commit -eq $VerifiedSha) { return 'noop' }
    $current = Get-CurrentMajorVersion -Commit $Observed.Commit
    if ((Get-StableVersion $TargetTag) -le (Get-StableVersion $current)) {
        throw "refused: $TargetTag is not higher than v1 ($current)"
    }
    'move'
}

function Assert-Target {
    $target = Get-RemoteTag -Name $TargetTag
    if (-not $target) { throw "refused: $TargetTag does not exist on $Remote" }
    if ($target.Commit -ne $VerifiedSha) { throw "refused: $TargetTag no longer resolves to $VerifiedSha" }
    if (-not (Test-PublishedStableRelease -Tag $TargetTag)) { throw "refused: the release for $TargetTag is a draft or a prerelease" }
}

function Write-Summary {
    param([string] $Old)
    if (-not $env:GITHUB_STEP_SUMMARY) { return }
    $oldText = if ($Old) { $Old } else { 'absent' }
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value "- v1: $oldText -> $VerifiedSha ($TargetTag)"
}

function Invoke-Promotion {
    Get-StableVersion $TargetTag | Out-Null
    for ($attempt = 1; $attempt -le $script:Attempts; $attempt++) {
        Sync-Remote
        Assert-Target
        $observed = Get-RemoteTag -Name $script:MajorName
        $verdict = Get-Decision -Observed $observed
        if ($verdict -eq 'noop') { Write-Output "v1 already at $VerifiedSha"; return }
        $lease = if ($observed) { $observed.Object } else { '' }
        & git -C $script:Repo push "--force-with-lease=refs/tags/v1:$lease" $Remote "${VerifiedSha}:refs/tags/v1" | Out-Host
        $after = Get-RemoteTag -Name $script:MajorName
        if ($after -and $after.Commit -eq $VerifiedSha) {
            Write-Summary -Old $observed.Commit
            Write-Output "v1 moved to $TargetTag ($VerifiedSha)"
            return
        }
        Write-Output "push not confirmed on attempt $attempt; re-reading origin"
    }
    throw "v1 was not moved to $TargetTag after $($script:Attempts) attempts"
}

Invoke-Promotion
exit 0
