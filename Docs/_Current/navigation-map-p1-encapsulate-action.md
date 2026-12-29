# Navigation Map: P1 Encapsulate GitHub Action

Back-reference: `Docs/_Current/prompt.md`, section "High-Level Plan: P1 Encapsulate GitHub Action (corrected, /high-level-plan)".
Scripts and YAML only: no class map applies. `Docs/_Current/navigation-map.md` belongs to another plan and is not changed here.
Legend: `(new)` marks files and members that do not exist in HEAD. Calls use `->`, returns use `<-`.

## As-Is Flow

Committed at HEAD (`2b54b7c`): only the CLI publish path. No action file, no action tests, no `action-v*` or `v1` tag. Only CLI tag `v1.0.1` exists.

```
publish-encapsulate.yml  (on: release published | workflow_dispatch)
  job publish (ubuntu-latest)
    -> actions/checkout@v4
    -> actions/setup-dotnet@v4 (10.0.x)
    -> dotnet test Encapsulate.slnx
    -> dotnet pack
    -> NuGet/login@v1 -> <- NUGET_API_KEY
    -> dotnet nuget push --api-key <NUGET_API_KEY>
```

Untracked, partly reworked (gaps in `prompt.md` section 0): `scripts/encapsulate-action/*`, `tests/action/*`.

## To-Be Flow

### Components

| Component | State |
|---|---|
| `action.yml` | (new) root composite, zero inputs |
| `scripts/encapsulate-action/Install-EncapsulateTool.ps1` | (new, untracked, keep) |
| `scripts/encapsulate-action/Invoke-EncapsulateScan.ps1` | (new, untracked, rework) |
| `scripts/encapsulate-action/Move-ActionMajorTag.ps1` | (new, untracked, rework) |
| `scripts/encapsulate-action/NuGet.config` | (new) nuget.org-only source |
| `.github/workflows/action-verify.yml` | (new, reusable: pull_request, push main, workflow_call) |
| `.github/workflows/publish-encapsulate.yml` | extended: route, verify-action, promote; publish guarded |
| `tests/action/*.Tests.ps1`, `tests/action/fixtures/{clean,findings,special}` | (new, untracked) |
| `EncapsulateCli/Encapsulate` | unchanged |

### Caller flow (consumer repository)

```
caller job (after its own actions/checkout)
  uses: grandua/Digital-Worker-Demo@v1 -> action.yml (new)
    step Setup .NET 10 SDK    uses: actions/setup-dotnet@26b0ec14cb23fa6904739307f278c14f94c95bf1 (v5.4.0)
                              with dotnet-version '10.0.x'
    step install (id: install), shell pwsh
      -> Install-EncapsulateTool.ps1 (new)
           no params; reads env RUNNER_TEMP, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY
           creates fresh <temp>/encapsulate-<guid>/ and tool/ (new)
           sets NUGET_PACKAGES, NUGET_HTTP_CACHE_PATH (new)
           -> dotnet tool install DigitalWorker.EncapsulateCLI --tool-path tool --configfile NuGet.config
           -> dotnet tool list --tool-path tool            <- listing line
           <- encapsulate.exe full path
           writes GITHUB_OUTPUT tool-path=<path>  (or emits on pipeline)
    step scan, shell pwsh
      -> Invoke-EncapsulateScan.ps1 -ToolPath <tool-path> (new)
           param ToolPath: string (Mandatory)
           -> Write-Line(stdout, "::stop-commands::<token>")  token = new GUID
           -> Process.Start(ToolPath, arg GITHUB_WORKSPACE)  (redirected stdout, stderr)
           -> Copy-ToolOutput(process, stdout)   byte-exact, both pipes concurrently
                <- last byte written
           -> WaitForExit ; exitCode = ExitCode
           -> WriteByte(LF) only when last byte was not LF
           finally -> Write-Line(stdout, "::<token>::")
           exit exitCode
```

Findings never fail the action. Install and scanner errors do (`$ErrorActionPreference = 'Stop'`).

### Verify flow (`action-verify.yml`, new)

