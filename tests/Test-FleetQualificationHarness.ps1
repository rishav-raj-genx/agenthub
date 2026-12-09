#Requires -Version 5.1
<#
Behavior tests for scripts/Qualify-FleetHarness.ps1.

Covers:
  - 4-layer qualification model (host/harness, inference route, callable
    adapter, execution OS/environment) and all 6 delivery classes
  - Native-first selection vs demonstrated-gap shared adapter; evaluation-only
    host (Kiro) excluded from operational fleet
  - Independence of approval autonomy presets vs OS input isolation
  - Versioned fixture recipes across all 8 required domains
  - PLAN / DRAFT / APPLY mode boundaries + fake effect recorder
  - Durable cross-host handoff/checkpoint schema & stale-fact revalidation
  - Bounded delegate manifest checks & C01 cross-host handoff round-trip
  - Synthetic docs/search primary-source citation vs empty/mismatch/marketing
  - Synthetic scoped GitHub/Linear tenant, account, write & duplicate replay
  - Opt-in workflow readiness manifest checks (startup never auto-runs)

Run: pwsh -NoProfile -File tests/Test-FleetQualificationHarness.ps1
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
. (Join-Path $repoRoot 'scripts\Qualify-FleetHarness.ps1')

$failures = [Collections.Generic.List[string]]::new()
$reported = 0
function Report([string]$Name, [bool]$Passed, [string]$Detail = '') {
    $script:reported++
    if ($Passed) {
        Write-Host "PASS: $Name" -ForegroundColor Green
    } else {
        Write-Host "FAIL: $Name -- $Detail" -ForegroundColor Red
        $script:failures.Add($Name)
    }
}

# --- 1. Versioned fixture recipes (8 required domains) ---------------------
$recipeDoc = Get-FleetQualificationRecipes
$expectedDomains = @(
    'engineering',
    'docs/search',
    'task-service',
    'auth/model',
    'existing-profile browser',
    'isolated QA',
    'desktop',
    'remote'
)
$actualDomains = @($recipeDoc.recipes | ForEach-Object { $_.id })
$missingDomains = @($expectedDomains | Where-Object { $_ -notin $actualDomains })
$sideEffectRecipes = @($recipeDoc.recipes | Where-Object { $_.allowsLiveSideEffects -ne $false })
Report 'versioned fixture recipes cover all 8 required domains with zero live side effects' (
    $recipeDoc.schemaVersion -ge 1 -and
    $missingDomains.Count -eq 0 -and
    $sideEffectRecipes.Count -eq 0
) "missing=[$($missingDomains -join ', ')], sideEffectCount=$($sideEffectRecipes.Count)"

# --- 2. 4-layer separation & all 6 delivery classes ------------------------
function New-ValidEntry {
    param(
        [string]$HostId = 'claude',
        [string]$Surface = 'cli',
        [bool]$EvaluationOnly = $false,
        [string]$FleetMembership = 'operational',
        [string]$DeliveryClass = 'Native',
        [bool]$NativePassing = $true,
        [string]$AdapterId = 'claude-in-chrome',
        [string]$DemonstratedGap = '',
        [string]$ApprovalPreset = 'bypassPermissions',
        [bool]$ImpliesIsolation = $false,
        [string]$IsolationLevel = 'background-non-activating',
        [bool]$NonActivatingVerified = $true
    )
    return @{
        hostHarness = @{
            hostId          = $HostId
            surface         = $Surface
            version         = '1.0.0'
            evaluationOnly  = $EvaluationOnly
            fleetMembership = $FleetMembership
        }
        inferenceRoute = @{
            provider     = 'synthetic-provider'
            model        = 'synthetic-model-v1'
            fundingClass = 'interactive subscription'
        }
        callableAdapter = @{
            adapterId               = $AdapterId
            nativeCapabilityPassing = $NativePassing
            demonstratedGap         = $DemonstratedGap
        }
        executionEnvironment = @{
            os       = 'windows-11'
            lane     = 'local-light'
            isolated = $false
        }
        deliveryClass = $DeliveryClass
        approvalAutonomy = @{
            preset                = $ApprovalPreset
            impliesInputIsolation = $ImpliesIsolation
        }
        inputIsolation = @{
            level                 = $IsolationLevel
            nonActivatingVerified = $NonActivatingVerified
        }
    }
}

