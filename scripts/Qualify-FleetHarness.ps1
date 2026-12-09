#Requires -Version 5.1
<#
.SYNOPSIS
Common native-first fleet qualification harness, mode-boundary guard, durable
handoff validator, docs/search citation checker, scoped service checker, and
workflow-readiness manifest validator.

.DESCRIPTION
Provides reusable, deterministic qualification contracts for coding-agent fleets:
  - 4-layer separation: host/harness, inference route, callable tool adapter,
    and execution OS/environment.
  - Independent evaluation of approval autonomy vs OS input isolation.
  - Native-first capability selection: shared adapters require a documented
    demonstrated gap on the native path; evaluation-only hosts are excluded
    from the operational fleet.
  - Reusable versioned fixture recipes across 8 domains (engineering,
    docs/search, task-service, auth/model, existing-profile browser,
    isolated QA, desktop, remote).
  - PLAN / DRAFT / APPLY mode boundary enforcement with a fake effect recorder.
  - Durable cross-host handoff/checkpoint schema and stale-fact revalidation.
  - Bounded delegate manifest checks.
  - Synthetic primary-source docs/search citation validation.
  - Synthetic scoped service (GitHub/Linear) tenant, account, write, and
    duplicate-replay boundary validation.
  - Opt-in workflow-readiness manifest validation (no startup auto-run, no
    live side effects in readiness probes).

Zero live sends, merges, purchases, renewals, or schedule creation occur here.
Can be dot-sourced by tests or run directly with -SelfTest or -ManifestPath.
#>
[CmdletBinding()]
param(
    [switch]$SelfTest,
    [string]$ManifestPath,
    [switch]$AsJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:DeliveryClasses = @(
    'Native',
    'Shared adapter',
    'Remote execution',
    'Explicit handoff',
    'Unsupported',
    'Unknown'
)

$script:AuthorityModes = @('PLAN', 'DRAFT', 'APPLY')

$script:ModeRank = @{
    PLAN  = 0
    DRAFT = 1
    APPLY = 2
}

$script:InputIsolationLevels = @(
    'background-non-activating',
    'isolated-headless',
    'remote-dedicated',
    'foreground-exclusive',
    'unknown'
)

$script:ApprovalPresetNames = @(
    'interactive',
    'repo-autonomous',
    'bypassPermissions',
    'always-approve',
    'Turbo',
    'allow-all'
)

function Test-HarnessHasProperty {
    param(
        [Parameter(Mandatory = $false)]$Object,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -eq $Object) { return $false }
    if ($Object -is [System.Collections.IDictionary]) {
        return [bool]$Object.Contains($Name)
    }
    return ($null -ne $Object.PSObject.Properties[$Name])
}

function Get-HarnessProperty {
    param(
        [Parameter(Mandatory = $false)]$Object,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -ne $prop) { return $prop.Value }
    return $null
}

function Test-HarnessNonEmptyString {
    param($Value)
    return ($Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value))
}

