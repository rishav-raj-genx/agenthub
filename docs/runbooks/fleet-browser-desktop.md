# Fleet browser, desktop, and compute

Portable defaults for coding-agent hosts. Operator-specific profiles, account maps, instance IDs, preference order, spend caps, and inference routes live in the **private overlay**, not in this public tree.

## Hard default (local interactive session)

Normal local operation must **never** automatically:

- activate another window or switch the owner's active browser tab
- move, click, scroll, or drag using the shared OS pointer
- inject keyboard input into the shared foreground input queue
- overwrite or clear the clipboard
- open foreground dialogs or agent-cursor overlays that interrupt the owner

This applies to startup, normal actions, retries, recovery, and fallbacks. Briefly stealing focus and restoring it is still a failure. An idle period is not permission to take over the desktop.

If an action cannot run without those effects: use an approved **separate interactive desktop**, or report the limitation. Do **not** automatically fall back to foreground control, headed mode, global input, or clipboard paste. Local foreground takeover is a separate mode the owner must explicitly select.

A windowless MCP launcher, a `delivery_mode: background` argument, UIA usage, or a name like `cua-driver` does **not** prove background delivery. Unknown or foreground-required actions must be unavailable in normal local mode through configuration or allowlists, not prose alone.

## Browser

- **Default:** OpenCode Browse on the operator's signed-in browser profiles (select the profile explicitly; never silently substitute).
- **Opt-in:** BrowserSkill (`bsk`) when the task needs Agent Window / shared-control workflows.
- **Isolated QA:** agent-browser / Playwright / remote sandbox — never signed-in personal profiles.
- **MCP launch:** windowless stdio proxy (no console popups). Operators wrap `browse` / `bsk` with a windowless launcher.
- **Skills:** public packages describe the lanes; per-machine routing tables stay in the private overlay / local skill state.
- Prefer browser-native DOM / protocol actions. Verify attachment, navigation, interaction, and cleanup do not activate tabs or windows.

## Desktop

- **Current local posture (2026-12-08):** `cua-driver` is **removed** from fleet host MCP configs and from `registry/mcps.json` pluginOnly keep-notes after focus/input theft (CORE-335 / CORE-336). Do not re-register it until a background-only allowlist is proven. The binary path may remain a directory blocker.
- **Intended local path (only after allowlist):** `cua-driver` background / UIA only (`set_value`, `invoke_menu`, no-focus `launch_app`, read-only window state). Foreground tools (`bring_to_front`, pointer click/drag, `hotkey`, agent cursor overlay, foreground `delivery_mode`) must stay unavailable in normal local mode.
- **Not default:** agent-desktop, Windows-MCP, Terminator, native Codex computer-use on the owner's PC. Keep Codex `notify` empty of `codex-computer-use.exe` and bundled computer-use plugins off.
- **Foreground physical GUI** (drag, stubborn dialogs, full mouse takeover): queue one job at a time on a dedicated Windows worker (remote desktop VM). Escalate only after a verified background path fails, and never by auto-retrying headed/global input locally.
- **Skill:** `fleet-desktop` (local/operator wiring is overlay-owned).

## Compute (lean operator host)

Canonical skill refs: `packages/coding-agent-dispatch/.../compute.md`, mobile lab `mac.md` / `mac-daytona.md`.

1. Prefer an authorized Linux sandbox for work it can do (builds, tests, isolated browser/desktop, analysis).
2. Else compare authorized overflow providers on complete job cost.
3. **Mac:** short non-interactive jobs via already-funded CI when suitable; longer interactive Mac work compares authorized Mac reservations (owner approves spend).
4. DNS/edge products are not compute unless the task is DNS.
5. Operator workstation stays light — approved signed-in browser/desktop bridges and orchestration only.

Private operator mirrors: overlay `global-agent-policy.md`, `guidance/operations.md`, `guidance/fleet-browser-desktop.md`.
