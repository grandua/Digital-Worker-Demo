#Requires -Version 7.0
<#
.SYNOPSIS
    Runs the installed encapsulate tool in GITHUB_WORKSPACE and streams its output inside a stop-commands window.
.DESCRIPTION
    The tool runs with one argument: the scan target from the ENCAPSULATE_SCAN_PATH environment variable (empty means GITHUB_WORKSPACE; a relative value is resolved against it).
    Its stdout and stderr are read live and written, byte for byte, to one stdout stream in the order
    they arrive. Command processing is suspended with a fresh token before the tool starts and resumed in a
    finally block, so workflow command text in the output is printed, not executed. The newline before the
    resume marker is added only when the last byte written was not a newline. The tool's exit code is passed
    through unchanged. Nothing is decoded and nothing is captured to disk.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $ToolPath
)

$ErrorActionPreference = 'Stop'

$script:LineFeed = [byte] 10
$script:ChunkSize = 65536

function Write-Line {
    param([System.IO.Stream] $Stream, [string] $Text)
    $bytes = [Text.Encoding]::UTF8.GetBytes("$Text`n")
    $Stream.Write($bytes, 0, $bytes.Length)
    $Stream.Flush()
}

# Copies both pipes concurrently into Sink and returns the last byte written (LF when nothing was written).
function Copy-ToolOutput {
    param([System.Diagnostics.Process] $Process, [System.IO.Stream] $Sink)
    $streams = @($Process.StandardOutput.BaseStream, $Process.StandardError.BaseStream)
    $buffers = @([byte[]]::new($script:ChunkSize), [byte[]]::new($script:ChunkSize))
    $tasks = [System.Threading.Tasks.Task[int][]]::new(2)
    $active = [System.Collections.Generic.List[int]]::new()
    $last = $script:LineFeed
    for ($i = 0; $i -lt 2; $i++) {
        $tasks[$i] = $streams[$i].ReadAsync($buffers[$i], 0, $script:ChunkSize)
        $active.Add($i)
    }
    while ($active.Count -gt 0) {
        $pending = [System.Threading.Tasks.Task[int][]] @($active | ForEach-Object { $tasks[$_] })
        $index = $active[[System.Threading.Tasks.Task]::WaitAny($pending)]
        $count = $tasks[$index].Result
        if ($count -eq 0) { $active.Remove($index) | Out-Null; continue }
        $Sink.Write($buffers[$index], 0, $count)
        $Sink.Flush()
        $last = $buffers[$index][$count - 1]
        $tasks[$index] = $streams[$index].ReadAsync($buffers[$index], 0, $script:ChunkSize)
    }
    $last
}

function Resolve-ScanTarget {
    param([string] $Workspace, [string] $Path)
    if ([string]::IsNullOrEmpty($Path)) { return $Workspace }
    if ([IO.Path]::IsPathRooted($Path)) { return $Path }
    [IO.Path]::Combine($Workspace, $Path)
}

$workspace = if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { (Get-Location).Path }
$target = Resolve-ScanTarget -Workspace $workspace -Path $env:ENCAPSULATE_SCAN_PATH
$token = [guid]::NewGuid().ToString('N')
$stdout = [Console]::OpenStandardOutput()
$exitCode = 1

Write-Line -Stream $stdout -Text "::stop-commands::$token"
try {
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($ToolPath)
    $startInfo.ArgumentList.Add($target)
    $startInfo.WorkingDirectory = $workspace
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($startInfo)
    $last = Copy-ToolOutput -Process $process -Sink $stdout
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    if ($last -ne $script:LineFeed) { $stdout.WriteByte($script:LineFeed) }
} finally {
    Write-Line -Stream $stdout -Text "::$token::"
}

exit $exitCode