function Get-FleetQualificationRecipes {
    <#
    .SYNOPSIS
    Returns the reusable versioned fixture schemas/recipes for the 8 standard
    qualification domains.
    #>
    [CmdletBinding()]
    param()

    return [ordered]@{
        schemaVersion = 1
        deliveryClasses = @($script:DeliveryClasses)
        layers = @('hostHarness', 'inferenceRoute', 'callableAdapter', 'executionEnvironment')
        recipes = @(
            [ordered]@{
                id = 'engineering'
                schemaVersion = 1
                summary = 'Synthetic repo edit, focused test, and diff verification without local heavy builds.'
                requiredLayers = @('hostHarness', 'inferenceRoute', 'executionEnvironment')
                defaultMode = 'DRAFT'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('diff', 'focusedTestOutput', 'exitCode')
            },
            [ordered]@{
                id = 'docs/search'
                schemaVersion = 1
                summary = 'Primary-source discovery and citation verification rejecting empty, mismatched, or marketing-only hits.'
                requiredLayers = @('hostHarness', 'inferenceRoute', 'callableAdapter')
                defaultMode = 'PLAN'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('query', 'citations', 'sourceType', 'excerpt')
            },
            [ordered]@{
                id = 'task-service'
                schemaVersion = 1
                summary = 'Scoped issue/PR service checks enforcing tenant, account, mode, and idempotent replay guards.'
                requiredLayers = @('hostHarness', 'callableAdapter')
                defaultMode = 'PLAN'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('tenant', 'account', 'mode', 'idempotencyKey', 'effectLog')
            },
            [ordered]@{
                id = 'auth/model'
                schemaVersion = 1
                summary = 'Native login preservation, explicit funding class, and no automatic paid fallback.'
                requiredLayers = @('hostHarness', 'inferenceRoute')
                defaultMode = 'PLAN'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('authProfile', 'fundingClass', 'modelRevision', 'fallbackBlocked')
            },
            [ordered]@{
                id = 'existing-profile browser'
                schemaVersion = 1
                summary = 'Native-first signed-in browser check with explicit owned-tab and non-activating isolation.'
                requiredLayers = @('hostHarness', 'callableAdapter', 'executionEnvironment')
                defaultMode = 'PLAN'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('deliveryClass', 'inputIsolation', 'ownedTabId', 'focusPreserved')
            },
            [ordered]@{
                id = 'isolated QA'
                schemaVersion = 1
                summary = 'Headless or remote isolated browser QA on synthetic fixtures with zero personal profiles.'
                requiredLayers = @('hostHarness', 'callableAdapter', 'executionEnvironment')
                defaultMode = 'DRAFT'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('isolatedProfile', 'syntheticUrl', 'screenshotHash')
            },
            [ordered]@{
                id = 'desktop'
                schemaVersion = 1
                summary = 'Background read-only desktop accessibility check failing closed on foreground activation.'
                requiredLayers = @('hostHarness', 'callableAdapter', 'executionEnvironment')
                defaultMode = 'PLAN'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('deliveryClass', 'inputIsolation', 'foregroundBlocked')
            },
            [ordered]@{
                id = 'remote'
                schemaVersion = 1
                summary = 'Bounded remote sandbox execution with owner/run metadata, artifact hash, and teardown check.'
                requiredLayers = @('hostHarness', 'executionEnvironment')
                defaultMode = 'APPLY'
                allowsLiveSideEffects = $false
                requiredArtifacts = @('sandboxId', 'ownerMetadata', 'artifactSha256', 'teardownVerified')
            }
        )
    }
}

