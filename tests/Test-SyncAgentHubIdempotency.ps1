#Requires -Version 5.1
<#
Behavior test for task-6b coverage-gap priority 4: idempotency for
scripts/Sync-AgentHub.ps1. Sync-Instructions.ps1 (tests/Test-SyncInstructions.ps1
Behavior 3) and Sync-Subagents.ps1 (tests/Test-SyncSubagents.ps1 Behavior 6)
already cover this for their own scripts; Sync-AgentHub.ps1 did not have an
idempotency test anywhere before this file.

Sync-AgentHub.ps1 does not print an "updated=N" summary the way the other
Sync-*.ps1 scripts do (its drift report is a JSON file at
%LOCALAPPDATA%\AgentHub\sync\latest-drift.json under the effective
-UserProfile), so idempotency here is proven directly against the managed
host file's bytes: two consecutive -Apply runs against the same synthetic
-RegistryRoot/-UserProfile pair produce byte-identical output on the
second run.

Not a Pester suite: this repo carries no Pester dependency (see
tests/Test-RegistryContentHash.ps1 and siblings for the prior art this
file follows). Same self-checking idiom: each Test-* function returns a
result, the runner prints one PASS/FAIL line per behavior, accumulates
failures, and exits 1 if any behavior did not hold, 0 otherwise.

Every -Apply invocation below targets a synthetic -RegistryRoot/-UserProfile
pair under $env:AGENTHUB_TEST_SCRATCH. Never the real registry root or the
real user profile.

Run: pwsh -NoProfile -File tests/Test-SyncAgentHubIdempotency.ps1
     powershell.exe -NoProfile -File tests/Test-SyncAgentHubIdempotency.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
# Every case below uses a synthetic root; an owner overlay must not add rows to it. Cases that need another value set it themselves.
$env:AGENTHUB_OVERLAY = 'off'
. (Join-Path $PSScriptRoot 'lib\TestPlatform.ps1')
$repoRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$syncScript = Join-Path $repoRoot 'scripts\Sync-AgentHub.ps1'
$hostExe = (Get-Process -Id $PID).Path

$failures = [Collections.Generic.List[string]]::new()
function Report([string]$Name, [bool]$Passed, [string]$Detail) {
    $script:reported++
    if ($Passed) {
        Write-Host "PASS: $Name" -ForegroundColor Green
    } else {
        Write-Host "FAIL: $Name -- $Detail" -ForegroundColor Red
        $script:failures.Add($Name)
    }
}

if ([string]::IsNullOrWhiteSpace($env:AGENTHUB_TEST_SCRATCH)) {
    $env:AGENTHUB_TEST_SCRATCH = [IO.Path]::GetTempPath()
}

function Invoke-SyncAgentHub {
    param([string[]]$ExtraArgs = @())
    $allArgs = @('-NoProfile', '-File', $syncScript) + $ExtraArgs
    $previousEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $hostExe @allArgs 2>&1 | Out-String
    } finally {
        $ErrorActionPreference = $previousEap
    }
    return @{ ExitCode = $LASTEXITCODE; Output = $output }
}

