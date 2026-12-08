# ondemand-mac (iOS / Xcode / Simulator)

E2B cannot run macOS. Lane id: **ondemand-mac**. For Mac work:

1. **Short jobs:** per-second/minute Apple-silicon sandboxes (e.g. offstage ~$1.10/h; Revyl / Namespace / Limrun). Spin → build → pull artifacts → **destroy same turn**.
2. **Longer / full-day:** compare **Daytona Mac** vs **AWS EC2 Mac** list price for the window you need; use whichever is cheaper. 24h Mac hosts need **owner price approval** before buy/renew (`mac-daytona.md` for Daytona).

Cloudflare is DNS/edge only, not Mac compute. Operator-specific provider bans live in the private overlay.

Agents never hold Apple/Expo logins or print vendor keys. USB iPhone on this PC: `physical-iphone.md`.
