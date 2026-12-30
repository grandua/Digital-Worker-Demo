#Requires -Version 7.0
# Invoke-EncapsulateScan.ps1 with a stub tool (POSIX shell script) whose streams and exit code come from env files.

BeforeAll {
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Scan = Join-Path $script:Repo 'scripts/encapsulate-action/Invoke-EncapsulateScan.ps1'
    $script:Root = Join-Path $TestDrive 'scan'
    New-Item -ItemType Directory -Force -Path $script:Root | Out-Null

    $stubPath = Join-Path $script:Root 'stub-tool'
    $stub = @'
#!/bin/sh
[ -n "$STUB_OUT" ] && cat "$STUB_OUT"
[ -n "$STUB_ERR" ] && cat "$STUB_ERR" >&2
[ -n "$STUB_PWD" ] && pwd
[ -n "$STUB_ARGS" ] && { printf '%s\n' "$#"; for a in "$@"; do printf '%s\n' "$a"; done; }
exit "${STUB_CODE:-0}"
'@
    Set-Content -LiteralPath $stubPath -Value $stub -NoNewline -Encoding utf8NoBOM
    & /bin/chmod +x $stubPath

    function Invoke-ProcessRaw {
        param([string] $FileName, [string[]] $Arguments, [string] $WorkingDirectory, [hashtable] $Environment = @{})
        $psi = [System.Diagnostics.ProcessStartInfo]::new($FileName)
        foreach ($argument in $Arguments) { $psi.ArgumentList.Add($argument) }
        $psi.WorkingDirectory = $WorkingDirectory
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        foreach ($key in $Environment.Keys) {
            if ($null -eq $Environment[$key]) { $psi.Environment.Remove($key) } else { $psi.Environment[$key] = [string] $Environment[$key] }
        }
        $process = [System.Diagnostics.Process]::Start($psi)
        $out = [System.IO.MemoryStream]::new()
        $err = [System.IO.MemoryStream]::new()
        $copies = @($process.StandardOutput.BaseStream.CopyToAsync($out), $process.StandardError.BaseStream.CopyToAsync($err))
        if (-not $copies[0].Wait(120000) -or -not $copies[1].Wait(120000)) { throw 'stream copy timed out (deadlock?)' }
        if (-not $process.WaitForExit(120000)) { throw 'process did not exit' }
        [pscustomobject]@{ ExitCode = $process.ExitCode; StdOut = $out.ToArray(); StdErr = $err.ToArray() }
    }

    # Writes the given bytes to a file in the run folder and returns its path.
    function New-Fixture([string] $Name, [byte[]] $Bytes) {
        $path = Join-Path $script:Run $Name
        [IO.File]::WriteAllBytes($path, $Bytes)
        $path
    }

    function Invoke-Scan {
        param([hashtable] $Stub = @{}, [hashtable] $Environment = @{}, [string] $Run = (New-RunFolder))
        $script:Run = $Run
        $vars = @{
            GITHUB_WORKSPACE = $script:Run; ENCAPSULATE_SCAN_PATH = $null
            STUB_OUT = $null; STUB_ERR = $null; STUB_PWD = $null; STUB_ARGS = $null; STUB_CODE = $null
        }
        foreach ($key in $Stub.Keys) { $vars[$key] = $Stub[$key] }
        foreach ($key in $Environment.Keys) { $vars[$key] = $Environment[$key] }
        Invoke-ProcessRaw -FileName 'pwsh' -Arguments @('-NoProfile', '-File', $script:Scan, '-ToolPath', $stubPath) -WorkingDirectory $script:Run -Environment $vars
    }

    # Creates an empty, uniquely named workspace folder under the test root and returns its path.
    function New-RunFolder {
        $folder = Join-Path $script:Root ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        $folder
    }

    # Splits stdout into the stop-commands envelope: the token, the bytes between the markers, and the marker check.
    function Split-Envelope([byte[]] $Bytes) {
        $text = [Text.Encoding]::Latin1.GetString($Bytes)
        if ($text -notmatch '^::stop-commands::([0-9a-f]{32})\n') { throw "no stop-commands marker: $text" }
        $token = $Matches[1]
        $tail = "::$token::`n"
        if (-not $text.EndsWith($tail, [StringComparison]::Ordinal)) { throw "no resume marker: $text" }
        $body = $text.Substring($Matches[0].Length, $text.Length - $Matches[0].Length - $tail.Length)
        [pscustomobject]@{ Token = $token; Bytes = [Text.Encoding]::Latin1.GetBytes($body); Body = $body }
    }

    function ConvertTo-Latin1([byte[]] $Bytes) { [Text.Encoding]::Latin1.GetString($Bytes) }

    # Non-empty lines the stub printed between the markers, decoded as UTF-8.
    function Get-ToolLines($Result) {
        $bytes = (Split-Envelope $Result.StdOut).Bytes
        [Text.Encoding]::UTF8.GetString($bytes) -split "`n" | Where-Object { $_ -ne '' }
    }
}