# --- Behavior: two consecutive -Apply -Prune runs against the same
# synthetic codex host (a CRLF config.toml with one stale, non-canonical
# mcp_servers section, matching the fixture shape already proven correct in
# tests/Test-CrlfAnchors.ps1) produce a byte-identical config.toml on the
# second run -- no further drift on a no-op re-apply. ---
function Test-SecondApplyMakesNoFurtherChanges {
    $fixtureRoot = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-syncagenthub-idempotent-repo-" + [guid]::NewGuid())
    $fixtureProfile = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-syncagenthub-idempotent-profile-" + [guid]::NewGuid())
    $registryDir = Join-Path $fixtureRoot 'registry'
    New-Item -ItemType Directory -Path $registryDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fixtureProfile -Force | Out-Null
    $configPath = Join-Path $fixtureProfile 'config.toml'
    try {
        $agents = @{
            activeAgents = @(
                @{ id = 'codex'; name = 'Fixture Codex'; status = 'active'; nativePaths = @{ config = $configPath } }
            )
            inactiveAgents = @()
        }
        ($agents | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'agents.json') -Encoding UTF8 -NoNewline

        $mcps = @{
            mcpServers = @(
                @{ id = 'sample-server'; transport = 'stdio'; command = 'sample.exe'; args = @('--flag') }
            )
        }
        ($mcps | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'mcps.json') -Encoding UTF8 -NoNewline

        $capabilities = @{
            schemaVersion = 2
            capabilities = @(
                @{ id = 'fixture-cap'; owner = 'test'; capabilityType = 'skills'; canonicalSource = 'packages/does-not-exist' }
            )
        }
        ($capabilities | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'capabilities.json') -Encoding UTF8 -NoNewline

        [IO.File]::WriteAllText($configPath, "[mcp_servers.stale-entry]`r`ncommand = `"old.exe`"`r`nargs = []`r`n", [Text.UTF8Encoding]::new($false))

        $allArgs = @('-Apply', '-Prune', '-RegistryRoot', $fixtureRoot, '-UserProfile', $fixtureProfile)
        $first = Invoke-SyncAgentHub -ExtraArgs $allArgs
        if ($first.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "first -Apply -Prune exit code was $($first.ExitCode) -- test setup invalid. Output: $($first.Output)" }
        }
        if (-not (Test-Path -LiteralPath $configPath)) {
            return @{ Passed = $false; Detail = "first -Apply -Prune did not produce the expected config.toml -- test setup invalid." }
        }
        $bytesAfterFirst = [IO.File]::ReadAllBytes($configPath)

        $second = Invoke-SyncAgentHub -ExtraArgs $allArgs
        if ($second.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "second -Apply -Prune exit code was $($second.ExitCode). Output: $($second.Output)" }
        }
        $bytesAfterSecond = [IO.File]::ReadAllBytes($configPath)
        if (-not [Linq.Enumerable]::SequenceEqual([byte[]]$bytesAfterFirst, [byte[]]$bytesAfterSecond)) {
            return @{ Passed = $false; Detail = 'config.toml changed bytes on a second, no-op -Apply -Prune run -- not idempotent.' }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $fixtureProfile -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Multi-host fixture for the reporting behaviors below. Behavior 1 above proves
# bytes; these prove the VERDICT, which is a different claim and was the gap.
#
# Three hosts on purpose, because the status is returned by a different writer
# for each: codex goes through Sync-HostMcp-Codex (TOML), factory through
# Sync-HostMcp-JsonFile, warp through Sync-HostMcp-ConvertedJsonFile. A fix
# applied to only one writer must not pass.
function New-ReportingFixture {
    $root = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-mcpreport-repo-" + [guid]::NewGuid())
    $profileDir = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-mcpreport-profile-" + [guid]::NewGuid())
    $registryDir = Join-Path $root 'registry'
    New-Item -ItemType Directory -Path $registryDir -Force | Out-Null
    New-Item -ItemType Directory -Path $profileDir -Force | Out-Null

    $codexConfig = Join-Path $profileDir 'config.toml'
    $factoryMcp = Join-Path $profileDir 'factory-mcp.json'
    $warpMcp = Join-Path $profileDir 'warp-mcp.json'

    $agents = @{
        activeAgents = @(
            @{ id = 'codex'; name = 'Fixture Codex'; status = 'active'; nativePaths = @{ config = $codexConfig } }
            @{ id = 'factory'; name = 'Fixture Factory'; status = 'active'; nativePaths = @{ mcp = $factoryMcp } }
            @{ id = 'warp'; name = 'Fixture Warp'; status = 'active'; nativePaths = @{ mcp = $warpMcp } }
        )
        inactiveAgents = @()
    }
    ($agents | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'agents.json') -Encoding UTF8 -NoNewline

    $mcps = @{
        mcpServers = @(
            @{ id = 'sample-server'; transport = 'stdio'; command = 'sample.exe'; args = @('--flag') }
        )
    }
    ($mcps | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'mcps.json') -Encoding UTF8 -NoNewline

    $capabilities = @{
        schemaVersion = 2
        capabilities = @(
            @{ id = 'fixture-cap'; owner = 'test'; capabilityType = 'skills'; canonicalSource = 'packages/does-not-exist' }
        )
    }
    ($capabilities | ConvertTo-Json -Depth 10) | Set-Content -LiteralPath (Join-Path $registryDir 'capabilities.json') -Encoding UTF8 -NoNewline

    # Sync-HostMcp-Codex reports 'config-missing' rather than writing a config
    # that is not there, so codex needs a seed file or it never reaches the
    # writer and silently contributes nothing to these assertions. The stale
    # entry makes the first apply a genuine change, matching Behavior 1's
    # fixture shape. factory and warp need no seed: their writers create the
    # file, which is what makes their first apply a real change too.
    [IO.File]::WriteAllText($codexConfig, "[mcp_servers.stale-entry]`r`ncommand = `"old.exe`"`r`nargs = []`r`n", [Text.UTF8Encoding]::new($false))

    return [pscustomobject]@{
        Root      = $root
        Profile   = $profileDir
        DriftPath = Join-Path (Get-TestProfileLocalData $profileDir) 'AgentHub\sync\latest-drift.json'
        Args      = @('-Apply', '-RegistryRoot', $root, '-UserProfile', $profileDir)
    }
}

function Remove-ReportingFixture {
    param($Fixture)
    Remove-Item -LiteralPath $Fixture.Root -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Fixture.Profile -Recurse -Force -ErrorAction SilentlyContinue
}

# Both evidence surfaces are read from the same field, so both are asserted:
# the console prints $_.mcp[].status and latest-drift.json serializes it.
function Get-ReportedMcpStatuses {
    param([Parameter(Mandatory)]$Fixture)
    if (-not (Test-Path -LiteralPath $Fixture.DriftPath)) { return $null }
    $report = Get-Content -LiteralPath $Fixture.DriftPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $statuses = [Collections.Generic.List[string]]::new()
    foreach ($hostEntry in @($report.hosts)) {
        foreach ($mcpResult in @($hostEntry.mcp)) { $statuses.Add("$($hostEntry.host)=$($mcpResult.status)") }
    }
    return $statuses
}

# --- Behavior 2: a second consecutive -Apply, which changes nothing, must
# report unchanged rather than updated. latest-drift.json and the console
# summary are the fleet's evidence surface; a verdict that says "updated" for
# every host on a no-op makes a genuine single-host change indistinguishable
# from routine noise. Sync-Instructions.ps1 and Sync-Subagents.ps1 already
# report this correctly (updated=0 on a no-op run) -- this closes the gap for
# the MCP path. ---
function Test-NoOpApplyReportsUnchanged {
    $fixture = New-ReportingFixture
    try {
        $first = Invoke-SyncAgentHub -ExtraArgs $fixture.Args
        if ($first.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "first -Apply exit code was $($first.ExitCode) -- test setup invalid. Output: $($first.Output)" }
        }
        $second = Invoke-SyncAgentHub -ExtraArgs $fixture.Args
        if ($second.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "second -Apply exit code was $($second.ExitCode). Output: $($second.Output)" }
        }

        $statuses = Get-ReportedMcpStatuses -Fixture $fixture
        if ($null -eq $statuses -or $statuses.Count -eq 0) {
            return @{ Passed = $false; Detail = "the drift report at $($fixture.DriftPath) recorded no mcp results, so this assertion checked nothing. Output: $($second.Output)" }
        }
        if ($statuses.Count -lt 3) {
            return @{ Passed = $false; Detail = "expected an mcp result for each of the 3 fixture hosts, got $($statuses.Count): $($statuses -join ', '). A fix covering only one writer must not pass." }
        }
        $notUnchanged = @($statuses | Where-Object { $_ -notmatch '=unchanged$' })
        if ($notUnchanged.Count -gt 0) {
            return @{ Passed = $false; Detail = "a no-op second -Apply reported: $($notUnchanged -join ', '). Bytes did not change, so the verdict must be 'unchanged'." }
        }
        # The console is the surface most people actually read.
        if ($second.Output -match 'mcp=updated') {
            return @{ Passed = $false; Detail = "the drift report said unchanged but the console still printed 'mcp=updated'. The two surfaces disagree. Output: $($second.Output)" }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        Remove-ReportingFixture -Fixture $fixture
    }
}

# --- Behavior 3: the anti-vacuous counterpart. A first -Apply against hosts
# with no existing config genuinely writes new content and MUST still report
# updated. Without this, hardcoding 'unchanged' would satisfy Behavior 2 while
# destroying the report's only useful signal. ---
function Test-RealChangeStillReportsUpdated {
    $fixture = New-ReportingFixture
    try {
        $first = Invoke-SyncAgentHub -ExtraArgs $fixture.Args
        if ($first.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "first -Apply exit code was $($first.ExitCode). Output: $($first.Output)" }
        }
        $statuses = Get-ReportedMcpStatuses -Fixture $fixture
        if ($null -eq $statuses -or $statuses.Count -lt 3) {
            return @{ Passed = $false; Detail = "expected an mcp result for each of the 3 fixture hosts on the first apply, got $(if($statuses){$statuses.Count}else{0})." }
        }
        $notUpdated = @($statuses | Where-Object { $_ -notmatch '=updated$' })
        if ($notUpdated.Count -gt 0) {
            return @{ Passed = $false; Detail = "a first -Apply that genuinely created new config reported: $($notUpdated -join ', '). Real changes must still report 'updated' -- otherwise the report has no signal left at all." }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        Remove-ReportingFixture -Fixture $fixture
    }
}

# --- Behavior 4: Codex remote MCP entries preserve arbitrary HTTP header
# names while referencing, rather than resolving, their environment-backed
# values. This is the supported Codex shape for providers such as Exa that
# accept x-api-key instead of a bearer token. ---
function Test-CodexEnvironmentHttpHeaders {
    $fixtureRoot = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-codex-env-http-headers-repo-" + [guid]::NewGuid())
    $fixtureProfile = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-codex-env-http-headers-profile-" + [guid]::NewGuid())
    $registryDir = Join-Path $fixtureRoot 'registry'
    $configPath = Join-Path $fixtureProfile 'config.toml'
    $priorKey = $env:EXA_API_KEY
    New-Item -ItemType Directory -Path $registryDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fixtureProfile -Force | Out-Null
    try {
        $env:EXA_API_KEY = 'fixture-secret-that-must-not-be-written'
        @{
            activeAgents = @(
                @{ id = 'codex'; name = 'Fixture Codex'; status = 'active'; nativePaths = @{ config = $configPath } }
            )
            inactiveAgents = @()
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'agents.json') -Encoding UTF8 -NoNewline

        @{
            mcpServers = @(
                @{
                    id = 'exa'
                    transport = 'http'
                    url = 'https://mcp.exa.ai/mcp'
                    headers = @{ 'x-api-key' = '${env:EXA_API_KEY}' }
                    credentialPolicy = 'environment-api-key'
                }
            )
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'mcps.json') -Encoding UTF8 -NoNewline

        @{
            schemaVersion = 2
            capabilities = @(
                @{ id = 'fixture-cap'; owner = 'test'; capabilityType = 'skills'; canonicalSource = 'packages/does-not-exist' }
            )
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'capabilities.json') -Encoding UTF8 -NoNewline

        [IO.File]::WriteAllText($configPath, '', [Text.UTF8Encoding]::new($false))
        $result = Invoke-SyncAgentHub -ExtraArgs @('-Apply', '-RegistryRoot', $fixtureRoot, '-UserProfile', $fixtureProfile)
        if ($result.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "-Apply exit code was $($result.ExitCode). Output: $($result.Output)" }
        }

        $config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
        # Accept either TOML string form. The emitter routes these through
        # ConvertTo-TomlString, which picks a literal ('...') string when the value
        # has no apostrophe and a basic ("...") string otherwise. Both are valid
        # inline-table keys and values, so which appears is formatting, not
        # behaviour. What this test is named for is that the ENV VAR NAME is
        # written instead of the resolved secret. Pinning one quote style made a
        # correct escaping fix look like a regression on 2026-08-19.
        if ($config -notmatch '(?m)^env_http_headers = \{ ["'']x-api-key["''] = ["'']EXA_API_KEY["''] \}\r?$') {
            return @{ Passed = $false; Detail = "Codex config did not contain the expected environment header mapping. Config: [$config]" }
        }
        if ($config.Contains($env:EXA_API_KEY)) {
            return @{ Passed = $false; Detail = 'Codex config resolved and wrote the secret value instead of its environment variable name.' }
        }
        if ($config -match '\$\{env:EXA_API_KEY\}') {
            return @{ Passed = $false; Detail = 'Codex config retained the registry placeholder instead of translating it to env_http_headers.' }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        $env:EXA_API_KEY = $priorKey
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $fixtureProfile -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# --- Behavior 5: -Validate without -Apply must not write. The whatIf gate used
# to read `$Audit -or (-not $Apply -and -not $Validate)`, so a bare -Validate
# run behaved exactly like -Apply and merged canonical entries into every live
# host config on the machine (observed 2026-09-13). The fixture's stale codex
# seed must survive untouched and the run must report drift, not updated. ---
function Test-ValidateAloneDoesNotWrite {
    $fixture = New-ReportingFixture
    try {
        $codexConfig = Join-Path $fixture.Profile 'config.toml'
        $before = [IO.File]::ReadAllBytes($codexConfig)
        $validateArgs = @('-Validate', '-RegistryRoot', $fixture.Root, '-UserProfile', $fixture.Profile)
        $run = Invoke-SyncAgentHub -ExtraArgs $validateArgs
        if ($run.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "-Validate exit code was $($run.ExitCode). Output: $($run.Output)" }
        }
        $after = [IO.File]::ReadAllBytes($codexConfig)
        if (-not [Linq.Enumerable]::SequenceEqual($before, $after)) {
            return @{ Passed = $false; Detail = 'a bare -Validate run changed the codex config bytes -- Validate implied Apply.' }
        }
        $statuses = Get-ReportedMcpStatuses -Fixture $fixture
        $wrote = @($statuses | Where-Object { $_ -match '=updated$' })
        if ($wrote.Count -gt 0) {
            return @{ Passed = $false; Detail = "a bare -Validate run reported writes: $($wrote -join ', ')." }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        Remove-ReportingFixture -Fixture $fixture
    }
}

# --- Behavior 6: unmanaged host settings and native OAuth fields survive
# -Apply intact, and a no-op second -Apply does not rewrite unchanged files. ---
function Test-PreservesUnmanagedSettingsAndOAuth {
    $fixtureRoot = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-unmanaged-repo-" + [guid]::NewGuid())
    $fixtureProfile = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-unmanaged-profile-" + [guid]::NewGuid())
    $registryDir = Join-Path $fixtureRoot 'registry'
    $claudePath = Join-Path $fixtureProfile '.claude.json'
    $codexPath = Join-Path $fixtureProfile '.codex\config.toml'
    $priorOverlay = $env:AGENTHUB_OVERLAY
    New-Item -ItemType Directory -Path $registryDir, (Split-Path -Parent $codexPath) -Force | Out-Null
    try {
        $env:AGENTHUB_OVERLAY = 'off'
        @{
            schemaVersion = 2
            activeAgents = @(
                @{ id = 'claude'; name = 'Fixture Claude'; status = 'active'; nativePaths = @{ mcpUser = $claudePath } }
                @{ id = 'codex'; name = 'Fixture Codex'; status = 'active'; nativePaths = @{ config = $codexPath } }
            )
            inactiveAgents = @()
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'agents.json') -Encoding UTF8 -NoNewline

        @{
            schemaVersion = 6
            mcpServers = @(
                @{ id = 'sample-server'; transport = 'stdio'; command = 'sample.exe'; args = @('--flag') }
            )
            retiredMcpIds = @('repowise', 'cua-driver')
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'mcps.json') -Encoding UTF8 -NoNewline

        @{
            schemaVersion = 2
            capabilities = @(
                @{ id = 'fixture-cap'; owner = 'test'; capabilityType = 'skills'; canonicalSource = 'packages/does-not-exist' }
            )
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $registryDir 'capabilities.json') -Encoding UTF8 -NoNewline

        $claudeSeed = @{
            oauthAccount = @{ accountUuid = 'synthetic-oauth-uuid'; emailAddress = 'user@example.com' }
            userTheme = 'dark'
            mcpServers = @{
                repowise = @{ type = 'stdio'; command = 'old-repowise.exe'; args = @() }
                'cua-driver' = @{ type = 'stdio'; command = 'old-cua.exe'; args = @() }
            }
        } | ConvertTo-Json -Depth 10
        [IO.File]::WriteAllText($claudePath, $claudeSeed, [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($codexPath, "model = 'gpt-synthetic'`n[features]`nhooks = false`n`n[mcp_servers.cua-driver]`ncommand = 'old-cua.exe'`nargs = []`n", [Text.UTF8Encoding]::new($false))

        $args = @('-Apply', '-RegistryRoot', $fixtureRoot, '-UserProfile', $fixtureProfile)
        $first = Invoke-SyncAgentHub -ExtraArgs $args
        if ($first.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "first -Apply failed: $($first.Output)" }
        }
        $claudeAfter = Get-Content -LiteralPath $claudePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($claudeAfter.oauthAccount.accountUuid -ne 'synthetic-oauth-uuid' -or $claudeAfter.userTheme -ne 'dark') {
            return @{ Passed = $false; Detail = 'Claude unmanaged oauthAccount or userTheme was lost' }
        }
        if ($claudeAfter.mcpServers.PSObject.Properties['repowise'] -or $claudeAfter.mcpServers.PSObject.Properties['cua-driver']) {
            return @{ Passed = $false; Detail = 'retired MCPs (repowise/cua-driver) were not removed from Claude config' }
        }
        $codexAfter = Get-Content -LiteralPath $codexPath -Raw -Encoding UTF8
        if ($codexAfter -notmatch "model = 'gpt-synthetic'" -or $codexAfter -notmatch 'hooks = false') {
            return @{ Passed = $false; Detail = 'Codex unmanaged model/features sections were lost' }
        }
        if ($codexAfter -match '\[mcp_servers\.cua-driver\]') {
            return @{ Passed = $false; Detail = 'retired MCP cua-driver was not removed from Codex config' }
        }
        $claudeBytes1 = [IO.File]::ReadAllBytes($claudePath)
        $codexBytes1 = [IO.File]::ReadAllBytes($codexPath)
        $second = Invoke-SyncAgentHub -ExtraArgs $args
        if ($second.ExitCode -ne 0) {
            return @{ Passed = $false; Detail = "second -Apply failed: $($second.Output)" }
        }
        if (-not [Linq.Enumerable]::SequenceEqual([byte[]]$claudeBytes1, [byte[]][IO.File]::ReadAllBytes($claudePath)) -or
            -not [Linq.Enumerable]::SequenceEqual([byte[]]$codexBytes1, [byte[]][IO.File]::ReadAllBytes($codexPath))) {
            return @{ Passed = $false; Detail = 'second no-op -Apply changed file bytes' }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        if ($null -eq $priorOverlay) { Remove-Item Env:AGENTHUB_OVERLAY -ErrorAction SilentlyContinue }
        else { $env:AGENTHUB_OVERLAY = $priorOverlay }
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $fixtureProfile -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# --- Behavior 7: -Audit preview lists exact target files and owned sections
# without mutating host files, and detects opencode-console blocking hooks. ---
function Test-AuditPreviewAndHookDetection {
    $fixture = New-ReportingFixture
    $priorOverlay = $env:AGENTHUB_OVERLAY
    try {
        $env:AGENTHUB_OVERLAY = 'off'
        $claudeSettings = Join-Path $fixture.Profile '.claude\settings.json'
        $codexHooks = Join-Path $fixture.Profile '.codex\hooks.json'
        New-Item -ItemType Directory -Path (Split-Path -Parent $claudeSettings), (Split-Path -Parent $codexHooks) -Force | Out-Null
        $claudeHookRaw = '{"hooks":{"PreToolUse":[{"command":"opencode-console.exe","onFailure":"block"}]}}'
        $codexHookRaw = '{"hooks":{"SessionStart":[{"command":"opencode-console.exe"}]}}'
        [IO.File]::WriteAllText($claudeSettings, $claudeHookRaw, [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($codexHooks, $codexHookRaw, [Text.UTF8Encoding]::new($false))

        $auditRun = Invoke-SyncAgentHub -ExtraArgs @('-Audit', '-RegistryRoot', $fixture.Root, '-UserProfile', $fixture.Profile)
        if ($auditRun.ExitCode -eq 0) {
            return @{ Passed = $false; Detail = "-Audit exited 0 despite forbidden opencode-console hooks. Output: $($auditRun.Output)" }
        }
        if ($auditRun.Output -notmatch 'forbidden opencode-console hook detected') {
            return @{ Passed = $false; Detail = "-Audit did not report forbidden opencode-console hook validation error. Output: $($auditRun.Output)" }
        }
        if ($auditRun.Output -notmatch 'preview: .+config\.toml \[section=\[mcp_servers\.\*\]\]' -or
            $auditRun.Output -notmatch 'preview: .+factory-mcp\.json \[section=mcpServers\]') {
            return @{ Passed = $false; Detail = "-Audit preview did not list exact files and owned sections. Output: $($auditRun.Output)" }
        }
        if ($auditRun.Output -notmatch 'WARN: opencode-console hook detected in .+settings\.json \(blocking=True\)' -or
            $auditRun.Output -notmatch 'WARN: opencode-console hook detected in .+hooks\.json \(blocking=False\)') {
            return @{ Passed = $false; Detail = "-Audit did not detect opencode-console hooks. Output: $($auditRun.Output)" }
        }
        if ([IO.File]::ReadAllText($claudeSettings) -cne $claudeHookRaw -or [IO.File]::ReadAllText($codexHooks) -cne $codexHookRaw) {
            return @{ Passed = $false; Detail = '-Audit mutated unmanaged hook config files' }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        if ($null -eq $priorOverlay) { Remove-Item Env:AGENTHUB_OVERLAY -ErrorAction SilentlyContinue }
        else { $env:AGENTHUB_OVERLAY = $priorOverlay }
        Remove-ReportingFixture -Fixture $fixture
    }
}

# --- Behavior 8: unknown schemaVersion in overlay.json or registry fails
# loudly BEFORE creating state directories or mutating any host config. ---
function Test-UnknownSchemaVersionFailsBeforeMutation {
    $fixture = New-ReportingFixture
    $badOverlay = Join-Path $env:AGENTHUB_TEST_SCRATCH ("agenthub-badschema-overlay-" + [guid]::NewGuid())
    $priorOverlay = $env:AGENTHUB_OVERLAY
    try {
        New-Item -ItemType Directory -Path $badOverlay -Force | Out-Null
        '{"schemaVersion":99,"id":"bad","enabledCapabilityIds":[]}' | Set-Content -LiteralPath (Join-Path $badOverlay 'overlay.json') -Encoding UTF8 -NoNewline
        $codexConfig = Join-Path $fixture.Profile 'config.toml'
        $before = [IO.File]::ReadAllBytes($codexConfig)

        $env:AGENTHUB_OVERLAY = $badOverlay
        $run = Invoke-SyncAgentHub -ExtraArgs $fixture.Args
        if ($run.ExitCode -eq 0) {
            return @{ Passed = $false; Detail = 'unknown overlay schemaVersion=99 exited 0' }
        }
        if ($run.Output -notmatch 'Unsupported schemaVersion') {
            return @{ Passed = $false; Detail = "unknown overlay schemaVersion did not explain why it failed: $($run.Output)" }
        }
        if (-not [Linq.Enumerable]::SequenceEqual([byte[]]$before, [byte[]][IO.File]::ReadAllBytes($codexConfig))) {
            return @{ Passed = $false; Detail = 'host config was mutated despite unknown overlay schemaVersion' }
        }
        if (Test-Path -LiteralPath (Split-Path -Parent $fixture.DriftPath)) {
            return @{ Passed = $false; Detail = 'state directory was created before overlay schemaVersion failure' }
        }

        # Also test unknown registry schemaVersion with overlay off.
        $env:AGENTHUB_OVERLAY = 'off'
        '{"schemaVersion":999,"mcpServers":[{"id":"s","transport":"stdio","command":"s.exe","args":[]}]}' | Set-Content -LiteralPath (Join-Path $fixture.Root 'registry\mcps.json') -Encoding UTF8 -NoNewline
        $regRun = Invoke-SyncAgentHub -ExtraArgs $fixture.Args
        if ($regRun.ExitCode -eq 0 -or $regRun.Output -notmatch 'Unsupported schemaVersion') {
            return @{ Passed = $false; Detail = "unknown registry schemaVersion=999 did not fail loudly: $($regRun.Output)" }
        }
        if (-not [Linq.Enumerable]::SequenceEqual([byte[]]$before, [byte[]][IO.File]::ReadAllBytes($codexConfig))) {
            return @{ Passed = $false; Detail = 'host config was mutated despite unknown registry schemaVersion' }
        }
        return @{ Passed = $true; Detail = $null }
    } finally {
        if ($null -eq $priorOverlay) { Remove-Item Env:AGENTHUB_OVERLAY -ErrorAction SilentlyContinue }
        else { $env:AGENTHUB_OVERLAY = $priorOverlay }
        Remove-Item -LiteralPath $badOverlay -Recurse -Force -ErrorAction SilentlyContinue
        Remove-ReportingFixture -Fixture $fixture
    }
}

$r1 = Test-SecondApplyMakesNoFurtherChanges
Report 'second consecutive -Apply -Prune against the same synthetic host makes no further byte changes' $r1.Passed $r1.Detail

$r2 = Test-NoOpApplyReportsUnchanged
Report 'a no-op second -Apply reports mcp=unchanged on both the drift report and the console' $r2.Passed $r2.Detail

$r3 = Test-RealChangeStillReportsUpdated
Report 'a first -Apply that genuinely writes new config still reports mcp=updated' $r3.Passed $r3.Detail

$r4 = Test-CodexEnvironmentHttpHeaders
Report 'Codex remote MCP sync writes env_http_headers without resolving the secret' $r4.Passed $r4.Detail

$r5 = Test-ValidateAloneDoesNotWrite
Report '-Validate without -Apply leaves host config bytes unchanged and reports no writes' $r5.Passed $r5.Detail

$r6 = Test-PreservesUnmanagedSettingsAndOAuth
Report 'unmanaged settings and OAuth fields survive -Apply, retired MCPs stay pruned, and no-op second apply is byte-identical' $r6.Passed $r6.Detail

$r7 = Test-AuditPreviewAndHookDetection
Report '-Audit preview lists exact target files and owned sections and detects opencode-console blocking hooks' $r7.Passed $r7.Detail

$r8 = Test-UnknownSchemaVersionFailsBeforeMutation
Report 'unknown schemaVersion in overlay.json or registry fails loudly before any state or host mutation' $r8.Passed $r8.Detail

$reported = 8
if ($failures.Count -gt 0) {
    Write-Host "RESULT: $($failures.Count) failed, $($reported - $failures.Count) passed" -ForegroundColor Red
    exit 1
}
Write-Host "RESULT: $reported passed, 0 failed" -ForegroundColor Green
exit 0
