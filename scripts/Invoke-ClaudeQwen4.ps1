# Opt-in Claude Code session through the AgentHub Anthropic-compatible gateway.
# Gateway and model come from registry/inference-providers.json plus the private overlay.
# The Qwen4 backend must be available before invoking this launcher.
# Use Claude Code's bearer-token variable for the gateway virtual key.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib\RegistryOverlay.ps1')
$spec = Read-AgentHubRegistryDocument -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -Name 'inference-providers.json'
$provider = $spec.provider
$model = @($spec.models)[0]
if (([uri]$provider.baseUrl).Host.EndsWith('.invalid')) {
    throw 'No gateway is configured. Point AGENTHUB_OVERLAY at an overlay with privacy/inference-providers.json.'
}

$names = @('ANTHROPIC_BASE_URL', 'ANTHROPIC_API_KEY', 'ANTHROPIC_AUTH_TOKEN', 'CLAUDE_CODE_MAX_CONTEXT_TOKENS', 'CLAUDE_CODE_MAX_OUTPUT_TOKENS')
$previous = @{}
foreach ($name in $names) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    $key = [Environment]::GetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', 'User')
    if (-not $key) { $key = [Environment]::GetEnvironmentVariable('AGENTHUB_INFERENCE_KEY', 'Process') }
    if (-not $key) { throw 'AGENTHUB_INFERENCE_KEY is not available in the user or process environment.' }
    $env:ANTHROPIC_BASE_URL = $provider.anthropicBaseUrl
    Remove-Item Env:ANTHROPIC_API_KEY -ErrorAction SilentlyContinue
    $env:ANTHROPIC_AUTH_TOKEN = $key
    $env:CLAUDE_CODE_MAX_CONTEXT_TOKENS = [string]$model.maxInputTokens
    $env:CLAUDE_CODE_MAX_OUTPUT_TOKENS = [string]$model.maxOutputTokens
    & claude --bare --model $model.id --effort $model.reasoning.default @args
    exit $LASTEXITCODE
}
finally {
    foreach ($name in $names) {
        [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
    }
}
