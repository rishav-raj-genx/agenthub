<#
.SYNOPSIS
Verifies installed OpenCode Browse (`browse`) and BrowserSkill (`bsk`) versions,
BIND-04 non-activating settings, `BSK_AUTO_START=0` / foreground daemon readiness,
and explicit profile bindings from an overlay routing table.

.DESCRIPTION
Portable verification script for public AgentHub. Never embeds personal profile IDs,
never silently substitutes browsers, never auto-starts a daemon inside a Job Object,
and never prints cookies, auth tokens, headers, or tab contents.
#>
[CmdletBinding()]
param(
  [string]$RoutingPath,
  [string]$Profile,
  [switch]$Json,
  [switch]$SkipBrowse,
  [switch]$SkipBsk
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-RoutingFile([string]$ExplicitPath) {
  if ($ExplicitPath) {
    if (Test-Path -LiteralPath $ExplicitPath -PathType Leaf) { return (Resolve-Path -LiteralPath $ExplicitPath).Path }
    throw "Routing file not found: $ExplicitPath"
  }
  if ($env:AGENTHUB_BROWSER_ROUTING -and (Test-Path -LiteralPath $env:AGENTHUB_BROWSER_ROUTING -PathType Leaf)) {
    return (Resolve-Path -LiteralPath $env:AGENTHUB_BROWSER_ROUTING).Path
  }
  if ($env:AGENTHUB_OVERLAY -and $env:AGENTHUB_OVERLAY -ne 'off') {
    $ov = $env:AGENTHUB_OVERLAY
    $candidates = if (Test-Path -LiteralPath $ov -PathType Container) {
      @(
        (Join-Path $ov 'guidance\fleet-browser\routing.json'),
        (Join-Path $ov 'routing.json')
      )
    } else {
      @((Join-Path (Split-Path -Parent $ov) 'guidance\fleet-browser\routing.json'))
    }
    foreach ($c in $candidates) {
      if (Test-Path -LiteralPath $c -PathType Leaf) { return (Resolve-Path -LiteralPath $c).Path }
    }
  }
  return $null
}

function Invoke-CliCapture([string]$Command, [string[]]$Arguments, [hashtable]$ExtraEnv = @{}) {
  $cmdInfo = Get-Command $Command -ErrorAction SilentlyContinue
  if (-not $cmdInfo) {
    return [pscustomobject]@{ Found = $false; ExitCode = 127; StdOut = ''; StdErr = "command not found: $Command" }
  }
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $cmdInfo.Source
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.Arguments = ($Arguments | ForEach-Object {
    if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
  }) -join ' '
  foreach ($k in $ExtraEnv.Keys) {
    if ($null -eq $ExtraEnv[$k]) {
      $psi.EnvironmentVariables.Remove($k) | Out-Null
    } else {
      $psi.EnvironmentVariables[$k] = [string]$ExtraEnv[$k]
    }
  }
  $proc = [System.Diagnostics.Process]::new()
  $proc.StartInfo = $psi
  try {
    [void]$proc.Start()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    if (-not $proc.WaitForExit(15000)) {
      try { $proc.Kill() } catch {}
      return [pscustomobject]@{ Found = $true; ExitCode = 124; StdOut = ''; StdErr = 'timeout after 15s' }
    }
    return [pscustomobject]@{
      Found = $true
      ExitCode = $proc.ExitCode
      StdOut = $outTask.GetAwaiter().GetResult().Trim()
      StdErr = $errTask.GetAwaiter().GetResult().Trim()
    }
  } finally {
    $proc.Dispose()
  }
}

function ConvertFrom-RoutingObject($RawObj) {
  if ($RawObj.PSObject.Properties['schemaVersion']) {
    if ([int]$RawObj.schemaVersion -ne 1) {
      throw "Unsupported routing schemaVersion: $($RawObj.schemaVersion)"
    }
  }
  $source = if ($RawObj.PSObject.Properties['profiles'] -and $RawObj.profiles) { $RawObj.profiles } else { $RawObj }
  $profiles = @()
  foreach ($prop in $source.PSObject.Properties) {
    $v = $prop.Value
    if ($null -eq $v -or $v -is [string] -or $v -is [ValueType]) { continue }
    $hasBrowse = $v.PSObject.Properties['browse_id']
    $hasBsk = $v.PSObject.Properties['instance_id']
    if (-not $hasBrowse -and -not $hasBsk) { continue }
    $profiles += [pscustomobject]@{
      key = $prop.Name
      browser = if ($v.PSObject.Properties['browser'] -and $v.browser) { [string]$v.browser } else { $prop.Name }
      account = if ($v.PSObject.Properties['account']) { [string]$v.account } else { $null }
      browse_id = if ($hasBrowse) { [string]$v.browse_id } else { $null }
      instance_id = if ($hasBsk) { [string]$v.instance_id } else { $null }
    }
  }
  return $profiles
}

$expectedBrowseSettings = [ordered]@{
  window = 'separate'
  grouping = 'session'
  groupCollapse = 'auto'
  humanInput = 'on'
  muteTabs = 'off'
  handoffNotifications = 'always'
}

$allowFgSet = [bool]($env:OPENCODE_BROWSER_ALLOW_FOREGROUND -and $env:OPENCODE_BROWSER_ALLOW_FOREGROUND -notin @('0','false','off','no'))
$bskAutoStartVal = if ($null -eq $env:BSK_AUTO_START) { 'unset' } elseif ($env:BSK_AUTO_START -eq '0') { '0' } else { 'non-zero' }

# 1. Probe browse (OpenCode Browse)
$browseInfo = [ordered]@{
  status = 'NOT CHECKED'
  installed = $false
  version = $null
  autoUpdateMode = $null
  relayConnected = $null
  connectedBrowserIds = @()
  settingsDrift = @()
  allowForegroundEnvSet = $allowFgSet
}
if (-not $SkipBrowse) {
  $bv = Invoke-CliCapture 'browse' @('--version')
  if ($bv.Found) {
    $browseInfo.installed = $true
    $browseInfo.version = ($bv.StdOut -split "`r?`n")[0].Trim()
    $bs = Invoke-CliCapture 'browse' @('status', '--json')
    if ($bs.ExitCode -eq 0 -and $bs.StdOut) {
      try {
        $parsed = $bs.StdOut | ConvertFrom-Json
        $browseInfo.relayConnected = [bool]$parsed.connected
        if ($parsed.autoUpdate -and $parsed.autoUpdate.PSObject.Properties['effective']) {
          $browseInfo.autoUpdateMode = [string]$parsed.autoUpdate.effective
        }
        $list = @()
        if ($parsed.extension -and $parsed.extension.PSObject.Properties['browsers']) {
          $list = @($parsed.extension.browsers)
        } elseif ($parsed.PSObject.Properties['browsers']) {
          $list = @($parsed.browsers)
        }
        $browseInfo.connectedBrowserIds = @($list | Where-Object { $_.connected -ne $false } | ForEach-Object { [string]$_.id })
        $browseInfo.status = if ($browseInfo.relayConnected) { 'PASS' } else { 'BLOCKED' }
      } catch {
        $browseInfo.status = 'FAIL'
      }
    } else {
      $browseInfo.status = 'BLOCKED'
    }

    $bset = Invoke-CliCapture 'browse' @('settings', '--json', '{}')
    if ($bset.ExitCode -eq 0 -and $bset.StdOut) {
      try {
        $sp = ($bset.StdOut | ConvertFrom-Json).settings
        $drift = @()
        foreach ($k in $expectedBrowseSettings.Keys) {
          $actual = if ($sp -and $sp.PSObject.Properties[$k]) { [string]$sp.$k.effective } else { $null }
          if ($actual -ne $expectedBrowseSettings[$k]) {
            $drift += [pscustomobject]@{ setting = $k; expected = $expectedBrowseSettings[$k]; actual = $actual }
          }
        }
        $browseInfo.settingsDrift = $drift
      } catch {}
    }
  } else {
    $browseInfo.status = 'FAIL'
  }
}

# 2. Probe bsk (BrowserSkill) with BSK_AUTO_START=0 (never spawn daemon inside Job Object)
$bskInfo = [ordered]@{
  status = 'NOT CHECKED'
  installed = $false
  version = $null
  daemonReady = $false
  bskAutoStartEnv = $bskAutoStartVal
  connectedInstances = @()
  remediation = $null
}
if (-not $SkipBsk) {
  $kv = Invoke-CliCapture 'bsk' @('--version') @{ BSK_AUTO_START = '0' }
  if ($kv.Found) {
    $bskInfo.installed = $true
    $bskInfo.version = ($kv.StdOut -split "`r?`n")[0].Trim()
    $ks = Invoke-CliCapture 'bsk' @('status', '--json') @{ BSK_AUTO_START = '0' }
    if ($ks.ExitCode -eq 0) {
      $bskInfo.daemonReady = $true
      $kb = Invoke-CliCapture 'bsk' @('browsers', '--json') @{ BSK_AUTO_START = '0' }
      if ($kb.ExitCode -eq 0 -and $kb.StdOut) {
        try {
          $arr = @($kb.StdOut | ConvertFrom-Json)
          $bskInfo.connectedInstances = @($arr | ForEach-Object {
            [pscustomobject]@{
              instance_id = [string]$_.instance_id
              browser_name = if ($_.PSObject.Properties['browser_name']) { [string]$_.browser_name } else { $null }
              unresponsive = [bool]($_.PSObject.Properties['unresponsive'] -and $_.unresponsive)
              version_skew = [bool]($_.PSObject.Properties['version_skew'] -and $_.version_skew)
            }
          })
          $bskInfo.status = 'PASS'
        } catch {
          $bskInfo.status = 'FAIL'
        }
      } else {
        $bskInfo.status = 'FAIL'
      }
    } else {
      $bskInfo.status = 'BLOCKED'
      $bskInfo.remediation = 'Start a capability-invoked foreground daemon outside host Job Objects (no scheduled task): `bsk daemon start --foreground` with the same BSK_HOME/OS user, then run clients with `BSK_AUTO_START=0`.'
    }
  } else {
    $bskInfo.status = 'FAIL'
  }
}

# 3. Evaluate explicit profile bindings from routing table (if supplied)
$resolvedRouting = Resolve-RoutingFile -ExplicitPath $RoutingPath
$bindingResults = @()
if ($resolvedRouting) {
  $routingObj = Get-Content -LiteralPath $resolvedRouting -Raw -Encoding utf8 | ConvertFrom-Json
  $profiles = @(ConvertFrom-RoutingObject $routingObj)
  if ($Profile) {
    $profiles = @($profiles | Where-Object { $_.key -eq $Profile -or $_.account -eq $Profile -or $_.browse_id -eq $Profile -or $_.instance_id -eq $Profile })
  }
  foreach ($p in $profiles) {
    $browseVerdict = if ($SkipBrowse -or -not $p.browse_id) {
      'NOT CHECKED'
    } elseif (-not $browseInfo.installed) {
      'FAIL'
    } elseif ($browseInfo.connectedBrowserIds -contains $p.browse_id) {
      'PASS'
    } else {
      'BLOCKED'
    }

    $bskVerdict = if ($SkipBsk -or -not $p.instance_id) {
      'NOT CHECKED'
    } elseif (-not $bskInfo.installed) {
      'FAIL'
    } elseif (-not $bskInfo.daemonReady) {
      'BLOCKED'
    } else {
      $hit = $bskInfo.connectedInstances | Where-Object { $_.instance_id -eq $p.instance_id } | Select-Object -First 1
      if ($hit -and -not $hit.unresponsive -and -not $hit.version_skew) { 'PASS' } elseif ($hit) { 'FAIL' } else { 'BLOCKED' }
    }

    $bindingResults += [pscustomobject]@{
      profile = $p.key
      browser = $p.browser
      browse_id = $p.browse_id
      browse_status = $browseVerdict
      bsk_instance_id = $p.instance_id
      bsk_status = $bskVerdict
    }
  }
}

$overall = if ($allowFgSet) {
  'FAIL'
} elseif ($browseInfo.status -eq 'FAIL' -or $bskInfo.status -eq 'FAIL') {
  'FAIL'
} elseif (@($browseInfo.settingsDrift).Count -gt 0) {
  'DRIFT'
} elseif ($browseInfo.status -eq 'BLOCKED' -or $bskInfo.status -eq 'BLOCKED' -or ($bindingResults | Where-Object { $_.browse_status -eq 'BLOCKED' -or $_.bsk_status -eq 'BLOCKED' })) {
  'BLOCKED'
} else {
  'PASS'
}

$report = [pscustomobject]@{
  checkedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
  overall = $overall
  routingLoaded = [bool]$resolvedRouting
  browse = $browseInfo
  bsk = $bskInfo
  bindings = $bindingResults
}

if ($Json) {
  $report | ConvertTo-Json -Depth 6
} else {
  Write-Output "Browser Binding Check: $overall"
  Write-Output ("  browse: {0} (version={1}, relayConnected={2}, autoUpdate={3}, allowForegroundEnvSet={4}, settingsDrift={5})" -f `
    $browseInfo.status, $browseInfo.version, $browseInfo.relayConnected, $browseInfo.autoUpdateMode, $browseInfo.allowForegroundEnvSet, @($browseInfo.settingsDrift).Count)
  Write-Output ("  bsk:    {0} (version={1}, daemonReady={2}, BSK_AUTO_START={3})" -f `
    $bskInfo.status, $bskInfo.version, $bskInfo.daemonReady, $bskInfo.bskAutoStartEnv)
  if ($bskInfo.remediation) {
    Write-Output "    remediation: $($bskInfo.remediation)"
  }
  if ($bindingResults.Count -gt 0) {
    Write-Output '  bindings:'
    foreach ($b in $bindingResults) {
      Write-Output ("    - {0} ({1}): browse={2} [{3}] | bsk={4} [{5}]" -f $b.profile, $b.browser, $b.browse_status, $b.browse_id, $b.bsk_status, $b.bsk_instance_id)
    }
  } else {
    Write-Output '  bindings: NOT CHECKED (pass -RoutingPath or set AGENTHUB_OVERLAY / AGENTHUB_BROWSER_ROUTING)'
  }
}

if ($overall -eq 'FAIL') { exit 1 }
if ($overall -eq 'DRIFT') { exit 4 }
exit 0
