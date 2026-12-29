#Requires -Version 7.0
<#
.SYNOPSIS
    Installs the latest stable DigitalWorker.EncapsulateCLI into a fresh, isolated directory.
.DESCRIPTION
    Creates a new directory under RUNNER_TEMP (or the system temp directory), uses the action's
    nuget.org-only configuration, points the NuGet caches inside that directory,
    and installs the tool from there. Running from the new directory keeps the caller's global.json out.
    Writes tool-path to GITHUB_OUTPUT when set, otherwise emits it on the pipeline.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$tempRoot = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
$workDir = Join-Path $tempRoot ('encapsulate-' + [guid]::NewGuid().ToString('N'))
$toolDir = Join-Path $workDir 'tool'
$configPath = Join-Path $PSScriptRoot 'NuGet.config'

New-Item -ItemType Directory -Path $workDir | Out-Null
$env:NUGET_PACKAGES = Join-Path $workDir 'packages'
$env:NUGET_HTTP_CACHE_PATH = Join-Path $workDir 'http-cache'

Push-Location -LiteralPath $workDir
try {
    dotnet tool install DigitalWorker.EncapsulateCLI --tool-path $toolDir --configfile $configPath | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "dotnet tool install failed with exit code $LASTEXITCODE" }

    $exe = Get-ChildItem -LiteralPath $toolDir -File | Where-Object { $_.BaseName -eq 'encapsulate' } | Select-Object -First 1
    if (-not $exe) { throw "encapsulate was not found in $toolDir" }

    $listing = dotnet tool list --tool-path $toolDir | Where-Object { $_ -match '^\s*digitalworker\.encapsulatecli\s' }
    if ($env:GITHUB_STEP_SUMMARY) {
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value "Installed encapsulate: $(($listing | Out-String).Trim())"
    }
} finally {
    Pop-Location
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "tool-path=$($exe.FullName)"
} else {
    Write-Output $exe.FullName
}