```
pull_request | push main | workflow_call(inputs.ref)
  job pester (ubuntu-latest)
    -> checkout candidate (ref)
    -> Pester 5 over tests/action  (Install, Scan, Promote, Route, ActionMetadata)
  job fixtures (needs pester), matrix: ubuntu | windows | macos x clean | findings
    -> checkout caller workspace: sparse tests/action/fixtures/<case>
    -> checkout action under test into _action/: action.yml, scripts/ (no .cs)
    -> uses: ./_action                                    (wiring proof)
    -> direct run: Install-EncapsulateTool.ps1 and Invoke-EncapsulateScan.ps1 from _action/,
       scan in child pwsh, output redirected to file -> compare stdout, stderr, exit
    -> assert expected finding lines
  job annotations (needs fixtures, checks: read)
    -> confirm marker annotation exists and scanned text is absent
```

### Release routing (`publish-encapsulate.yml`, extended)

```
release published | workflow_dispatch
  job route (ubuntu-latest)  -- (new) classify step, output kind
    tag not prerelease, ^v[0-9]+\.[0-9]+\.[0-9]+$          -> kind=cli
    tag not prerelease, -cmatch ^action-v1\.[0-9]+\.[0-9]+$ -> kind=action
    else                                                    -> kind=none
  job verify-action (new) needs route, if kind=action
    -> uses: ./.github/workflows/action-verify.yml  with ref=github.sha
       permissions contents:read, checks:read
  job promote (new) needs verify-action, contents:write, concurrency action-v1 (no cancel)
    -> checkout main with full history and tags
    -> Move-ActionMajorTag.ps1 -TargetTag <tag> -VerifiedSha <sha> -RepoPath <path>  (new)
  job publish (existing) needs route, if kind=cli
    -> unchanged NuGet steps
```

### Move-ActionMajorTag.ps1 (new, rework)

Parameters: `-TargetTag`, `-VerifiedSha`, `-RepoPath` (Mandatory). Helper calls:

```
Invoke-Git(GitArgs: string[])              -> git -C RepoPath ... ; throws on non-zero
Get-RemoteTag(Name: string)                <- { Commit, Object } | null   (origin refs/tags/<name>)
Sync-Remote()                              fetch origin tags
Test-PublishedStableRelease(Tag: string)   -> gh release view --json isDraft,isPrerelease  <- bool; throws on gh error
Get-StableVersion(Name: string)            -cnotmatch stable pattern; <- version; throws when not stable
Get-CurrentMajorVersion(Commit: string)    <- highest published stable action-v1.* on commit; throws when none
Get-Decision(Observed)                     <- push | no-op ; throws when target not higher than v1
Assert-Target()                            target exists, commit == VerifiedSha, release published stable
Write-Summary(Old: string)                 job summary: old and new SHA
Invoke-Promotion()                         up to 2 attempts:
    push --force-with-lease=refs/tags/v1:<lease> origin <VerifiedSha>:refs/tags/v1
    re-read on failure; success when v1 == VerifiedSha
exit 0
```

Each refused move throws. Manual rollback is documented in README only; no workflow path.

### Promotion decision (each attempt, at most two)

```
read origin refs/tags/v1
  target tag != VerifiedSha, or release not published/stable -> fail
  v1 absent                                                  -> push
  v1 commit == VerifiedSha                                   -> no-op
  v1 commit has no released action-v1.* tag                  -> fail, report
  target version <= current                                  -> fail
  else push --force-with-lease=refs/tags/v1:<observed>
       failed/ambiguous -> re-read -> at target: success ; else next attempt
job summary: previous commit, new commit
```

Manual rollback (README only): mark bad release pre-release -> read `v1` -> push previous commit with lease.

## Test map (new)

| File | Subject | Stubs |
|---|---|---|
| `ActionMetadata.Tests.ps1` | `action.yml`, README `uses:` line, `route` step script | none |
| `Install.Tests.ps1` | `Install-EncapsulateTool.ps1` | `dotnet` |
| `Scan.Tests.ps1` | `Invoke-EncapsulateScan.ps1` | tool executable |
| `Promote.Tests.ps1` | `Move-ActionMajorTag.ps1` | `gh`, local bare origin (never real remote) |
| `Route.Tests.ps1` | `route` step in `publish-encapsulate.yml` | none |

Case list: `prompt.md` section 9 of the corrected plan.