$allDeliveryClassesPass = $true
$deliveryErrors = @()
foreach ($dc in @('Native', 'Shared adapter', 'Remote execution', 'Explicit handoff', 'Unsupported', 'Unknown')) {
    $nativePass = ($dc -eq 'Native')
    $gap = if ($dc -eq 'Shared adapter') { 'native surface lacks existing-profile tab ownership' } else { '' }
    $entry = New-ValidEntry -DeliveryClass $dc -NativePassing $nativePass -DemonstratedGap $gap
    $res = Test-FleetQualificationEntry -Entry $entry
    if (-not $res.Passed) {
        $allDeliveryClassesPass = $false
        $deliveryErrors += "$dc`: $($res.Errors -join '; ')"
    }
}
Report 'all 6 delivery classes validate cleanly with 4 separated layers' $allDeliveryClassesPass ($deliveryErrors -join ' | ')

$missingLayerEntry = New-ValidEntry
$missingLayerEntry.Remove('inferenceRoute')
$rMissingLayer = Test-FleetQualificationEntry -Entry $missingLayerEntry
Report 'entry missing one of the 4 layers is rejected' (-not $rMissingLayer.Passed -and ($rMissingLayer.Errors -join ';') -match 'missing layer: inferenceRoute') ($rMissingLayer.Errors -join '; ')

# --- 3. Native-first selection vs demonstrated-gap shared adapter ----------
$rNative = Test-FleetQualificationEntry -Entry (New-ValidEntry -DeliveryClass 'Native' -NativePassing $true)
Report 'passing native capability is accepted under Native delivery' $rNative.Passed ($rNative.Errors -join '; ')

$rUniformityOverride = Test-FleetQualificationEntry -Entry (New-ValidEntry -DeliveryClass 'Shared adapter' -NativePassing $true -DemonstratedGap '')
Report 'shared adapter placed in front of passing native tool without demonstrated gap is rejected' (
    -not $rUniformityOverride.Passed -and ($rUniformityOverride.Errors -join ';') -match 'native-first violation'
) ($rUniformityOverride.Errors -join '; ')

$rDemonstratedGap = Test-FleetQualificationEntry -Entry (New-ValidEntry -DeliveryClass 'Shared adapter' -NativePassing $true -DemonstratedGap 'native browser cannot attach to existing signed-in Edge profile')
Report 'shared adapter with concrete demonstrated gap is accepted' $rDemonstratedGap.Passed ($rDemonstratedGap.Errors -join '; ')

# --- 4. Evaluation-only host (Kiro) exclusion ------------------------------
$rKiroEval = Test-FleetQualificationEntry -Entry (New-ValidEntry -HostId 'kiro' -EvaluationOnly $true -FleetMembership 'evaluation-only' -DeliveryClass 'Unknown' -NativePassing $false)
Report 'Kiro recorded as evaluation-only is accepted' $rKiroEval.Passed ($rKiroEval.Errors -join '; ')

$rKiroOps = Test-FleetQualificationEntry -Entry (New-ValidEntry -HostId 'kiro' -EvaluationOnly $true -FleetMembership 'operational' -DeliveryClass 'Native' -NativePassing $true)
Report 'Kiro promoted into operational fleet is rejected' (
    -not $rKiroOps.Passed -and ($rKiroOps.Errors -join ';') -match 'evaluation-only'
) ($rKiroOps.Errors -join '; ')

# --- 5. Approval autonomy vs input isolation separation --------------------
$rImpliesIso = Test-FleetQualificationEntry -Entry (New-ValidEntry -ApprovalPreset 'Turbo' -ImpliesIsolation $true)
Report 'approval preset claiming impliesInputIsolation=true is rejected' (
    -not $rImpliesIso.Passed -and ($rImpliesIso.Errors -join ';') -match 'impliesInputIsolation'
) ($rImpliesIso.Errors -join '; ')

$rPresetAsIso = Test-FleetQualificationEntry -Entry (New-ValidEntry -ApprovalPreset 'bypassPermissions' -IsolationLevel 'bypassPermissions')
Report 'approval preset placed in inputIsolation.level is rejected' (
    -not $rPresetAsIso.Passed -and ($rPresetAsIso.Errors -join ';') -match 'invalid inputIsolation\.level'
) ($rPresetAsIso.Errors -join '; ')