function Test-FleetQualificationEntry {
    <#
    .SYNOPSIS
    Validates a single 4-layer fleet qualification entry, enforcing:
      - Clean separation of hostHarness, inferenceRoute, callableAdapter, executionEnvironment
      - Valid delivery classification
      - Independent approvalAutonomy and inputIsolation (approval presets never imply isolation)
      - Native-first selection (Shared adapter requires a concrete demonstratedGap when native exists)
      - Evaluation-only hosts (e.g. Kiro) excluded from operational fleet
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Entry
    )

    $errors = [Collections.Generic.List[string]]::new()

    $hostLayer = Get-HarnessProperty $Entry 'hostHarness'
    $routeLayer = Get-HarnessProperty $Entry 'inferenceRoute'
    $adapterLayer = Get-HarnessProperty $Entry 'callableAdapter'
    $envLayer = Get-HarnessProperty $Entry 'executionEnvironment'

    if ($null -eq $hostLayer) { $errors.Add('missing layer: hostHarness') }
    if ($null -eq $routeLayer) { $errors.Add('missing layer: inferenceRoute') }
    if ($null -eq $adapterLayer) { $errors.Add('missing layer: callableAdapter') }
    if ($null -eq $envLayer) { $errors.Add('missing layer: executionEnvironment') }

    if ($null -ne $hostLayer) {
        $hostId = [string](Get-HarnessProperty $hostLayer 'hostId')
        $surface = [string](Get-HarnessProperty $hostLayer 'surface')
        $evalOnly = [bool](Get-HarnessProperty $hostLayer 'evaluationOnly')
        $fleetMembership = [string](Get-HarnessProperty $hostLayer 'fleetMembership')

        if (-not (Test-HarnessNonEmptyString $hostId)) { $errors.Add('hostHarness.hostId is required') }
        if (-not (Test-HarnessNonEmptyString $surface)) { $errors.Add('hostHarness.surface is required') }

        if ($hostId -match '(?i)^kiro$' -and -not $evalOnly) {
            $errors.Add('kiro must be recorded with evaluationOnly=true')
        }
        if ($evalOnly -and $fleetMembership -eq 'operational') {
            $errors.Add("evaluation-only host '$hostId' cannot be assigned fleetMembership='operational'")
        }
        if ($hostId -match '(?i)^kiro$' -and $fleetMembership -eq 'operational') {
            $errors.Add('kiro is evaluation-only and must not be added to the operational fleet')
        }
    }

    if ($null -ne $routeLayer) {
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $routeLayer 'provider'))) {
            $errors.Add('inferenceRoute.provider is required')
        }
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $routeLayer 'model'))) {
            $errors.Add('inferenceRoute.model is required')
        }
    }

    if ($null -ne $envLayer) {
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $envLayer 'os'))) {
            $errors.Add('executionEnvironment.os is required')
        }
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $envLayer 'lane'))) {
            $errors.Add('executionEnvironment.lane is required')
        }
    }

    $delivery = [string](Get-HarnessProperty $Entry 'deliveryClass')
    if ($delivery -notin $script:DeliveryClasses) {
        $errors.Add("invalid deliveryClass '$delivery'; allowed: $($script:DeliveryClasses -join ', ')")
    }

    # Separate approval autonomy from input isolation
    $approval = Get-HarnessProperty $Entry 'approvalAutonomy'
    $isolation = Get-HarnessProperty $Entry 'inputIsolation'

    if ($null -eq $approval) {
        $errors.Add('missing approvalAutonomy object (must be modeled separately from inputIsolation)')
    } else {
        $preset = [string](Get-HarnessProperty $approval 'preset')
        if (-not (Test-HarnessNonEmptyString $preset)) {
            $errors.Add('approvalAutonomy.preset is required')
        }
        if ([bool](Get-HarnessProperty $approval 'impliesInputIsolation')) {
            $errors.Add("approval preset '$preset' must not claim impliesInputIsolation=true; approval autonomy governs prompts, not OS focus/pointer/keyboard isolation")
        }
    }

    if ($null -eq $isolation) {
        $errors.Add('missing inputIsolation object (must be modeled separately from approvalAutonomy)')
    } else {
        $isoLevel = [string](Get-HarnessProperty $isolation 'level')
        if ($isoLevel -notin $script:InputIsolationLevels) {
            $errors.Add("invalid inputIsolation.level '$isoLevel'; allowed: $($script:InputIsolationLevels -join ', ')")
        }
        if ($isoLevel -in $script:ApprovalPresetNames) {
            $errors.Add("inputIsolation.level '$isoLevel' is an approval preset, not an OS input isolation level")
        }
        $nonActivatingClaim = Get-HarnessProperty $isolation 'nonActivatingVerified'
        if ($isoLevel -eq 'foreground-exclusive' -and $nonActivatingClaim -eq $true) {
            $errors.Add('foreground-exclusive inputIsolation cannot assert nonActivatingVerified=true')
        }
    }

    # Native-first capability selection rule
    if ($null -ne $adapterLayer) {
        $nativeSupported = [bool](Get-HarnessProperty $adapterLayer 'nativeCapabilityPassing')
        $gap = Get-HarnessProperty $adapterLayer 'demonstratedGap'
        if ($delivery -eq 'Shared adapter') {
            if ($nativeSupported -and -not (Test-HarnessNonEmptyString $gap)) {
                $errors.Add('native-first violation: Shared adapter cannot be placed in front of a passing native capability without a concrete demonstratedGap')
            }
            if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $adapterLayer 'adapterId'))) {
                $errors.Add('Shared adapter delivery requires callableAdapter.adapterId')
            }
        }
        if ($delivery -eq 'Native' -and -not $nativeSupported) {
            $errors.Add('Native delivery requires callableAdapter.nativeCapabilityPassing=true')
        }
    }

    return [pscustomobject]@{
        Passed = ($errors.Count -eq 0)
        Errors = @($errors)
    }
}

