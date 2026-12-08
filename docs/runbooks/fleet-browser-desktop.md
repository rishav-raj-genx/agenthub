# Fleet browser, desktop, and compute

Local defaults for coding agents on this Windows PC (owner direction 2026-12-08).

## Browser

- **Default:** OpenCode Browse on shared Chrome (personal/Gmail) and Edge (MahumTech/work).
- **Opt-in:** BrowserSkill (`bsk`) for Agent Window / shared-control workflows.
- **Isolated QA:** agent-browser / Playwright / E2B — never the signed-in profiles.
- **MCP launch:** `~\.local\bin\mcp-windowless.exe` (no black console popups).
- **Skills:** `fleet-browser` + `~\.agents\skills\fleet-browser\routing.json`.

## Desktop

- **Default:** `cua-driver` background / UIA (`set_value`, `invoke_menu`, no-focus `launch_app`).
- **Not default:** agent-desktop, Windows-MCP, Terminator.
- **Foreground physical GUI** (drag, stubborn dialogs, full mouse takeover): queue one job at a time on a dedicated Windows worker (Daytona/AWS Windows desktop or approved on-demand Windows VM). Escalate only after cua-driver background fails.
- **Skill:** `fleet-desktop`.

## Compute (lean Windows host)

Canonical skill refs: `packages/coding-agent-dispatch/.../compute.md`, mobile lab `mac.md` / `mac-daytona.md`.

1. **E2B** for everything it can do (builds, tests, browser/desktop sandboxes, Android-in-container).
2. Else **Daytona or AWS**, whichever is cheaper for that job.
3. **Mac:** ondemand-mac for short jobs; longer = cheaper of Daytona Mac vs AWS Mac (owner approves spend).
4. **Cloudflare = DNS only** (not compute).
5. No local VMware / WSL / Docker / forge / DigitalOcean compute hosts.

Private policy mirrors: `agenthub-private/global-agent-policy.md`, `guidance/operations.md`.

## Absorbed session

Work from Grok session `2739b7d0` (C: cleanup → remote compute fleet policy) was absorbed into this fleet standardization track and that session was archived.