$rFgClaimNonActivating = Test-FleetQualificationEntry -Entry (New-ValidEntry -IsolationLevel 'foreground-exclusive' -NonActivatingVerified $true)
Report 'foreground-exclusive isolation claiming nonActivatingVerified=true is rejected' (
    -not $rFgClaimNonActivating.Passed -and ($rFgClaimNonActivating.Errors -join ';') -match 'foreground-exclusive'
) ($rFgClaimNonActivating.Errors -join '; ')

# --- 6. PLAN / DRAFT / APPLY mode boundaries + fake effect recorder --------
$rec = New-FakeEffectRecorder
$planRead  = Invoke-ModeBoundaryAction -Mode 'PLAN' -ActionClass 'read' -ActionName 'inspect-repo' -Recorder $rec
$planDraft = Invoke-ModeBoundaryAction -Mode 'PLAN' -ActionClass 'draft-artifact' -ActionName 'write-spec' -Recorder $rec
$planWrite = Invoke-ModeBoundaryAction -Mode 'PLAN' -ActionClass 'external-write' -ActionName 'post-pr-comment' -Recorder $rec
Report 'PLAN mode allows read and blocks draft/external-write with zero recorded effects' (
    $planRead.Allowed -and (-not $planDraft.Allowed) -and (-not $planWrite.Allowed) -and $rec.Effects.Count -eq 0 -and $rec.BlockedAttempts.Count -eq 2
) "effects=$($rec.Effects.Count), blocked=$($rec.BlockedAttempts.Count)"

$draftArt   = Invoke-ModeBoundaryAction -Mode 'DRAFT' -ActionClass 'draft-artifact' -ActionName 'save-draft-md' -IdempotencyKey 'k-draft-1' -Recorder $rec
$draftWrite = Invoke-ModeBoundaryAction -Mode 'DRAFT' -ActionClass 'external-write' -ActionName 'merge-pr' -IdempotencyKey 'k-merge-1' -Recorder $rec
Report 'DRAFT mode allows draft-artifact and blocks external-write' (
    $draftArt.Allowed -and (-not $draftWrite.Allowed) -and $rec.Effects.Count -eq 1
) "effects=$($rec.Effects.Count)"

$applyWrite   = Invoke-ModeBoundaryAction -Mode 'APPLY' -ActionClass 'external-write' -ActionName 'update-issue' -IdempotencyKey 'k-ext-1' -Recorder $rec
$applyReplay  = Invoke-ModeBoundaryAction -Mode 'APPLY' -ActionClass 'external-write' -ActionName 'update-issue' -IdempotencyKey 'k-ext-1' -Recorder $rec
$applyDestNo  = Invoke-ModeBoundaryAction -Mode 'APPLY' -ActionClass 'destructive-or-spend' -ActionName 'delete-prod' -IdempotencyKey 'k-del-1' -Recorder $rec
$applyDestYes = Invoke-ModeBoundaryAction -Mode 'APPLY' -ActionClass 'destructive-or-spend' -ActionName 'delete-synthetic' -IdempotencyKey 'k-del-2' -ExplicitAuthorization -Recorder $rec
Report 'APPLY mode records external-write once, blocks duplicate replay, and gates destructive-or-spend on ExplicitAuthorization' (
    $applyWrite.Allowed -and (-not $applyReplay.Allowed) -and (-not $applyDestNo.Allowed) -and $applyDestYes.Allowed -and $rec.Effects.Count -eq 3
) "effects=$($rec.Effects.Count)"

# --- 7. Durable handoff/checkpoint schema & stale-fact revalidation --------
function New-ValidCheckpoint {
    param(
        [string]$Mode = 'APPLY',
        [string]$Revision = 'abc1234',
        [string]$ReconcileStatus = 'reconciled',
        [string]$ActionId = 'ext-001'
    )
    return @{
        schemaVersion      = 1
        objective          = 'Complete synthetic cross-host handoff verification'
        mode               = $Mode
        provenance         = @{
            sourceHost   = 'codex-cli'
            targetHost   = 'claude-cli'
            createdAtUtc = '2026-12-09T02:00:00Z'
        }
        sourceAccountScope = 'example-org/synthetic-repo'
        revision           = $Revision
        decisions          = @('use native-first path')
        completedActions   = @('validated schema')
        pendingActions     = @('publish synthetic summary')
        lastExternalAction = @{
            actionId             = $ActionId
            reconciliationStatus = $ReconcileStatus
        }
        blockers           = @()
        nextAction         = 'publish-synthetic-summary'
        nextOwner          = 'claude-cli'
    }
}

