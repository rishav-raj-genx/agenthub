# Native-First Fleet Qualification Architecture

This document defines the reusable qualification contract implemented by [`scripts/Qualify-FleetHarness.ps1`](../../scripts/Qualify-FleetHarness.ps1) and verified by [`tests/Test-FleetQualificationHarness.ps1`](../../tests/Test-FleetQualificationHarness.ps1).

## Four-Layer Qualification Model

Every qualification record separates four independent layers so that a pass on one layer never silently transfers across another:

| Layer | Key | Scope |
| --- | --- | --- |
| 1. Host / harness | `hostHarness` | Product, surface (CLI, desktop, IDE, cloud), version, and fleet membership (`operational` vs `evaluationOnly`). |
| 2. Inference route | `inferenceRoute` | Provider, model revision, and funding class. |
| 3. Callable tool adapter | `callableAdapter` | Native tool or shared adapter identifier, native pass state, and any demonstrated gap. |
| 4. Execution environment | `executionEnvironment` | Operating system, compute lane (local light, remote sandbox, dedicated remote worker), and isolation posture. |

Hosts marked `evaluationOnly` (such as `kiro`) are recorded for comparison only and are rejected if promoted into the operational fleet.

## Delivery Classes and Native-First Selection

Every capability route is classified into exactly one of six delivery classes:

- `Native` — The host's own first-party browser, desktop, permission, skill, subagent, or session mechanism passes the fixture directly.
- `Shared adapter` — A cross-host adapter (for example a shared browser bridge or read-only accessibility bridge) is used **only** to close a concrete `demonstratedGap` on the native path. Placing a shared adapter in front of a passing native tool merely for uniformity is rejected.
- `Remote execution` — The workload runs in a bounded remote sandbox or dedicated remote worker.
- `Explicit handoff` — The surface cannot execute the step directly and hands off a durable checkpoint to another qualified host or human operator.
- `Unsupported` — Checked and confirmed absent or blocked by policy.
- `Unknown` — Not yet established (`null` in registry capability matrices; never written as `false` without evidence).

## Approval Autonomy vs. Input Isolation

Approval autonomy and OS input isolation are modeled and qualified independently:

- **Approval autonomy** (`approvalAutonomy`) governs permission prompts (`interactive`, `repo-autonomous`, `bypassPermissions`, `always-approve`, `Turbo`, `allow-all`).
- **Input isolation** (`inputIsolation`) governs OS window focus, pointer, keyboard, and clipboard non-interference (`background-non-activating`, `isolated-headless`, `remote-dedicated`, `foreground-exclusive`, `unknown`).

An approval preset never implies OS input isolation. A record that sets `approvalAutonomy.impliesInputIsolation = true` or copies an approval preset into `inputIsolation.level` fails validation.

## Versioned Fixture Recipes

`Get-FleetQualificationRecipes` exposes versioned (`schemaVersion: 1`), synthetic, side-effect-free fixture contracts across eight domains:

1. `engineering` — Synthetic repository edit, focused test, and diff check.
2. `docs/search` — Primary-source discovery and citation verification rejecting empty, mismatched, or marketing-only sources.
3. `task-service` — Scoped issue/PR service checks enforcing tenant, account, mode, and duplicate-replay guards.
4. `auth/model` — Native login preservation, explicit funding class, and no automatic paid fallback.
5. `existing-profile browser` — Native-first signed-in browser check with explicit owned-tab and non-activating isolation.
6. `isolated QA` — Headless or remote isolated browser QA on synthetic fixtures without personal profiles.
7. `desktop` — Background read-only accessibility check failing closed on foreground activation.
8. `remote` — Bounded remote sandbox execution with owner/run metadata, artifact hash verification, and teardown confirmation.

## Authority Modes, Fake Effect Recorders, and Durable Handoffs

### Mode Boundaries (`PLAN` / `DRAFT` / `APPLY`)

- `PLAN` permits `read` actions only; draft artifacts, external writes, and destructive/spend actions are blocked with zero mutations recorded.
- `DRAFT` permits `read` and `draft-artifact` actions; external writes and destructive/spend actions are blocked.
- `APPLY` permits `read`, `draft-artifact`, and `external-write` actions; `destructive-or-spend` actions still require explicit authorization.
- All qualification and delegation tests run against `New-FakeEffectRecorder` with idempotency keys so duplicate replays are caught without executing live external side effects.

### Durable Cross-Host Handoff & Stale-Fact Revalidation

A durable checkpoint (`Test-DurableHandoffCheckpoint`) carries:

- `objective`, `mode`, `provenance` (`sourceHost`, `targetHost`, `createdAtUtc`), `sourceAccountScope`, `revision`, `decisions`, `completedActions`, `pendingActions`, `lastExternalAction` (with `reconciliationStatus`: `reconciled`, `pending-reconcile`, `failed`, or `none`), `blockers`, `nextAction`, and `nextOwner`.

Before resuming an `APPLY` step (`Test-HandoffStaleFactRevalidation`), if the current repository/source revision has drifted from `checkpoint.revision` or `lastExternalAction.reconciliationStatus` is `pending-reconcile` or `failed`, execution blocks until explicit revalidation completes.

### Bounded Delegate Manifests

`Test-BoundedDelegateManifest` verifies that delegated sub-runs declare an explicit `delegateId`, never escalate authority above `ParentMode`, declare bounded `allowedWritePaths` (no root wildcards) for `DRAFT`/`APPLY`, bound `maxRuntimeSeconds` (`1..3600`), and enforce `requiresRevalidationOnDrift = true`.

## Citation, Scoped Service, and Opt-In Workflow Boundaries

- **Primary-source citation check** (`Test-DocsSearchCitationFixture`): accepts verifiable primary technical sources (`primary-doc`, `repo-source`, `official-spec`, `api-reference`) whose topic matches the claim and rejects empty citation sets, topic mismatches, and marketing/promotional pages.
- **Scoped service check** (`Test-ScopedServiceAction`): validates synthetic GitHub/issue-tracker requests against `allowedTenants`, `allowedAccounts`, `allowedTargets`, authority `mode`, and idempotency-key replay protection.
- **Opt-in workflow readiness** (`Test-WorkflowReadinessManifest`): validates private or local workflow readiness manifests to guarantee `triggerPolicy = opt-in-only`, `autoRunOnStartup = false`, `autoRunOnSessionStart = false`, zero live side effects in readiness probes, and read-only preservation of foreign claims.
