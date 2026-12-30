#Requires -Version 7.0
# Preflight for the root composite action: Marketplace metadata, one optional path input, pinned uses, pwsh shells, no inline inputs, README line.

BeforeAll {
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:ActionFile = Join-Path $script:Repo 'action.yml'
    $script:Readme = Join-Path $script:Repo 'README.md'
    # The only inputs block allowed: the whole section is one optional path input with an empty default, directly before runs.
    $script:OptionalPathInput = "(?m)^inputs:\r?\n  path:\r?\n    description: .+\r?\n    required: false\r?\n    default: ''\r?\nruns:"

    # Returns the list of preflight violations for the given action.yml and README text.
    function Get-PreflightViolations {
        param([string] $Action, [string] $ReadmeText)
        $problems = [System.Collections.Generic.List[string]]::new()
        if ($Action -notmatch '(?m)^name:\s*\S') { $problems.Add('missing name') }
        if ($Action -match '(?m)^description:\s*(.+?)\s*$') {
            $description = $Matches[1].Trim('"', "'")
            if ($description.Length -gt 125) { $problems.Add("description is $($description.Length) chars") }
        } else { $problems.Add('missing description') }
        if ($Action -notmatch '(?m)^\s+icon:\s*(search|shield|check-circle|code|alert-triangle|lock)\s*$') { $problems.Add('bad or missing branding icon') }
        if ($Action -notmatch '(?m)^\s+color:\s*(white|yellow|blue|green|orange|red|purple|gray-dark)\s*$') { $problems.Add('bad or missing branding color') }
        if ($Action -notmatch '(?m)^runs:\s*$' -or $Action -notmatch '(?m)^\s+using:\s*composite\s*$') { $problems.Add('not a composite action') }
        if ($Action -match '(?m)^inputs:' -and $Action -notmatch $script:OptionalPathInput) { $problems.Add('inputs other than an optional path input with default empty') }
        if ($Action -match '(?m)^\s+run:.*\$\{\{\s*inputs\.') { $problems.Add('input interpolated inline in run; pass it via env') }
        foreach ($match in [regex]::Matches($Action, '(?m)^\s+uses:\s*(\S+)')) {
            $reference = $match.Groups[1].Value
            if (-not $reference.StartsWith('./') -and $reference -notmatch '@[0-9a-f]{40}$') { $problems.Add("unpinned uses: $reference") }
        }
        foreach ($block in ($Action -split '(?m)^    - ')) {
            if ($block -match '(?m)^\s+run:' -and $block -notmatch '(?m)^\s+shell:\s*pwsh\s*$') { $problems.Add('run step without shell: pwsh') }
        }
        if ($ReadmeText -notmatch '(?m)^\s*(-\s+)?uses: grandua/Digital-Worker-Demo@v1\s*$') { $problems.Add('README lacks the uses line') }
        $problems.ToArray()
    }

    $script:Valid = @'
name: Encapsulate
description: Reports Feature Envy and Primitive Obsession smells in the C# files of the repository.
branding:
  icon: search
  color: blue
runs:
  using: composite
  steps:
    - name: Setup .NET 10 SDK
      uses: actions/setup-dotnet@67a3573c9a986a3f9c594539f4ab511d57bb3ce9 # v4.3.1
      with:
        dotnet-version: '10.0.x'
    - name: Install
      shell: pwsh
      run: ./scripts/encapsulate-action/Install-EncapsulateTool.ps1
'@
    $script:ValidReadme = "Use it:`n`n``````yaml`n      - uses: grandua/Digital-Worker-Demo@v1`n``````"
    $script:WithPath = $script:Valid -replace '(?m)^runs:', "inputs:`n  path:`n    description: File or folder to scan.`n    required: false`n    default: ''`nruns:"
}

# Evaluated at discovery, so the skip condition is known before any test runs.
$script:RepositoryActionMissing = -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot '../../action.yml'))

Describe 'Action preflight' {

    It 'accepts the valid action and README' {
        Get-PreflightViolations -Action $script:Valid -ReadmeText $script:ValidReadme | Should -BeNullOrEmpty
    }

    It 'checks the description length boundary: <length> chars' -ForEach @(@{ length = 125; expected = 0 }, @{ length = 126; expected = 1 }) {
        $text = 'x' * $length
        $action = $script:Valid -replace '(?m)^description:.*$', "description: $text"
        $found = @(Get-PreflightViolations -Action $action -ReadmeText $script:ValidReadme)
        $found.Count | Should -Be $expected -Because ("violations: " + ($found -join " | "))
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'a bad icon'; Find = 'icon: search'; Replace = 'icon: bogus-icon' }
        @{ Case = 'a bad colour'; Find = 'color: blue'; Replace = 'color: teal' }
        @{ Case = 'a missing name'; Find = '(?m)^name: Encapsulate\r?\n'; Replace = '' }
        @{ Case = 'a non-composite runs'; Find = 'using: composite'; Replace = 'using: node20' }
        @{ Case = 'an inputs block'; Find = '(?m)^runs:'; Replace = "inputs:`n  path:`n    required: false`nruns:" }
        @{ Case = 'an unpinned uses'; Find = 'setup-dotnet@67a3573c9a986a3f9c594539f4ab511d57bb3ce9 # v4.3.1'; Replace = 'setup-dotnet@v4' }
        @{ Case = 'a 39-character SHA'; Find = '67a3573c9a986a3f9c594539f4ab511d57bb3ce9'; Replace = '67a3573c9a986a3f9c594539f4ab511d57bb3ce' }
        @{ Case = 'a run step without pwsh'; Find = 'shell: pwsh'; Replace = 'shell: bash' }
    ) {
        $action = $script:Valid -replace $Find, $Replace
        @(Get-PreflightViolations -Action $action -ReadmeText $script:ValidReadme).Count | Should -BeGreaterThan 0
    }

    It 'rejects a README without the uses line' {
        @(Get-PreflightViolations -Action $script:Valid -ReadmeText 'no usage here').Count | Should -Be 1
    }

    It 'accepts the optional path input with an empty default' {
        Get-PreflightViolations -Action $script:WithPath -ReadmeText $script:ValidReadme | Should -BeNullOrEmpty
    }

    It 'rejects <Case> on the path input' -ForEach @(
        @{ Case = 'a required path'; Find = 'required: false'; Replace = 'required: true' }
        @{ Case = 'a non-empty default'; Find = "default: ''"; Replace = 'default: workspace' }
        @{ Case = 'an extra input'; Find = '(?m)^runs:'; Replace = "  other:`n    description: extra`n    required: false`n    default: ''`nruns:" }
    ) {
        $action = $script:WithPath -replace $Find, $Replace
        @(Get-PreflightViolations -Action $action -ReadmeText $script:ValidReadme).Count | Should -BeGreaterThan 0
    }

    It 'rejects an input interpolated inline in a run step' {
        $action = $script:WithPath -replace 'run: \./scripts/encapsulate-action/Install-EncapsulateTool\.ps1', 'run: ./Install.ps1 ${{ inputs.path }}'
        @(Get-PreflightViolations -Action $action -ReadmeText $script:ValidReadme) | Should -Contain 'input interpolated inline in run; pass it via env'
    }

    It 'passes for the repository action.yml and README' -Skip:$script:RepositoryActionMissing {
        $action = Get-Content -LiteralPath $script:ActionFile -Raw
        $readme = Get-Content -LiteralPath $script:Readme -Raw
        @(Get-PreflightViolations -Action $action -ReadmeText $readme) | Should -BeNullOrEmpty
    }
}