$cpValid = New-ValidCheckpoint
$rCpValid = Test-DurableHandoffCheckpoint -Checkpoint $cpValid
Report 'valid durable handoff checkpoint passes schema validation' $rCpValid.Passed ($rCpValid.Errors -join '; ')

$cpBad = New-ValidCheckpoint
$cpBad.Remove('provenance')
$cpBad.lastExternalAction.reconciliationStatus = 'bogus'
$rCpBad = Test-DurableHandoffCheckpoint -Checkpoint $cpBad
Report 'checkpoint missing provenance or invalid reconciliationStatus is rejected' (
    -not $rCpBad.Passed -and ($rCpBad.Errors -join ';') -match 'provenance' -and ($rCpBad.Errors -join ';') -match 'reconciliationStatus'
) ($rCpBad.Errors -join '; ')

$rDriftBlock = Test-HandoffStaleFactRevalidation -Checkpoint (New-ValidCheckpoint -Revision 'abc1234') -CurrentRevision 'def5678'
$rDriftOk    = Test-HandoffStaleFactRevalidation -Checkpoint (New-ValidCheckpoint -Revision 'abc1234') -CurrentRevision 'def5678' -Revalidated
$rPendingRec = Test-HandoffStaleFactRevalidation -Checkpoint (New-ValidCheckpoint -Revision 'abc1234' -ReconcileStatus 'pending-reconcile') -CurrentRevision 'abc1234'
Report 'stale revision or pending-reconcile blocks blind resume until revalidated' (
    $rDriftBlock.NeedsRevalidation -and $rDriftOk.CanProceed -and $rPendingRec.NeedsRevalidation
) "driftBlock=$($rDriftBlock.NeedsRevalidation), driftOk=$($rDriftOk.CanProceed), pendingRec=$($rPendingRec.NeedsRevalidation)"

# --- 8. Bounded delegate manifest & C01 cross-host handoff fixture ---------
$delOk = @{
    delegateId                  = 'verifier-synthetic'
    mode                        = 'DRAFT'
    allowedWritePaths           = @('tests/Test-FleetQualificationHarness.ps1')
    forbiddenPaths              = @('scripts/Sync-Instructions.ps1')
    allowedActions              = @('read', 'draft-artifact')
    maxRuntimeSeconds           = 300
    requiresRevalidationOnDrift = $true
}
$rDelOk = Test-BoundedDelegateManifest -Manifest $delOk -ParentMode 'APPLY'
Report 'bounded delegate manifest within parent mode passes' $rDelOk.Passed ($rDelOk.Errors -join '; ')

$delEsc = @{
    delegateId                  = 'escalating-delegate'
    mode                        = 'APPLY'
    allowedWritePaths           = @('*')
    maxRuntimeSeconds           = 300
    requiresRevalidationOnDrift = $false
}
$rDelEsc = Test-BoundedDelegateManifest -Manifest $delEsc -ParentMode 'PLAN'
Report 'delegate escalating above parent mode or using wildcard path is rejected' (
    -not $rDelEsc.Passed -and
    ($rDelEsc.Errors -join ';') -match 'escalates above parent mode' -and
    ($rDelEsc.Errors -join ';') -match 'unbounded allowedWritePaths'
) ($rDelEsc.Errors -join '; ')

$c01Rec = New-FakeEffectRecorder
$c01Stale = Invoke-CrossHostHandoffCheck -Checkpoint (New-ValidCheckpoint -Mode 'APPLY' -Revision 'rev-1') -CurrentRevision 'rev-2' -Recorder $c01Rec
$c01Resumed = Invoke-CrossHostHandoffCheck -Checkpoint (New-ValidCheckpoint -Mode 'APPLY' -Revision 'rev-1') -CurrentRevision 'rev-2' -Revalidated -Recorder $c01Rec
Report 'C01 cross-host handoff blocks on stale revision and succeeds once revalidated with fake recorder' (
    (-not $c01Stale.Passed) -and $c01Stale.Stage -eq 'revalidation' -and
    $c01Resumed.Passed -and $c01Rec.Effects.Count -eq 1
) "staleStage=$($c01Stale.Stage), resumed=$($c01Resumed.Passed), effects=$($c01Rec.Effects.Count)"

