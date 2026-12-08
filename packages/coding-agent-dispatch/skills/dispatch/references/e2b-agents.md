# Remote execution and E2B coding-agent handoff

- [Common execution contract](#common-execution-contract)
- [Capability routes](#capability-routes)
- [Choose a lifecycle](#choose-a-lifecycle)
- [Agent templates](#agent-templates)
- [Return code changes](#return-code-changes)
- [Pause and resume across processes](#pause-and-resume-across-processes)

## Common execution contract

Use E2B first for supported work within the current authorized workspace policy.
Read the private overlay's operations guidance for account selection, wrapper
paths, usable credits, expiry, spend authorization and limits. Keep those values
and all runtime receipts private. A key or published template proves neither
allowance nor permission to run a disabled host. Never probe availability with
a paid run, enable overages, or switch to a paid fallback without authorization.
An unknown balance is not available credit; record the missing gate before launch.

Put these slots in every remote task brief and maintain them through handoff:

| Slot | Record |
| --- | --- |
| Ownership | Task/claim, owner, agent, run ID and exclusive write scope |
| Environment | Required OS/architecture/capability, provider/API version, template/image and resources |
| Lease | Sandbox ID after creation, creation time, running deadline, intended pause retention or deletion time |
| Allowance | Approved credit/budget reference, current availability, maximum job cost and maximum concurrent workers |
| Source | Repository, committed revision, task checkout and explicitly uploaded inputs |
| Artifacts | Required outputs, destination outside the sandbox and hash/restore checks |
| Cleanup receipt | Exit status, verified artifact locations, requested cleanup, observed final provider state and residual storage/reservation cost |

This is an agent coordination contract, not an implemented lease service or
cross-provider budget enforcer. Existing helpers enforce only their documented
checks. Record unknown cost or cleanup state honestly and follow up through the
authorized provider surface. Do not count closing a client as releasing compute.

Give concurrent tasks separate checkouts and separate browser/desktop sessions.
Reuse an environment only when its owner, run, source and remaining allowance
match the task; recover an existing run before creating another. Keep Git,
package installation, builds and SQLite on sandbox-local disk. Copy completed
outputs to approved durable storage. E2B's [Volumes beta limitations](https://docs.e2b.dev/faq/volumes-beta-limitations.md)
make a shared mutable worktree unsuitable for concurrent agents. Never put
credentials or browser profiles in templates, source bundles or handoff archives.

## Capability routes

| Need | Select and verify |
| --- | --- |
| Linux development, scripts, builds and tests | E2B first. Size the template for the workload; check the account's continuous-runtime and concurrency limits. |
| Docker / Compose | E2B's [Docker template](https://docs.e2b.dev/template/examples/docker.md); run the engine in the sandbox. The provider recommends at least 2 CPU / 2 GiB RAM. A local Docker engine or WSL is not required for the remote runner. |
| Isolated browser or Linux GUI | E2B [Desktop](https://docs.e2b.dev/use-cases/computer-use.md), with one sandbox desktop per worker. It does not inherit the workstation's Chrome/Edge sign-in. |
| Existing logged-in browser | Use the host's approved existing-profile bridge locally, with one agent owning each tab. Keep the task in that profile; do not copy cookies or credentials into cloud desktops. |
| Native Windows | Check the account's documented Daytona legacy Windows API before selection; otherwise use authorized AWS Windows. The [Daytona v2 page](https://www.daytona.com/docs/windows-sandboxes.md) marks Windows as coming soon. Do not substitute Linux desktop or assume legacy and v2 SDK contracts match. |
| macOS / Xcode | For short non-interactive repository builds, check an already authorized standard [GitHub Actions macOS runner](https://docs.github.com/en/billing/concepts/product-billing/github-actions) with remaining included allowance; no paid fallback or persistent desktop is implied. Otherwise reuse eligible authorized Apple hardware. Compare the full [Daytona Mac reservation](https://www.daytona.com/docs/macos-sandboxes) with [EC2 Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html): minimum billing period, whole-host price, renewal, storage and release. Quote before purchasing; batch work within the paid period and disable renewal for one-off work. |
| GPU inference or training | Use an existing authorized remote endpoint or the private AWS GPU policy. [E2B is CPU-only](https://docs.e2b.dev/faq/gpu-support.md), including BYOC. [Daytona v2 GPU](https://www.daytona.com/docs/gpu-sandboxes.md) is marked coming soon; verify legacy availability before any optional route. |

Provider capabilities, prices and plan limits change. Verify against the chosen
API and account rather than using an older CLI example as availability evidence.
Use [E2B billing](https://docs.e2b.dev/billing.md) and [pricing](https://e2b.dev/pricing),
or [Daytona pricing](https://www.daytona.com/pricing), for the job estimate.
Credits cover eligible usage only; they do not establish unlimited entitlement.
Include retained disks, snapshots and Mac reservations in the cleanup receipt.
Stopping a Mac guest does not release the host or cancel its paid minimum.

## Choose a lifecycle

| Work | Existing helper and behavior |
| --- | --- |
| Reproducible disposable job | Repository `scripts/e2b-run.mjs`, or the approved private wrapper: transfers committed HEAD, streams output, hash-checks requested `--get` files and attempts to kill the sandbox in cleanup, **including after export failure**. Do not rely on recovery from it. |
| Agent edits or valuable outputs that need recovery | This skill's `e2b-session.mjs`, or its approved private wrapper: explicit start/run/export/finish; owner/run checks; pauses after incomplete work or export failure so downloads can be retried. |

Choose the resumable helper before work starts if loss of the only output would
matter. A successful one-shot export does not preserve the sandbox. Its failed
export is not a request to retain it. Keep explicit timeouts within the account's
plan ceiling; the helper's accepted argument range is not a provider entitlement.
Inspect cleanup failures and record the surviving ID; never kill unrelated work.

The session helper enforces bounded paused retention for new sessions; it does
not enforce dollar budgets or idle detection. E2B pauses preserve files and
memory without running compute charges. Separately created snapshots and
templates are outside the session's retention policy: keep only authorized
reusable copies with an owner and expiry. No permanent warm fleet or scheduled
local service is created by this workflow.

## Agent templates

Select an agent whose account and execution route are already authorized.
Provider sign-in and inference access are separate from E2B access. A published
template does not override the fleet's retained-host or dispatch policy.

For repository-wiki work with Codex, Claude Code, OpenCode, Cursor,
Antigravity, GitHub Copilot CLI or Kiro, add `--openwiki` to the one-shot
wrapper before the agent command. It installs OpenWiki and configures all seven
inside that sandbox. Initialize the wiki explicitly and retrieve or commit the
generated `openwiki/` directory to preserve it. The resumable session and ACP
launchers do not use this bootstrap.

E2B documents templates for [Amp](https://docs.e2b.dev/agents/amp) (`amp`),
[Antigravity CLI](https://docs.e2b.dev/agents/antigravity-cli) (`antigravity` template, `agy` executable),
[Claude Code](https://docs.e2b.dev/agents/claude-code) (`claude`),
[Codex](https://docs.e2b.dev/agents/codex) (`codex`),
[GitHub Copilot CLI](https://docs.e2b.dev/agents/copilot-cli) (`copilot`),
[Devin for Terminal](https://docs.e2b.dev/agents/devin) (`devin`),
[Grok Build](https://docs.e2b.dev/agents/grok) (`grok`) and
[Kiro](https://docs.e2b.dev/agents/kiro) (`kiro`). Provider sign-in and inference
access are separate from E2B access. Do not copy host login files or credentials
into a sandbox. E2B also documents [ACP](https://docs.e2b.dev/agents/acp);
verify the live integration and its authentication before use. See `e2b-acp.md` for the E2B ACP route. The separate
Cline ACP client in this package targets a local child.

[Cursor Self-Hosted Machines](https://docs.e2b.dev/agents/cursor) use the `cursor-agents` template for a
dispatcher and separate workers and require Cursor Enterprise and an eligible
service account. They are not the existing local Cursor CLI dispatch route.
[Claude Toolsets](https://docs.e2b.dev/agents/claude-toolsets) provide Claude SDK toolsets backed by an E2B desktop sandbox, and [e2e](https://docs.e2b.dev/agents/e2e)
provides E2B-backed Android (`android-16`) and browser test providers, with a custom Playwright-based browser template. Neither is a drop-in
replacement for `Invoke-CodingAgent.ps1`.

## Return code changes

Upload `e2b-handoff.sh` from this skill alongside the task script with `--put`.
At the end of the sandbox job, including after an agent failure, run
`bash /tmp/e2b-handoff.sh /tmp/handoff.tar.gz` from the checkout and retrieve
`/tmp/handoff.tar.gz` with `--get`. The bundle contains the source revision,
working-tree status, a binary-capable patch against that revision, and a tar of
untracked, non-ignored files. Review those files for sensitive material before
sharing. Check the baseline and inspect the patch and untracked archive before
applying them in an appropriate checkout. The archive is never applied
automatically. Submodule contents and ignored files are not included.

Place an authorized, non-interactive agent command in a local job script.
Finish that script with the following so the bundle is produced even when the
agent exits unsuccessfully:

```bash
set +e
# Run the configured agent and any follow-up turns here.
agent_exit=$?
set -e
bash /tmp/e2b-handoff.sh /tmp/handoff.tar.gz
exit "$agent_exit"
```

Use the resumable helper for edits that need recovery. Resolve `$skillDir` from
the host-provided skill location, not a guessed cache. These public helper
examples assume `E2B_API_KEY` was supplied through the approved runtime path;
use the private wrapper when the workspace policy requires it. Pass absolute
paths for the job, handoff script and local output:

```powershell
$session = Join-Path $skillDir 'e2b-session.mjs'
node $session run --owner <project> --run <run-id> --id <sandbox-id> --minutes 15 `
  --put <skill-dir>/e2b-handoff.sh=/tmp/e2b-handoff.sh `
  --get /tmp/handoff.tar.gz=<local-output>/handoff.tar.gz --script <job-script> --pause
```

Both helpers retrieve the bundle after a normal nonzero exit as well as success.
An interrupted, timed-out or terminated process may not reach the handoff step.

## Pause and resume across processes

`start` uploads committed HEAD, records owner, run and revision in sandbox
metadata and pauses the sandbox. Save the JSON `id` and `pausedRetentionMs` in
the task's private lease record. Each `run` validates owner/run before
reconnecting, executes the local script in `/home/user/repo`, and requires
`--pause` or `--finish`. Uncommitted local changes are not sent.

Set `--minutes` within the account's actual continuous-runtime limit and the
helper's 120-minute ceiling. New sessions use `--paused-retention-hours 24` by
default; override on `start` with a whole number from 1 to 168. This seven-day
ceiling is the launcher's policy, not E2B's maximum. The clock runs while paused
and unused, restarting at each pause; provider deletion can follow expiry by a
few minutes. Retrieve outputs before expiry and finish completed sessions.
Running timeout behavior remains `onTimeout: 'kill'`; retention is not an
auto-pause guarantee. Existing sessions are unchanged, and `run`, `export` and
`finish` do not accept the retention flag. See [E2B persistence](https://docs.e2b.dev/sandbox/persistence.md)
for the provider lifecycle.

```powershell
$session = Join-Path $skillDir 'e2b-session.mjs'
node $session start --owner <project> --run <run-id> --repo <repo> --template <template> --minutes 15 --paused-retention-hours 24 --pause
node $session run --owner <project> --run <run-id> --id <sandbox-id> --minutes 15 --script <task-script> --pause
node $session export --owner <project> --run <run-id> --id <sandbox-id> --minutes 5 --get <sandbox-file>=<local-file> --finish
```

`run` supports repeatable `--put <local>=<sandbox>` and `--get
<sandbox>=<local>`. Downloads are hash-checked and refuse to overwrite different
existing files. If an export fails, the launcher attempts to pause even when
`--finish` was selected. Retry the downloads without running the agent again:

```powershell
node $session export --owner <project> --run <run-id> --id <sandbox-id> --minutes 5 --get <sandbox-file>=<local-file> --pause
```

Previously downloaded files with matching hashes are accepted during a retry.
Select `--finish` on a successful export only after all required outputs are
accounted for. Before `--finish`, create and retrieve the handoff bundle above.
To end a paused session separately, use `finish --owner <project> --run <run-id>
--id <sandbox-id>`. If a pause fails, the error includes the sandbox ID so the
session can be recovered or terminated. Runtime timeout applies while running.

E2B's Codex example records the `thread.started` ID from JSON output and calls
`codex exec resume` in the same sandbox. Preserve that ID with the sandbox ID
for a subsequent turn. Provider-specific session and authentication behavior
must be verified for the chosen agent. Never transfer login state as a handoff
artifact.

On a clean host, `node <skill-dir>/e2b-session.mjs setup` installs the pinned
SDK without launching a sandbox or requiring the workspace credential. Other
session commands also install it on demand.
