# Opt-in Codex CLI session through the AgentHub Responses-compatible gateway (Qwen4).
# This profile keeps the user's normal CODEX_HOME, plugins, and model default intact.
# Gateway and model come from registry/inference-providers.json plus the private overlay.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib\RegistryOverlay.ps1')
$spec = Read-AgentHubRegistryDocument -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -Name 'inference-providers.json'
$provider = $spec.provider
$model = @($spec.models)[0]
if (([uri]$provider.baseUrl).Host.EndsWith('.invalid')) {
    throw 'No gateway is configured. Point AGENTHUB_OVERLAY at an overlay with privacy/inference-providers.json.'
}

$profileHome = Join-Path $env:LOCALAPPDATA 'AgentHub\codex-qwen4'
$legacyHome = Join-Path $env:LOCALAPPDATA 'AgentHub\codex-inkling'
$configPath = Join-Path $profileHome 'config.toml'
$expectedConfig = @"
model = "$($model.id)"
model_reasoning_effort = "$($model.reasoning.default)"
model_provider = "agenthub-qwen4"
model_context_window = $($model.contextWindow)
model_auto_compact_token_limit = $($model.maxInputTokens - $model.maxOutputTokens)

[model_providers.agenthub-qwen4]
name = "AgentHub Qwen4 Gateway"
base_url = "$($provider.baseUrl)"
env_key = "AGENTHUB_INFERENCE_KEY"
wire_api = "responses"

[windows]
sandbox = "mxc"
"@
$expectedConfig = $expectedConfig.Trim() + [Environment]::NewLine
# Earlier Qwen4 profiles are safe to upgrade in place. Without the [windows] sandbox, `codex exec`
# on Windows rejects every shell command, so the model cannot read or edit anything.
$noSandbox = $expectedConfig -replace '\r?\n\[windows\]\r?\nsandbox = "mxc"', ''
$noLimits = $noSandbox -replace '(?m)^model_(context_window|auto_compact_token_limit) = \d+\r?\n', ''
$priorConfigs = @($noSandbox, $noLimits) | ForEach-Object { $_.Replace("`r`n", "`n").Trim() }
# The retired Inkling profile, with its model name masked so any retired model matches.
$legacyConfig = @"
model = "retired"
model_reasoning_effort = "medium"
model_provider = "agenthub-inkling"

[model_providers.agenthub-inkling]
name = "AgentHub Inkling Gateway"
base_url = "$($provider.baseUrl)"
env_key = "AGENTHUB_INFERENCE_KEY"
wire_api = "responses"
"@
$legacyNorm = $legacyConfig.Replace("`r`n", "`n").Trim()
function Test-RetiredProfile([string]$Normalized) {
    return ($Normalized -creplace '\Amodel = "[^"\r\n]*"', 'model = "retired"') -ceq $legacyNorm
}

$key = [Environment]::GetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', 'User')
if (-not $key) { $key = [Environment]::GetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', 'Process') }
if (-not $key) { throw 'AGENTHUB_INFERENCE_KEY is not available in the user or process environment.' }

if (-not (Test-Path -LiteralPath $profileHome -PathType Container)) {
    New-Item -ItemType Directory -Path $profileHome -Force | Out-Null
}
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    $existingConfig = [IO.File]::ReadAllText($configPath)
    $normExisting = $existingConfig.Replace("`r`n", "`n").Trim()
    if ($normExisting -cne $expectedConfig.Replace("`r`n", "`n").Trim()) {
        if ((Test-RetiredProfile $normExisting) -or $priorConfigs -ccontains $normExisting) {
            # Migrate the known retired Inkling profile to the Qwen4 profile.
            [IO.File]::WriteAllText($configPath, $expectedConfig, [Text.UTF8Encoding]::new($false))
        } else {
            throw "Isolated Codex Qwen4 profile has unexpected config and was left unchanged: $configPath"
        }
    }
} else {
    $migrated = $false
    $legacyPath = Join-Path $legacyHome 'config.toml'
    if (Test-Path -LiteralPath $legacyPath -PathType Leaf) {
        $normLegacy = ([IO.File]::ReadAllText($legacyPath)).Replace("`r`n", "`n").Trim()
        if ((Test-RetiredProfile $normLegacy) -or $normLegacy -ceq $expectedConfig.Replace("`r`n", "`n").Trim()) {
            $migrated = $true
        }
    }
    [IO.File]::WriteAllText($configPath, $expectedConfig, [Text.UTF8Encoding]::new($false))
    if ($migrated) { Remove-Item -LiteralPath $legacyHome -Recurse -Force }
}

$previousCodeXHome = [Environment]::GetEnvironmentVariable('CODEX_HOME', 'Process')
$previousKey = [Environment]::GetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', 'Process')
try {
    $env:CODEX_HOME = $profileHome
    $env:AGENTHUB_INFERENCE_KEY = $key
    & codex exec --ephemeral @args
    exit $LASTEXITCODE
}
finally {
    [Environment]::SetEnvironmentVariable('CODEX_HOME', $previousCodeXHome, 'Process')
    [Environment]::SetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', $previousKey, 'Process')
}