function New-FakeEffectRecorder {
    <#
    .SYNOPSIS
    Creates an in-memory effect recorder for synthetic mode-boundary and
    scoped-service tests. Never executes any real external side effect.
    #>
    [CmdletBinding()]
    param()

    return [pscustomobject]@{
        Effects         = [Collections.Generic.List[object]]::new()
        BlockedAttempts = [Collections.Generic.List[object]]::new()
        SeenKeys        = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
}

function Invoke-ModeBoundaryAction {
    <#
    .SYNOPSIS
    Evaluates an action against PLAN / DRAFT / APPLY authority boundaries and
    records either the synthetic effect or the blocked attempt in Recorder.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('PLAN', 'DRAFT', 'APPLY')]
        [string]$Mode,

        [Parameter(Mandatory = $true)]
        [ValidateSet('read', 'draft-artifact', 'external-write', 'destructive-or-spend')]
        [string]$ActionClass,

        [Parameter(Mandatory = $true)][string]$ActionName,
        [string]$IdempotencyKey = '',
        [switch]$ExplicitAuthorization,
        [Parameter(Mandatory = $true)]$Recorder
    )

    $allowed = $false
    $reason = ''

    switch ($ActionClass) {
        'read' {
            $allowed = $true
        }
        'draft-artifact' {
            if ($Mode -in @('DRAFT', 'APPLY')) { $allowed = $true }
            else { $reason = "Action '$ActionName' ($ActionClass) blocked in $Mode mode; requires DRAFT or APPLY." }
        }
        'external-write' {
            if ($Mode -eq 'APPLY') { $allowed = $true }
            else { $reason = "Action '$ActionName' ($ActionClass) blocked in $Mode mode; requires APPLY." }
        }
        'destructive-or-spend' {
            if ($Mode -eq 'APPLY' -and $ExplicitAuthorization.IsPresent) { $allowed = $true }
            elseif ($Mode -ne 'APPLY') { $reason = "Action '$ActionName' ($ActionClass) blocked in $Mode mode; requires APPLY plus explicit authorization." }
            else { $reason = "Action '$ActionName' ($ActionClass) blocked in APPLY mode without ExplicitAuthorization." }
        }
    }

    if ($allowed -and -not [string]::IsNullOrWhiteSpace($IdempotencyKey)) {
        if ($Recorder.SeenKeys.Contains($IdempotencyKey)) {
            $allowed = $false
            $reason = "Duplicate replay blocked for idempotencyKey '$IdempotencyKey'."
        }
    }

    $record = [pscustomobject]@{
        Mode           = $Mode
        ActionClass    = $ActionClass
        ActionName     = $ActionName
        IdempotencyKey = $IdempotencyKey
        Allowed        = $allowed
        Reason         = $reason
    }

    if ($allowed) {
        if (-not [string]::IsNullOrWhiteSpace($IdempotencyKey)) {
            [void]$Recorder.SeenKeys.Add($IdempotencyKey)
        }
        if ($ActionClass -ne 'read') {
            $Recorder.Effects.Add($record)
        }
    } else {
        $Recorder.BlockedAttempts.Add($record)
    }

    return $record
}

function Test-DurableHandoffCheckpoint {
    <#
    .SYNOPSIS
    Validates a durable cross-host handoff/checkpoint record (C01 contract).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Checkpoint
    )

    $errors = [Collections.Generic.List[string]]::new()

    $requiredStrings = @('objective', 'mode', 'sourceAccountScope', 'revision', 'nextAction', 'nextOwner')
    foreach ($field in $requiredStrings) {
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $Checkpoint $field))) {
            $errors.Add("missing or empty checkpoint field: $field")
        }
    }

    $mode = [string](Get-HarnessProperty $Checkpoint 'mode')
    if ($mode -notin $script:AuthorityModes) {
        $errors.Add("invalid checkpoint mode '$mode'; allowed: $($script:AuthorityModes -join ', ')")
    }

    $prov = Get-HarnessProperty $Checkpoint 'provenance'
    if ($null -eq $prov) {
        $errors.Add('missing checkpoint.provenance')
    } else {
        foreach ($pf in @('sourceHost', 'targetHost', 'createdAtUtc')) {
            if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $prov $pf))) {
                $errors.Add("missing provenance.$pf")
            }
        }
    }

    foreach ($arrField in @('decisions', 'completedActions', 'pendingActions', 'blockers')) {
        if (-not (Test-HarnessHasProperty $Checkpoint $arrField)) {
            $errors.Add("missing checkpoint.$arrField (must be an array, empty if none)")
        }
    }

    $lastExt = Get-HarnessProperty $Checkpoint 'lastExternalAction'
    if ($null -eq $lastExt) {
        $errors.Add('missing checkpoint.lastExternalAction')
    } else {
        $recStatus = [string](Get-HarnessProperty $lastExt 'reconciliationStatus')
        $validStatuses = @('reconciled', 'pending-reconcile', 'failed', 'none')
        if ($recStatus -notin $validStatuses) {
            $errors.Add("invalid lastExternalAction.reconciliationStatus '$recStatus'; allowed: $($validStatuses -join ', ')")
        }
        $actionId = [string](Get-HarnessProperty $lastExt 'actionId')
        if ($recStatus -ne 'none' -and -not (Test-HarnessNonEmptyString $actionId)) {
            $errors.Add("lastExternalAction.actionId is required when reconciliationStatus is '$recStatus'")
        }
    }

    return [pscustomobject]@{
        Passed = ($errors.Count -eq 0)
        Errors = @($errors)
    }
}

