#Requires -Version 7.0
# Install-EncapsulateTool.ps1 with a stub `dotnet` on PATH: no network needed.

BeforeAll {
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Install = Join-Path $script:Repo 'scripts/encapsulate-action/Install-EncapsulateTool.ps1'
    $script:Root = Join-Path $TestDrive 'install'
    $script:StubDir = Join-Path $script:Root 'stub-bin'
    $script:RunnerTemp = Join-Path $script:Root 'runner-temp'
    New-Item -ItemType Directory -Force -Path $script:StubDir, $script:RunnerTemp | Out-Null

    $stub = @'
#!/bin/sh
echo "PWD=$PWD" >> "$STUB_LOG"
echo "ARGS=$*" >> "$STUB_LOG"
if [ "$1" = "tool" ] && [ "$2" = "install" ]; then
  [ -n "$STUB_FAIL" ] && exit 1
  while [ $# -gt 0 ]; do
    if [ "$1" = "--tool-path" ]; then dir="$2"; fi
    shift
  done
  mkdir -p "$dir"
  if [ -z "$STUB_NO_EXE" ]; then
    printf '#!/bin/sh\necho stub\n' > "$dir/encapsulate"
    chmod +x "$dir/encapsulate"
  fi
  exit 0
fi
if [ "$1" = "tool" ] && [ "$2" = "list" ]; then
  echo "Package Id                       Version      Commands"
  echo "---------------------------------------------------------"
  echo "digitalworker.encapsulatecli     1.0.1        encapsulate"
  exit 0
fi
exit 0
'@
    $dotnetStub = Join-Path $script:StubDir 'dotnet'
    Set-Content -LiteralPath $dotnetStub -Value $stub -NoNewline -Encoding utf8NoBOM
    & /bin/chmod +x $dotnetStub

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
        [System.Threading.Tasks.Task]::WaitAll($copies)
        $process.WaitForExit()
        [pscustomobject]@{ ExitCode = $process.ExitCode; StdOut = [Text.Encoding]::UTF8.GetString($out.ToArray()); StdErr = [Text.Encoding]::UTF8.GetString($err.ToArray()) }
    }

    function Invoke-Install {
        param([string] $WorkingDirectory = $script:Root, [hashtable] $Environment = @{})
        $log = Join-Path $script:Root ("stub-" + [guid]::NewGuid().ToString('N') + '.log')
        $vars = @{
            PATH = "$($script:StubDir)$([IO.Path]::PathSeparator)$env:PATH"
            RUNNER_TEMP = $script:RunnerTemp
            STUB_LOG = $log
            GITHUB_OUTPUT = $null
            GITHUB_STEP_SUMMARY = $null
        }
        foreach ($key in $Environment.Keys) { $vars[$key] = $Environment[$key] }
        $result = Invoke-ProcessRaw -FileName 'pwsh' -Arguments @('-NoProfile', '-File', $script:Install) -WorkingDirectory $WorkingDirectory -Environment $vars
        $result | Add-Member -NotePropertyName Log -NotePropertyValue $log -PassThru
    }

    function Get-ToolPath([object] $Result) {
        ($Result.StdOut.Trim() -split "`n")[-1].Trim()
    }
}

Describe 'Install-EncapsulateTool.ps1' -Skip:$IsWindows {

    It 'installs into a fresh directory on every call' {
        $first = Invoke-Install
        $second = Invoke-Install
        $firstTool = Get-ToolPath $first
        $secondTool = Get-ToolPath $second
        $first.ExitCode | Should -Be 0
        $second.ExitCode | Should -Be 0
        $firstTool | Should -Not -Be $secondTool
        Test-Path -LiteralPath $firstTool | Should -BeTrue
        Test-Path -LiteralPath $secondTool | Should -BeTrue
    }

    It 'uses a nuget.config that clears sources and lists only nuget.org' {
        $result = Invoke-Install
        $workDir = Split-Path (Split-Path (Get-ToolPath $result))
        $config = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../scripts/encapsulate-action/NuGet.config') -Raw
        $config | Should -Match '<clear\s*/>'
        ([regex]::Matches($config, '<add ')).Count | Should -Be 1
        $config | Should -Match 'https://api\.nuget\.org/v3/index\.json'
    }

    It 'runs dotnet from the fresh directory with the isolated config file' {
        $result = Invoke-Install
        $workDir = Split-Path (Split-Path (Get-ToolPath $result))
        $log = Get-Content -LiteralPath $result.Log -Raw
        $log | Should -Match ([regex]::Escape("PWD=$workDir"))
        $log | Should -Match '--configfile .*/scripts/encapsulate-action/NuGet\.config'
        $log | Should -Not -Match '--version'
    }

    It 'ignores a hostile global.json in the caller directory' {
        $hostile = Join-Path $script:Root 'hostile'
        New-Item -ItemType Directory -Force -Path $hostile | Out-Null
        Set-Content -LiteralPath (Join-Path $hostile 'global.json') -Value '{ "sdk": { "version": "999.0.0" } }' -Encoding utf8NoBOM
        $result = Invoke-Install -WorkingDirectory $hostile
        $result.ExitCode | Should -Be 0
        (Get-Content -LiteralPath $result.Log -Raw) | Should -Not -Match ([regex]::Escape("PWD=$hostile"))
    }

    It 'fails with a non-zero exit code when dotnet tool install fails' {
        $result = Invoke-Install -Environment @{ STUB_FAIL = '1' }
        $result.ExitCode | Should -Not -Be 0
    }

    It 'fails when install succeeds but no encapsulate executable is produced' {
        $result = Invoke-Install -Environment @{ STUB_NO_EXE = '1' }
        $result.ExitCode | Should -Not -Be 0
    }

    It 'writes tool-path to GITHUB_OUTPUT when running in a workflow' {
        $output = Join-Path $script:Root 'github-output.txt'
        Set-Content -LiteralPath $output -Value '' -Encoding utf8NoBOM
        $result = Invoke-Install -Environment @{ GITHUB_OUTPUT = $output }
        $result.ExitCode | Should -Be 0
        (Get-Content -LiteralPath $output -Raw) | Should -Match '(?m)^tool-path=.+encapsulate\s*$'
    }
}
