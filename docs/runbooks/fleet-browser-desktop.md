# Fleet browser, desktop, and compute

Portable defaults for coding-agent hosts. Operator-specific profiles, account maps, instance IDs, preference order, spend caps, and inference routes live in the **private overlay**, not in this public tree.

## Browser

- **Default:** OpenCode Browse on the operator's signed-in browser profiles (select the profile explicitly; never silently substitute).
- **Opt-in:** BrowserSkill (`bsk`) when the task needs Agent Window / shared-control workflows.
- **Isolated QA:** agent-browser / Playwright / remote sandbox — never signed-in personal profiles.
- **MCP launch:** windowless stdio proxy (no console popups). Operators commonly wrap `browse` / `bsk` / `cua-driver` with a windowless launcher.
- **Skills:** public packages describe the lanes; per-machine routing tables stay in the private overlay / local skill state.

## Desktop

- **Default:** `cua-driver` background / UIA (`set_value`, `invoke_menu`, no-focus `launch_app`).
- **Not default:** agent-desktop, Windows-MCP, Terminator.
- **Foreground physical GUI** (drag, stubborn dialogs, full mouse takeover): queue one job at a time on a dedicated Windows worker (remote desktop VM). Escalate only after cua-driver background fails.
- **Skill:** `fleet-desktop` (local/operator wiring is overlay-owned).

## Compute (lean operator host)

Canonical skill refs: `packages/coding-agent-dispatch/.../compute.md`, mobile lab `mac.md` / `mac-daytona.md`.

1. Prefer an authorized Linux sandbox for work it can do (builds, tests, isolated browser/desktop, analysis).
2. Else compare authorized overflow providers on complete job cost.
3. **Mac:** short non-interactive jobs via already-funded CI when suitable; longer interactive Mac work compares authorized Mac reservations (owner approves spend).
4. DNS/edge products are not compute unless the task is DNS.
5. Operator workstation stays light — approved signed-in browser/desktop bridges and orchestration only.

Private operator mirrors: overlay `global-agent-policy.md`, `guidance/operations.md`, `guidance/fleet-browser-desktop.md`.