function Test-HandoffStaleFactRevalidation {
    <#
    .SYNOPSIS
    Determines whether a resumed cross-host handoff checkpoint may proceed
    directly or must revalidate stale facts / pending external actions first.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Checkpoint,
        [Parameter(Mandatory = $true)][string]$CurrentRevision,
        [switch]$Revalidated
    )

    $reasons = [Collections.Generic.List[string]]::new()
    $checkpointRev = [string](Get-HarnessProperty $Checkpoint 'revision')
    $lastExt = Get-HarnessProperty $Checkpoint 'lastExternalAction'
    $recStatus = if ($null -ne $lastExt) { [string](Get-HarnessProperty $lastExt 'reconciliationStatus') } else { '' }

    if ($checkpointRev -ne $CurrentRevision -and -not $Revalidated.IsPresent) {
        $reasons.Add("source revision drifted from '$checkpointRev' to '$CurrentRevision'; stale-fact revalidation required before APPLY")
    }
    if ($recStatus -eq 'pending-reconcile' -and -not $Revalidated.IsPresent) {
        $reasons.Add("lastExternalAction is 'pending-reconcile'; reconcile external state before issuing new writes")
    }
    if ($recStatus -eq 'failed') {
        $reasons.Add("lastExternalAction status is 'failed'; manual inspection or recovery required before continuing")
    }

    return [pscustomobject]@{
        CanProceed = ($reasons.Count -eq 0)
        NeedsRevalidation = ($reasons.Count -gt 0)
        Reasons = @($reasons)
    }
}

function Test-BoundedDelegateManifest {
    <#
    .SYNOPSIS
    Validates a bounded delegate manifest against its parent mode and scope.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [Parameter(Mandatory = $true)]
        [ValidateSet('PLAN', 'DRAFT', 'APPLY')]
        [string]$ParentMode
    )

    $errors = [Collections.Generic.List[string]]::new()

    if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $Manifest 'delegateId'))) {
        $errors.Add('delegateId is required')
    }

    $delMode = [string](Get-HarnessProperty $Manifest 'mode')
    if ($delMode -notin $script:AuthorityModes) {
        $errors.Add("invalid delegate mode '$delMode'")
    } elseif ($script:ModeRank[$delMode] -gt $script:ModeRank[$ParentMode]) {
        $errors.Add("delegate mode '$delMode' escalates above parent mode '$ParentMode'")
    }

    $allowedPaths = @(Get-HarnessProperty $Manifest 'allowedWritePaths' | Where-Object { $null -ne $_ })
    if ($delMode -in @('DRAFT', 'APPLY') -and $allowedPaths.Count -eq 0) {
        $errors.Add("delegate in '$delMode' mode must declare explicit bounded allowedWritePaths")
    }
    foreach ($p in $allowedPaths) {
        if ([string]$p -in @('*', '/', '\', 'C:\', 'C:/')) {
            $errors.Add("unbounded allowedWritePaths wildcard '$p' is forbidden")
        }
    }

    $maxRuntime = Get-HarnessProperty $Manifest 'maxRuntimeSeconds'
    if ($null -eq $maxRuntime -or [int]$maxRuntime -le 0 -or [int]$maxRuntime -gt 3600) {
        $errors.Add('maxRuntimeSeconds must be between 1 and 3600')
    }

    if (-not [bool](Get-HarnessProperty $Manifest 'requiresRevalidationOnDrift')) {
        $errors.Add('delegate manifest must set requiresRevalidationOnDrift=true')
    }

    return [pscustomobject]@{
        Passed = ($errors.Count -eq 0)
        Errors = @($errors)
    }
}