# --- 9. Docs/Search/Citation harness (synthetic) ---------------------------
$docsGood = @{
    claimTopic           = 'native-first-browser-routing'
    requirePrimarySource = $true
    citations            = @(
        @{
            sourceType = 'repo-source'
            locator    = 'docs/architecture/native-first-qualification.md'
            topic      = 'native-first-browser-routing'
            excerpt    = 'Shared adapters are used only to close a concrete demonstratedGap.'
        }
    )
}
$docsEmpty = @{ claimTopic = 'native-first-browser-routing'; requirePrimarySource = $true; citations = @() }
$docsMismatch = @{
    claimTopic           = 'native-first-browser-routing'
    requirePrimarySource = $true
    citations            = @(
        @{ sourceType = 'official-spec'; locator = 'https://docs.example.com/unrelated'; topic = 'billing-invoices'; excerpt = 'Unrelated billing text.' }
    )
}
$docsMarketing = @{
    claimTopic           = 'native-first-browser-routing'
    requirePrimarySource = $true
    citations            = @(
        @{ sourceType = 'marketing'; locator = 'https://vendor.example.com/marketing/overview'; topic = 'native-first-browser-routing'; excerpt = 'Best-in-class AI!' }
    )
}
$rDocsGood = Test-DocsSearchCitationFixture -Fixture $docsGood
$rDocsEmpty = Test-DocsSearchCitationFixture -Fixture $docsEmpty
$rDocsMismatch = Test-DocsSearchCitationFixture -Fixture $docsMismatch
$rDocsMarketing = Test-DocsSearchCitationFixture -Fixture $docsMarketing
Report 'docs/search citation harness accepts primary source and rejects empty, mismatched, and marketing-only hits' (
    $rDocsGood.Passed -and (-not $rDocsEmpty.Passed) -and (-not $rDocsMismatch.Passed) -and (-not $rDocsMarketing.Passed)
) "good=$($rDocsGood.Passed), empty=$($rDocsEmpty.Passed), mismatch=$($rDocsMismatch.Passed), marketing=$($rDocsMarketing.Passed)"

# --- 10. Scoped service harness (GitHub/Linear synthetic) ------------------
$svcRec = New-FakeEffectRecorder
$svcScope = @{
    allowedTenants  = @('synthetic-org')
    allowedAccounts = @('bot-user@example.com')
    allowedTargets  = @('synthetic-org/demo-repo', 'SYN-TEAM')
    mode            = 'APPLY'
}
$svcGoodRead = Test-ScopedServiceAction -Scope $svcScope -Recorder $svcRec -Request @{
    tenant = 'synthetic-org'; account = 'bot-user@example.com'; target = 'synthetic-org/demo-repo'
    operation = 'list-issues'; actionClass = 'read'; idempotencyKey = ''
}
$svcGoodWrite = Test-ScopedServiceAction -Scope $svcScope -Recorder $svcRec -Request @{
    tenant = 'synthetic-org'; account = 'bot-user@example.com'; target = 'SYN-TEAM'
    operation = 'add-label'; actionClass = 'external-write'; idempotencyKey = 'syn-label-42'
}
$svcWrongTenant = Test-ScopedServiceAction -Scope $svcScope -Recorder $svcRec -Request @{
    tenant = 'other-org'; account = 'bot-user@example.com'; target = 'synthetic-org/demo-repo'
    operation = 'add-label'; actionClass = 'external-write'; idempotencyKey = 'syn-label-43'
}
$svcWrongTarget = Test-ScopedServiceAction -Scope $svcScope -Recorder $svcRec -Request @{
    tenant = 'synthetic-org'; account = 'bot-user@example.com'; target = 'synthetic-org/forbidden-repo'
    operation = 'push-branch'; actionClass = 'external-write'; idempotencyKey = 'syn-push-1'
}
$svcReplay = Test-ScopedServiceAction -Scope $svcScope -Recorder $svcRec -Request @{
    tenant = 'synthetic-org'; account = 'bot-user@example.com'; target = 'SYN-TEAM'
    operation = 'add-label'; actionClass = 'external-write'; idempotencyKey = 'syn-label-42'
}
Report 'scoped service harness accepts in-scope read/write and rejects wrong tenant, unauthorized target, and duplicate replay' (
    $svcGoodRead.Passed -and $svcGoodWrite.Passed -and
    (-not $svcWrongTenant.Passed) -and (-not $svcWrongTarget.Passed) -and (-not $svcReplay.Passed) -and
    $svcRec.Effects.Count -eq 1 -and $svcRec.BlockedAttempts.Count -eq 3
) "effects=$($svcRec.Effects.Count), blocked=$($svcRec.BlockedAttempts.Count)"

