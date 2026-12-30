#Requires -Version 7.0
# Route step of publish-encapsulate.yml: the script is extracted from the workflow and run for each trigger.
# Release gating is checked statically against the workflow's needs, if and permissions.

BeforeAll {
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Publish = Join-Path $script:Repo '.github/workflows/publish-encapsulate.yml'
    $script:Lines = Get-Content -LiteralPath $script:Publish

    # The run block of the step named 'Classify the trigger', dedented by the block's 10-space indent.
    function Get-RouteScript {
        $start = [array]::FindIndex($script:Lines, [Predicate[string]] { param($l) $l -match 'name: Classify the trigger' })
        $run = [array]::FindIndex($script:Lines, $start, [Predicate[string]] { param($l) $l -match '^\s+run: \|\s*$' })
        $body = for ($i = $run + 1; $i -lt $script:Lines.Count -and $script:Lines[$i] -match '^ {10}|^\s*$'; $i++) {
            $script:Lines[$i] -replace '^ {10}', ''
        }
        $body -join "`n"
    }

    # Runs the extracted script with the given trigger and returns the routed kind.
    function Invoke-Route {
        param([string] $Event, [string] $Tag, [string] $Prerelease)
        $file = Join-Path $TestDrive ('route-' + [guid]::NewGuid().ToString('N') + '.ps1')
        Set-Content -LiteralPath $file -Value (Get-RouteScript) -Encoding utf8NoBOM
        $output = Join-Path $TestDrive ('out-' + [guid]::NewGuid().ToString('N'))
        $env:EVENT_NAME = $Event; $env:TAG_NAME = $Tag; $env:PRERELEASE = $Prerelease; $env:GITHUB_OUTPUT = $output
        try {
            pwsh -NoProfile -File $file | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "route script failed for '$Tag'" }
        } finally {
            Remove-Item Env:EVENT_NAME, Env:TAG_NAME, Env:PRERELEASE, Env:GITHUB_OUTPUT -ErrorAction SilentlyContinue
        }
        ((Get-Content -LiteralPath $output -Raw) -replace '^kind=', '').Trim()
    }

}

Describe 'publish-encapsulate.yml route step' -Skip:$IsWindows {

    It 'routes <Name> to <Expected>' -ForEach @(
        @{ Name = 'a workflow_dispatch'; Event = 'workflow_dispatch'; Tag = ''; Prerelease = ''; Expected = 'cli' }
        @{ Name = 'CLI tag v1.0.1'; Event = 'release'; Tag = 'v1.0.1'; Prerelease = 'false'; Expected = 'cli' }
        @{ Name = 'action-v1.0.0'; Event = 'release'; Tag = 'action-v1.0.0'; Prerelease = 'false'; Expected = 'action' }
        @{ Name = 'action-v1.10.0'; Event = 'release'; Tag = 'action-v1.10.0'; Prerelease = 'false'; Expected = 'action' }
        @{ Name = 'a stable action tag marked prerelease'; Event = 'release'; Tag = 'action-v1.0.0'; Prerelease = 'true'; Expected = 'none' }
        @{ Name = 'a stable CLI tag marked prerelease'; Event = 'release'; Tag = 'v1.0.1'; Prerelease = 'true'; Expected = 'none' }
        @{ Name = 'v1 (no minor and patch)'; Event = 'release'; Tag = 'v1'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'v1.0 (no patch)'; Event = 'release'; Tag = 'v1.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'v01.0.0 (leading zero)'; Event = 'release'; Tag = 'v01.0.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'v1.0.0-rc.1'; Event = 'release'; Tag = 'v1.0.0-rc.1'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'action-v1.0 (no patch)'; Event = 'release'; Tag = 'action-v1.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'action-v1.01.0 (leading zero)'; Event = 'release'; Tag = 'action-v1.01.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'action-v2.0.0'; Event = 'release'; Tag = 'action-v2.0.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'action-v1.0.0-rc.1'; Event = 'release'; Tag = 'action-v1.0.0-rc.1'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'foo'; Event = 'release'; Tag = 'foo'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'xv1.0.0'; Event = 'release'; Tag = 'xv1.0.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'V1.0.0 (upper case)'; Event = 'release'; Tag = 'V1.0.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'Action-v1.0.0 (wrong case)'; Event = 'release'; Tag = 'Action-v1.0.0'; Prerelease = 'false'; Expected = 'none' }
        @{ Name = 'a tag with non-ASCII digits'; Event = 'release'; Tag = "v$([char] 0x0661).0.0"; Prerelease = 'false'; Expected = 'none' }
    ) {
        Invoke-Route -Event $Event -Tag $Tag -Prerelease $Prerelease | Should -Be $Expected
    }
}

Describe 'publish-encapsulate.yml release gating' {

    BeforeAll {
        $script:Text = Get-Content -LiteralPath $script:Publish -Raw
        # Top-level job blocks, keyed by job id.
        $script:Jobs = @{}
        $inJobs = $false; $current = $null
        foreach ($line in $script:Lines) {
            if ($line -match '^jobs:\s*$') { $inJobs = $true; continue }
            if (-not $inJobs) { continue }
            if ($line -match '^  ([a-z-]+):\s*$') { $current = $Matches[1]; $script:Jobs[$current] = [System.Collections.Generic.List[string]]::new(); continue }
            if ($current) { $script:Jobs[$current].Add($line) }
        }
        function Get-JobText([string] $Id) { $script:Jobs[$Id] -join "`n" }
    }

    It 'publishes to NuGet only for the cli route' {
        Get-JobText 'publish' | Should -Match "needs:\s*route\s*\n\s+if:\s*needs\.route\.outputs\.kind == 'cli'"
    }

    It 'verifies the action only for the action route, at the release commit' {
        $text = Get-JobText 'verify-action'
        $text | Should -Match "if:\s*needs\.route\.outputs\.kind == 'action'"
        $text | Should -Match 'ref:\s*\$\{\{ github\.sha \}\}'
    }

    It 'promotes only after the verification job succeeds' {
        Get-JobText 'promote' | Should -Match 'needs:\s*verify-action'
    }

    It 'grants contents write to the promotion job only' {
        $writers = @($script:Jobs.Keys | Where-Object { (Get-JobText $_) -match 'contents:\s*write' })
        $writers | Should -Be @('promote')
    }

    It 'serialises promotions without cancelling a waiting one' {
        $text = Get-JobText 'promote'
        $text | Should -Match 'group:\s*action-v1'
        $text | Should -Match 'cancel-in-progress:\s*false'
    }

    It 'keeps the NuGet publish permissions unchanged' {
        Get-JobText 'publish' | Should -Match 'id-token:\s*write'
    }
}