Describe 'Invoke-EncapsulateScan.ps1' -Skip:$IsWindows {

    It 'passes exit code <code> through' -ForEach @(@{ code = 0 }, @{ code = 2 }, @{ code = 134 }) {
        $result = Invoke-Scan -Stub @{ STUB_CODE = [string] $code }
        $result.ExitCode | Should -Be $code
    }

    It 'streams stdout byte for byte, including non-UTF-8 bytes' {
        $bytes = [byte[]] (0xFF, 0xFE, 0x00, 0x80, 0x41, 0x0A)
        $result = Invoke-Scan -Stub @{ STUB_OUT = (New-Fixture 'out.bin' $bytes) }
        $result.ExitCode | Should -Be 0
        (Split-Envelope $result.StdOut).Bytes | Should -Be $bytes
    }

    It 'writes stderr into the same stdout stream, between the markers' {
        $bytes = [byte[]] (0xFF, 0x0A, 0x45, 0x52, 0x52, 0x0A)
        $result = Invoke-Scan -Stub @{ STUB_ERR = (New-Fixture 'err.bin' $bytes) }
        $result.ExitCode | Should -Be 0
        (Split-Envelope $result.StdOut).Bytes | Should -Be $bytes
        $result.StdErr.Length | Should -Be 0
    }

    It 'carries both streams intact between the markers, without assuming their relative order' {
        $result = Invoke-Scan -Stub @{ STUB_OUT = (New-Fixture 'o.txt' ([Text.Encoding]::UTF8.GetBytes("first`n"))); STUB_ERR = (New-Fixture 'e.txt' ([Text.Encoding]::UTF8.GetBytes("second`n"))) }
        $body = (Split-Envelope $result.StdOut).Body
        $body.Length | Should -Be ("first`nsecond`n").Length
        $body | Should -Match '(?s)^(first\nsecond\n|second\nfirst\n)$'
    }

    It 'passes exactly one argument, the workspace, to the tool' {
        $result = Invoke-Scan -Stub @{ STUB_ARGS = '1' }
        $lines = Get-ToolLines $result
        $lines[0] | Should -Be '1'
        $lines[1] | Should -Be $script:Run
    }

    It 'passes a workspace path with spaces and Unicode as one argument' {
        $folder = Join-Path $script:Root ('Path with spaces ' + [char] 0x00E9)
        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        $result = Invoke-ProcessRaw -FileName 'pwsh' -Arguments @('-NoProfile', '-File', $script:Scan, '-ToolPath', $stubPath) -WorkingDirectory $folder -Environment @{ GITHUB_WORKSPACE = $folder; STUB_ARGS = '1' }
        $lines = Get-ToolLines $result
        $lines[0] | Should -Be '1'
        $lines[1] | Should -Be $folder
    }

    It 'treats an empty ENCAPSULATE_SCAN_PATH as the workspace' {
        $result = Invoke-Scan -Stub @{ STUB_ARGS = '1' } -Environment @{ ENCAPSULATE_SCAN_PATH = '' }
        $result.ExitCode | Should -Be 0
        $lines = Get-ToolLines $result
        $lines[0] | Should -Be '1'
        $lines[1] | Should -Be $script:Run
    }

    It 'resolves a relative folder against the workspace' {
        $run = New-RunFolder
        New-Item -ItemType Directory -Force -Path (Join-Path $run 'src/app') | Out-Null
        $result = Invoke-Scan -Run $run -Stub @{ STUB_ARGS = '1' } -Environment @{ ENCAPSULATE_SCAN_PATH = 'src/app' }
        $result.ExitCode | Should -Be 0
        $lines = Get-ToolLines $result
        $lines.Count | Should -Be 2
        $lines[1] | Should -Be (Join-Path $run 'src/app')
    }

    It 'resolves a relative file with spaces and Unicode in its path to one argument' {
        $run = New-RunFolder
        $relative = 'Path with spaces ' + [char] 0x00E9 + '/Order.cs'
        $file = Join-Path $run $relative
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        Set-Content -LiteralPath $file -Value 'class Order { }' -NoNewline
        $result = Invoke-Scan -Run $run -Stub @{ STUB_ARGS = '1' } -Environment @{ ENCAPSULATE_SCAN_PATH = $relative }
        $result.ExitCode | Should -Be 0
        $lines = Get-ToolLines $result
        $lines[0] | Should -Be '1'
        $lines[1] | Should -Be $file
    }

    It 'passes a rooted path through unchanged' {
        $run = New-RunFolder
        $file = Join-Path $run 'Rooted.cs'
        Set-Content -LiteralPath $file -Value 'class Rooted { }' -NoNewline
        $result = Invoke-Scan -Run $run -Stub @{ STUB_ARGS = '1' } -Environment @{ ENCAPSULATE_SCAN_PATH = $file }
        $result.ExitCode | Should -Be 0
        (Get-ToolLines $result)[1] | Should -Be $file
    }

    It 'forwards a missing path and preserves the tool exit code 2' {
        $run = New-RunFolder
        $result = Invoke-Scan -Run $run -Stub @{ STUB_ARGS = '1'; STUB_CODE = '2' } -Environment @{ ENCAPSULATE_SCAN_PATH = 'no/such dir' }
        $result.ExitCode | Should -Be 2
        $lines = Get-ToolLines $result
        $lines[0] | Should -Be '1'
        $lines[1] | Should -Be (Join-Path $run 'no/such dir')
    }

    It 'streams large stdout and stderr without deadlock' {
        $big = [byte[]]::new(4MB)
        for ($i = 0; $i -lt $big.Length; $i++) { $big[$i] = [byte] ($i % 251) }
        $big[-1] = 10
        $result = Invoke-Scan -Stub @{ STUB_OUT = (New-Fixture 'big-out.bin' $big); STUB_ERR = (New-Fixture 'big-err.bin' $big) }
        $result.ExitCode | Should -Be 0
        $expected = [byte[]]::new($big.Length * 2)
        [Array]::Copy($big, 0, $expected, 0, $big.Length)
        [Array]::Copy($big, 0, $expected, $big.Length, $big.Length)
        [System.Linq.Enumerable]::SequenceEqual([byte[]] (Split-Envelope $result.StdOut).Bytes, $expected) | Should -BeTrue
    }

    It 'runs the tool in GITHUB_WORKSPACE' {
        $result = Invoke-Scan -Stub @{ STUB_PWD = '1' }
        $runName = Split-Path $script:Run -Leaf
        (Split-Envelope $result.StdOut).Body.Trim() | Should -Match ([regex]::Escape($runName) + '$')
    }

    It 'uses a different token on every run' {
        $first = Split-Envelope (Invoke-Scan).StdOut
        $second = Split-Envelope (Invoke-Scan).StdOut
        $first.Token | Should -Not -Be $second.Token
    }

    It 'restores commands and fails when the tool cannot start' {
        $result = Invoke-ProcessRaw -FileName 'pwsh' -Arguments @('-NoProfile', '-File', $script:Scan, '-ToolPath', (Join-Path $script:Root 'missing-tool')) -WorkingDirectory $script:Root -Environment @{ GITHUB_WORKSPACE = $script:Root }
        $result.ExitCode | Should -Not -Be 0
        $text = ConvertTo-Latin1 $result.StdOut
        $text | Should -Match '^::stop-commands::[0-9a-f]{32}\n'
        $text | Should -Match '::[0-9a-f]{32}::\n$'
    }
}