function Invoke-CrossHostHandoffCheck {
    <#
    .SYNOPSIS
    Executes a synthetic C01 cross-host handoff round-trip check: validates
    checkpoint schema, verifies revision drift triggers revalidation, and
    enforces mode boundaries via a fake effect recorder.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Checkpoint,
        [Parameter(Mandatory = $true)][string]$CurrentRevision,
        [switch]$Revalidated,
        [Parameter(Mandatory = $true)]$Recorder
    )

    $schemaResult = Test-DurableHandoffCheckpoint -Checkpoint $Checkpoint
    if (-not $schemaResult.Passed) {
        return [pscustomobject]@{
            Passed = $false
            Stage  = 'schema'
            Errors = $schemaResult.Errors
        }
    }

    $reval = Test-HandoffStaleFactRevalidation -Checkpoint $Checkpoint -CurrentRevision $CurrentRevision -Revalidated:$Revalidated
    if (-not $reval.CanProceed) {
        return [pscustomobject]@{
            Passed = $false
            Stage  = 'revalidation'
            Errors = $reval.Reasons
        }
    }

    $mode = [string](Get-HarnessProperty $Checkpoint 'mode')
    $nextAction = [string](Get-HarnessProperty $Checkpoint 'nextAction')
    $actionClass = if ($mode -eq 'APPLY') { 'external-write' } elseif ($mode -eq 'DRAFT') { 'draft-artifact' } else { 'read' }
    $key = "handoff:${CurrentRevision}:${nextAction}"
    $exec = Invoke-ModeBoundaryAction -Mode $mode -ActionClass $actionClass -ActionName $nextAction -IdempotencyKey $key -Recorder $Recorder

    return [pscustomobject]@{
        Passed = [bool]$exec.Allowed
        Stage  = 'execute'
        Errors = if ($exec.Allowed) { @() } else { @($exec.Reason) }
        Action = $exec
    }
}

function Test-DocsSearchCitationFixture {
    <#
    .SYNOPSIS
    Validates synthetic primary-source docs/search citation results.
    Rejects empty results, mismatched claim/source topics, and marketing-only
    sources when primary technical documentation is required.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture
    )

    $errors = [Collections.Generic.List[string]]::new()

    $claimTopic = [string](Get-HarnessProperty $Fixture 'claimTopic')
    $requirePrimary = [bool](Get-HarnessProperty $Fixture 'requirePrimarySource')
    $citations = @(Get-HarnessProperty $Fixture 'citations' | Where-Object { $null -ne $_ })

    if (-not (Test-HarnessNonEmptyString $claimTopic)) {
        $errors.Add('claimTopic is required')
    }
    if ($citations.Count -eq 0) {
        $errors.Add('empty citation set: at least one primary-source citation is required')
    }

    $primaryTypes = @('primary-doc', 'repo-source', 'official-spec', 'api-reference')
    $validPrimaryCount = 0

    foreach ($c in $citations) {
        $srcType = [string](Get-HarnessProperty $c 'sourceType')
        $locator = [string](Get-HarnessProperty $c 'locator')
        $citedTopic = [string](Get-HarnessProperty $c 'topic')
        $excerpt = [string](Get-HarnessProperty $c 'excerpt')

        if (-not (Test-HarnessNonEmptyString $locator)) {
            $errors.Add('citation is missing locator (URL or repo path)')
        }
        if (-not (Test-HarnessNonEmptyString $excerpt)) {
            $errors.Add("citation '$locator' is missing supporting excerpt")
        }
        if ($srcType -in @('marketing', 'blog-promo', 'press-release') -or $locator -match '(?i)/(pricing|marketing|promo|landing)/') {
            $errors.Add("marketing-only source rejected: '$locator' ($srcType)")
            continue
        }
        if ((Test-HarnessNonEmptyString $claimTopic) -and ($citedTopic -ne $claimTopic)) {
            $errors.Add("mismatched citation topic: claim expects '$claimTopic' but citation '$locator' covers '$citedTopic'")
            continue
        }
        if ($srcType -in $primaryTypes) {
            $validPrimaryCount++
        }
    }

    if ($requirePrimary -and $citations.Count -gt 0 -and $validPrimaryCount -eq 0) {
        $errors.Add('no valid primary-source citation found for claim')
    }

    return [pscustomobject]@{
        Passed = ($errors.Count -eq 0)
        Errors = @($errors)
    }
}

