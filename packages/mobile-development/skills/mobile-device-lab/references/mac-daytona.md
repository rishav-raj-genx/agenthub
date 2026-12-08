# macOS on Daytona

Default Mac lane is **ondemand-mac** (short per-second/minute vendors). Daytona Mac is a **24h prepaid** option — compare **list price vs AWS EC2 Mac** for the same window and take the **cheaper**; **owner must approve** the dollar amount before buy/renew.

Linux sandboxes cannot do macOS. Operator-specific provider bans and cost IDs live in the private overlay (`guidance/mac-daytona.md` when present).

**Status (historical 2026-11-24):** `m4pro-12c-24g` built two Expo Simulator apps successfully. Org key `DAYTONA_API_KEY`; `scripts/daytona_mac.py` enforces `DAYTONA_MAC_ORG`.

## Rules

1. Prefer ondemand-mac for short work.
2. For a day-scale Mac: price Daytona vs AWS; owner approves; always pass `reservation: <id>` on Daytona (org auto-reserve is on).
3. Turn renewal off when done (`scripts/daytona_mac.py stop`).
4. Pull artifacts; label sandboxes; clean only your `run` labels.
5. Agents never hold Apple/Expo logins.

`daytona-run.mjs` = Linux only. Android emulator: E2B `android-16`, not Daytona KVM.
