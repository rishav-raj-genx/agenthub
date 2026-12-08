# Fleet browser, desktop, and compute

Portable defaults for coding-agent hosts. Operator-specific profiles, account maps, instance IDs, and inference routes live in the private overlay (`agenthub-private`), not in this public tree.

## Browser

- **Default:** OpenCode Browse on the operator's signed-in browser profiles (select the profile explicitly; never silently substitute).
- **Opt-in:** BrowserSkill (`bsk`) when the task needs Agent Window / shared-control workflows.
- **Isolated QA:** agent-browser / Playwright / remote sandbox — never signed-in personal profiles.
- **MCP launch:** windowless stdio proxy (no console popups). On this fleet: `mcp-windowless.exe` wrapping `browse` / `bsk` / `cua-driver`.
- **Skills:** public packages describe the lanes; per-machine routing tables stay in the private overlay / local skill state.

## Desktop

- **Default:** `cua-driver` background / UIA (`set_value`, `invoke_menu`, no-focus `launch_app`).
- **Not default:** agent-desktop, Windows-MCP, Terminator.
- **Foreground physical GUI** (drag, stubborn dialogs, full mouse takeover): queue one job at a time on a dedicated Windows worker (remote desktop VM). Escalate only after cua-driver background fails.
- **Skill:** `fleet-desktop` (local/operator wiring is overlay-owned).

## Compute (lean operator host)

Canonical skill refs: `packages/coding-agent-dispatch/.../compute.md`, mobile lab `mac.md` / `mac-daytona.md`.

1. **E2B** for everything it can do (builds, tests, browser/desktop sandboxes, Android-in-container).
2. Else **Daytona or AWS**, whichever is cheaper for that job.
3. **Mac:** ondemand-mac for short jobs; longer = cheaper of Daytona Mac vs AWS Mac (owner approves spend).
4. **Cloudflare = DNS only** (not compute).
5. No local VMware / WSL / Docker / forge / DigitalOcean compute hosts.

Private policy mirrors (operators): `agenthub-private/global-agent-policy.md`, `guidance/operations.md`, `guidance/fleet-browser-desktop.md`.
