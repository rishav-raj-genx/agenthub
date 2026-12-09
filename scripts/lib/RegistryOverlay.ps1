#Requires -Version 5.1
<#
.SYNOPSIS
    Applies maintainer-specific registry rows from the private overlay.

Public registry files carry neutral, synthetic rows. A maintainer keeps their real
rows in the private overlay as privacy/<registry file name>, and the loaders merge
them over the public document:

  repo-standard.json     the overlay may replace fleetRoot, excluded and repos
  mobile-scope.json      overlay products are appended to products
  mcps.json              overlay mcpServers rows are merged by id
  native-connectors.json overlay managedMarketplaces rows are merged by hostId + name
  inference-providers.json
                         the overlay may replace provider, models and legacyProviderIds

With no overlay (a stranger's clone, CI, AGENTHUB_OVERLAY=off) the public document
is returned unchanged. A listed property in an overlay row replaces the public
property of the same name.
#>

. (Join-Path $PSScriptRoot 'CapabilityGraph.ps1')

$script:AgentHubRegistryOverlayRules = @{
    'repo-standard.json'       = @{ Replace = @('fleetRoot', 'excluded', 'repos'); SupportedVersions = @(1, 2) }
    'mobile-scope.json'        = @{ Append = @{ Property = 'products'; Key = @('productId') }; SupportedVersions = @(1) }
    'mcps.json'                = @{ Merge = @{ Property = 'mcpServers'; Key = @('id') }; SupportedVersions = @(1, 2, 3, 4, 5, 6) }
    'native-connectors.json'   = @{ Merge = @{ Property = 'managedMarketplaces'; Key = @('hostId', 'name') }; SupportedVersions = @(1) }
    'inference-providers.json' = @{ Replace = @('provider', 'models', 'legacyProviderIds'); SupportedVersions = @(1) }
}

function Get-AgentHubRegistryOverlayPath {
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Name
    )
    $overlayRoot = Get-AgentHubOverlayRoot -RepositoryRoot $RepositoryRoot
    if (-not $overlayRoot) { return $null }
    $path = Join-Path $overlayRoot (Join-Path 'privacy' $Name)
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    return $null
}

function Set-AgentHubRegistryProperty {
    param([Parameter(Mandatory)]$Target, [Parameter(Mandatory)][string]$Name, $Value)
    if ($Target.PSObject.Properties[$Name]) { $Target.$Name = $Value }
    else { $Target | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Merge-AgentHubRegistryOverlay {
    <#
    Returns $Document with the overlay rows for registry file $Name applied. The
    overlay file is read only when it exists. $Document is modified in place.
    #>
    param(
        [AllowNull()][Parameter(Mandatory)]$Document,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )
    if ($null -eq $Document) { return $Document }
    $rule = $script:AgentHubRegistryOverlayRules[$Name]
    if (-not $rule) { return $Document }
    if ($rule['SupportedVersions']) {
        Assert-AgentHubSchemaVersion -Document $Document -DocumentName $Name -SupportedVersions $rule['SupportedVersions'] -AllowMissing
    }
    $path = Get-AgentHubRegistryOverlayPath -RepositoryRoot $RepositoryRoot -Name $Name
    if (-not $path) { return $Document }
    $extra = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rule['SupportedVersions']) {
        Assert-AgentHubSchemaVersion -Document $extra -DocumentName $path -SupportedVersions $rule['SupportedVersions'] -AllowMissing
    }

    if ($rule['Replace']) {
        foreach ($property in $rule['Replace']) {
            if ($extra.PSObject.Properties[$property]) {
                Set-AgentHubRegistryProperty -Target $Document -Name $property -Value $extra.$property
            }
        }
    }
    $listRule = if ($rule['Append']) { $rule['Append'] } else { $rule['Merge'] }
    if ($listRule) {
        $property = [string]$listRule.Property
        $keys = @($listRule.Key)
        $rows = @(); if ($Document.PSObject.Properties[$property]) { $rows = @($Document.$property) }
        $incoming = @(); if ($extra.PSObject.Properties[$property]) { $incoming = @($extra.$property) }
        foreach ($row in $incoming) {
            $existing = @($rows | Where-Object {
                $candidate = $_
                -not ($keys | Where-Object { [string]$candidate.$_ -ne [string]$row.$_ })
            })
            if ($existing.Count -gt 0 -and $rule['Append']) {
                throw "Overlay $Name repeats $property row '$(($keys | ForEach-Object { $row.$_ }) -join '/')'; overlay rows must be new."
            }
            if ($existing.Count -gt 0) {
                foreach ($field in $row.PSObject.Properties) {
                    Set-AgentHubRegistryProperty -Target $existing[0] -Name $field.Name -Value $field.Value
                }
            } else {
                $rows += $row
            }
        }
        Set-AgentHubRegistryProperty -Target $Document -Name $property -Value @($rows)
    }
    return $Document
}

function Read-AgentHubRegistryDocument {
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Name
    )
    $path = Join-Path (Join-Path $RepositoryRoot 'registry') $Name
    $document = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    return Merge-AgentHubRegistryOverlay -Document $document -Name $Name -RepositoryRoot $RepositoryRoot
}