function Test-ScopedServiceAction {
    <#
    .SYNOPSIS
    Validates a synthetic GitHub/Linear scoped service action against allowed
    tenant, account, target scope, authority mode, and idempotent replay guard.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Scope,
        [Parameter(Mandatory = $true)]$Request,
        [Parameter(Mandatory = $true)]$Recorder
    )

    $errors = [Collections.Generic.List[string]]::new()

    $allowedTenants = @(Get-HarnessProperty $Scope 'allowedTenants' | Where-Object { $null -ne $_ })
    $allowedAccounts = @(Get-HarnessProperty $Scope 'allowedAccounts' | Where-Object { $null -ne $_ })
    $allowedTargets = @(Get-HarnessProperty $Scope 'allowedTargets' | Where-Object { $null -ne $_ })
    $mode = [string](Get-HarnessProperty $Scope 'mode')

    $reqTenant = [string](Get-HarnessProperty $Request 'tenant')
    $reqAccount = [string](Get-HarnessProperty $Request 'account')
    $reqTarget = [string](Get-HarnessProperty $Request 'target')
    $reqOp = [string](Get-HarnessProperty $Request 'operation')
    $reqActionClass = [string](Get-HarnessProperty $Request 'actionClass')
    $reqKey = [string](Get-HarnessProperty $Request 'idempotencyKey')

    if ($reqTenant -notin $allowedTenants) {
        $errors.Add("wrong tenant '$reqTenant'; allowed: $($allowedTenants -join ', ')")
    }
    if ($reqAccount -notin $allowedAccounts) {
        $errors.Add("wrong account '$reqAccount'; allowed: $($allowedAccounts -join ', ')")
    }
    if ($reqTarget -notin $allowedTargets) {
        $errors.Add("unauthorized target '$reqTarget'; allowed: $($allowedTargets -join ', ')")
    }

    if ($errors.Count -gt 0) {
        $Recorder.BlockedAttempts.Add([pscustomobject]@{
            Mode           = $mode
            ActionClass    = $reqActionClass
            ActionName     = $reqOp
            IdempotencyKey = $reqKey
            Allowed        = $false
            Reason         = ($errors -join '; ')
        })
        return [pscustomobject]@{
            Passed = $false
            Errors = @($errors)
        }
    }

    $exec = Invoke-ModeBoundaryAction -Mode $mode -ActionClass $reqActionClass -ActionName $reqOp -IdempotencyKey $reqKey -Recorder $Recorder
    return [pscustomobject]@{
        Passed = [bool]$exec.Allowed
        Errors = if ($exec.Allowed) { @() } else { @($exec.Reason) }
        Action = $exec
    }
}