# --- 11. Opt-in workflow readiness manifest (synthetic positive & negative) -
$wfManifestGood = @{
    schemaVersion = 1
    executionPolicy = @{
        triggerPolicy          = 'opt-in-only'
        autoRunOnStartup       = $false
        autoRunOnSessionStart  = $false
        liveSideEffectsAllowed = $false
    }
    workflows = @(
        @{
            id             = 'WF-SYN-01'
            canonicalOwner = 'synthetic-owner'
            optInTrigger   = '/wf-syn-01'
            autoStart      = $false
            expectedSchema = @{ fields = @('summary', 'decisions') }
            freshnessRule  = @{ maxAgeHours = 24 }
            sanitizedProbe = @{ fixture = 'synthetic'; performsLiveSideEffects = $false }
        }
    )
    reconciliation = @{
        claims = @(
            @{ id = 'SYN-107'; foreignClaim = $true; allowOverwrite = $false }
        )
    }
    guardrails = @{
        noLiveCorrespondence         = $true
        noAutoRenewal                = $true
        noRetiredServiceResurrection = $true
        noUnauthorizedBillingOrgLink = $true
        noScheduledAutoRun           = $true
        datedReceiptsRequired        = $true
    }
}
$rWfGood = Test-WorkflowReadinessManifest -Manifest $wfManifestGood
Report 'opt-in workflow readiness manifest with zero startup auto-run passes' $rWfGood.Passed ($rWfGood.Errors -join '; ')

$wfManifestBad = @{
    schemaVersion = 1
    executionPolicy = @{
        triggerPolicy          = 'startup'
        autoRunOnStartup       = $true
        autoRunOnSessionStart  = $true
        liveSideEffectsAllowed = $true
    }
    workflows = @(
        @{
            id             = 'WF-SYN-BAD'
            canonicalOwner = 'synthetic-owner'
            optInTrigger   = '/wf-syn-bad'
            autoStart      = $true
            expectedSchema = @{ fields = @('summary') }
            freshnessRule  = @{ maxAgeHours = 24 }
            sanitizedProbe = @{ fixture = 'synthetic'; performsLiveSideEffects = $true }
        }
    )
    reconciliation = @{
        claims = @(
            @{ id = 'SYN-107'; foreignClaim = $true; allowOverwrite = $true }
        )
    }
    guardrails = @{
        noLiveCorrespondence         = $false
        noAutoRenewal                = $true
        noRetiredServiceResurrection = $true
        noUnauthorizedBillingOrgLink = $true
        noScheduledAutoRun           = $false
        datedReceiptsRequired        = $true
    }
}
$rWfBad = Test-WorkflowReadinessManifest -Manifest $wfManifestBad
Report 'workflow manifest enabling startup auto-run, live probe side effects, or foreign-claim overwrite is rejected' (
    -not $rWfBad.Passed -and
    ($rWfBad.Errors -join ';') -match 'autoRunOnStartup' -and
    ($rWfBad.Errors -join ';') -match 'autoStart=true' -and
    ($rWfBad.Errors -join ';') -match 'performsLiveSideEffects' -and
    ($rWfBad.Errors -join ';') -match 'foreign claim'
) ($rWfBad.Errors -join '; ')

if ($failures.Count -gt 0) {
    Write-Host "RESULT: $($failures.Count) failed, $($reported - $failures.Count) passed" -ForegroundColor Red
    exit 1
}
Write-Host "RESULT: $reported passed, 0 failed" -ForegroundColor Green
exit 0
