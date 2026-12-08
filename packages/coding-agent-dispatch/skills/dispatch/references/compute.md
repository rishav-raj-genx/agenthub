# On-demand compute lanes

Select by required OS/architecture, toolchain, GUI needs, network/data scope,
deadline, and total expected cost. Prefer already-authorized resources when
suitable. Verify the provider's actual account/API/template support before use.

**Operator preference order, spend caps, and provider exclusions live in the
private overlay** — do not hard-code maintainer-specific bans or a single
vendor preference into this portable file.

1. **Linux agents, builds, tests, analysis, Docker/Compose, isolated browser/Linux desktop** — use an authorized Linux sandbox provider that fits the job; destroy when done.
2. **If that lane cannot** — compare authorized overflow providers on complete job cost, then destroy when done.
3. **Mac / Xcode / Simulator** — real Apple capacity only. Prefer already-funded CI macOS for short non-interactive builds; compare full reservation cost for interactive/desktop work. See `mac.md` / `mac-daytona.md`.
4. **DNS / edge products** are not compute hosts unless the task is explicitly DNS.
5. **Operator workstation** — lightweight orchestration and approved signed-in browser/desktop bridges only; do not treat local VMs/WSL/Docker as the default heavy lane.

Documentation and issue-tracker credits are not VM hosts.

## Destroy

Kill sandboxes/sessions in the same turn after artifacts. No idle paid Macs. No auto-renew reserved Mac days without owner approval.

## Foreground Windows GUI worker

Physical mouse/keyboard takeover (drag, hover, stubborn native dialogs, apps that reject UIA) does **not** run on the interactive desktop beside the owner.

- Queue one foreground GUI job at a time on a **dedicated Windows worker** (authorized remote Windows desktop).
- Prefer **cua-driver** background/UIA on the interactive PC first; escalate to the worker only when background delivery fails or the task requires SendInput-style control.
- Do not install Windows-MCP or Terminator as fleet defaults on the interactive PC.
