# On-demand compute lanes

Owner direction 2026-12-08:

1. **E2B for everything it can do** (Linux, agents, builds, tests, browser, Android-in-container, analysis). Spin → work → destroy.
2. If E2B cannot: pick **Daytona or AWS**, whichever is **cheaper for that job** (compare before spend). Destroy when done.
3. **Mac / Xcode / Simulator:** E2B cannot run macOS. Use **ondemand-mac** (per-second/minute Mac vendors) for short jobs; for longer Mac needs compare **Daytona Mac vs AWS EC2 Mac** and take the cheaper option (owner price OK for 24h Mac hosts). See `mac.md`.
4. **Cloudflare = DNS only** (zones/records). Not compute.
5. No local VMware/WSL/Docker. No DigitalOcean / forge hosts.

Context7 / Linear credits are not VM hosts.

## Destroy

Kill sandboxes/sessions in the same turn after artifacts. No idle paid Macs. No auto-renew Daytona Mac days without owner approval.

## Foreground Windows GUI worker

Physical mouse/keyboard takeover (drag, hover, stubborn native dialogs, apps that reject UIA) does **not** run on the interactive desktop beside the owner.

- Queue one foreground GUI job at a time on a **dedicated Windows worker** (Daytona/AWS Windows desktop or an approved on-demand Windows VM).
- Prefer **cua-driver** background/UIA on this PC first; escalate to the worker only when background delivery fails or the task requires SendInput-style control.
- Do not install Windows-MCP or Terminator as fleet defaults on the interactive PC.