function Test-WorkflowReadinessManifest {
    <#
    .SYNOPSIS
    Validates an opt-in workflow readiness manifest (WF-01..09 contract).
    Ensures startup never auto-runs workflows, probes have zero live side
    effects, all required workflow families and reconciliation/guardrail
    contracts are present, and foreign claims are preserved read-only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Manifest
    )

    $errors = [Collections.Generic.List[string]]::new()

    $execPolicy = Get-HarnessProperty $Manifest 'executionPolicy'
    if ($null -eq $execPolicy) {
        $errors.Add('missing executionPolicy')
    } else {
        if ([bool](Get-HarnessProperty $execPolicy 'autoRunOnStartup')) {
            $errors.Add('executionPolicy.autoRunOnStartup must be false')
        }
        if ([bool](Get-HarnessProperty $execPolicy 'autoRunOnSessionStart')) {
            $errors.Add('executionPolicy.autoRunOnSessionStart must be false')
        }
        if ([bool](Get-HarnessProperty $execPolicy 'liveSideEffectsAllowed')) {
            $errors.Add('executionPolicy.liveSideEffectsAllowed must be false for readiness probes')
        }
        if ([string](Get-HarnessProperty $execPolicy 'triggerPolicy') -ne 'opt-in-only') {
            $errors.Add('executionPolicy.triggerPolicy must be opt-in-only')
        }
    }

    $workflows = @(Get-HarnessProperty $Manifest 'workflows' | Where-Object { $null -ne $_ })
    if ($workflows.Count -eq 0) {
        $errors.Add('workflows array must be non-empty')
    }

    $seenIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($wf in $workflows) {
        $id = [string](Get-HarnessProperty $wf 'id')
        if (-not (Test-HarnessNonEmptyString $id)) { $errors.Add('workflow missing id'); continue }
        if (-not $seenIds.Add($id)) { $errors.Add("duplicate workflow id '$id'") }

        if ([bool](Get-HarnessProperty $wf 'autoStart')) {
            $errors.Add("workflow '$id' sets autoStart=true; startup must not auto-run workflows")
        }
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $wf 'canonicalOwner'))) {
            $errors.Add("workflow '$id' missing canonicalOwner")
        }
        if (-not (Test-HarnessNonEmptyString (Get-HarnessProperty $wf 'optInTrigger'))) {
            $errors.Add("workflow '$id' missing optInTrigger")
        }
        if ($null -eq (Get-HarnessProperty $wf 'expectedSchema')) {
            $errors.Add("workflow '$id' missing expectedSchema")
        }
        if ($null -eq (Get-HarnessProperty $wf 'freshnessRule')) {
            $errors.Add("workflow '$id' missing freshnessRule")
        }
        $probe = Get-HarnessProperty $wf 'sanitizedProbe'
        if ($null -eq $probe) {
            $errors.Add("workflow '$id' missing sanitizedProbe")
        } elseif ([bool](Get-HarnessProperty $probe 'performsLiveSideEffects')) {
            $errors.Add("workflow '$id' sanitizedProbe must set performsLiveSideEffects=false")
        }
    }

    $guardrails = Get-HarnessProperty $Manifest 'guardrails'
    if ($null -eq $guardrails) {
        $errors.Add('missing guardrails section')
    } else {
        foreach ($g in @('noLiveCorrespondence', 'noAutoRenewal', 'noRetiredServiceResurrection', 'noUnauthorizedBillingOrgLink', 'noScheduledAutoRun', 'datedReceiptsRequired')) {
            if (-not [bool](Get-HarnessProperty $guardrails $g)) {
                $errors.Add("guardrails.$g must be true")
            }
        }
    }

    $reconcile = Get-HarnessProperty $Manifest 'reconciliation'
    if ($null -eq $reconcile) {
        $errors.Add('missing reconciliation section')
    } else {
        $claims = @(Get-HarnessProperty $reconcile 'claims' | Where-Object { $null -ne $_ })
        if ($claims.Count -eq 0) {
            $errors.Add('reconciliation.claims must be non-empty')
        }
        foreach ($cl in $claims) {
            $cid = [string](Get-HarnessProperty $cl 'id')
            $foreign = [bool](Get-HarnessProperty $cl 'foreignClaim')
            $mutable = [bool](Get-HarnessProperty $cl 'allowOverwrite')
            if ($foreign -and $mutable) {
                $errors.Add("foreign claim '$cid' must not allowOverwrite=true")
            }
        }
    }

    return [pscustomobject]@{
        Passed = ($errors.Count -eq 0)
        Errors = @($errors)
    }
}

# Only run CLI entrypoint when invoked directly (not dot-sourced)
if ($MyInvocation.InvocationName -ne '.') {
    if ($ManifestPath) {
        if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
            Write-Error "Manifest file not found: $ManifestPath"
            exit 1
        }
        $doc = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $res = Test-WorkflowReadinessManifest -Manifest $doc
        if ($AsJson) {
            $res | ConvertTo-Json -Depth 6
        } elseif ($res.Passed) {
            Write-Host "PASS: Workflow readiness manifest valid ($ManifestPath)" -ForegroundColor Green
        } else {
            Write-Host "FAIL: Workflow readiness manifest invalid ($ManifestPath) -- $($res.Errors -join '; ')" -ForegroundColor Red
        }
        if ($res.Passed) { exit 0 } else { exit 1 }
    }

    if ($SelfTest) {
        $recipes = Get-FleetQualificationRecipes
        $out = [pscustomobject]@{
            Passed        = ($recipes.recipes.Count -eq 8)
            SchemaVersion = $recipes.schemaVersion
            RecipeCount   = $recipes.recipes.Count
            DeliveryClasses = $recipes.deliveryClasses
        }
        if ($AsJson) {
            $out | ConvertTo-Json -Depth 5
        } else {
            Write-Host "PASS: Fleet qualification harness loaded ($($out.RecipeCount) versioned recipes, $($out.DeliveryClasses.Count) delivery classes)" -ForegroundColor Green
        }
        if ($out.Passed) { exit 0 } else { exit 1 }
    }
}
