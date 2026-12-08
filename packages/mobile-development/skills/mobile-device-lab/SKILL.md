---
name: mobile-device-lab
description: "Drives real iPhones and Android devices (Mobile MCP) and emulators or simulators (Appium MCP): launch, tap, inspect, screenshot, record. Use when testing or debugging a mobile or responsive web app on a device, emulator or simulator. Not for Expo, EAS or store work; use mobile-platform-standard."
---

# Mobile device lab

## Workflow contract

1. Resolve the registered product, target OS, device, and smoke scenario.
2. Run preflight, obtain an exclusive lease, start Appium on demand and execute the smoke scenario. Release only this task's session and lease.
3. Return the device, app identity, smoke verdict, evidence path, and cleanup result.
4. If preflight, lease, or app identity fails, stop before driving the device and record the blocker.

Prefer an **authorized Linux sandbox** for Android-in-container (`android-16`), Gradle/APK templates, and browser/e2e. Retrieve evidence then kill the sandbox. See [E2B Android](https://docs.e2b.dev/use-cases/android) and `references/compute.md`. Overflow providers are compared on complete job cost. Operator preference order lives in the private overlay.

iOS/macOS is not a Linux-sandbox lane: use **ondemand-mac** (`references/mac.md`, `compute.md`). Short jobs = per-second/minute Mac vendors or funded CI; longer = compare authorized Mac reservations with owner price OK (`mac-daytona.md`).

```powershell
$mobile = "$env:LOCALAPPDATA\AgentHub\capabilities\mobile-development\mobile.ps1"
```

## 1. Resolve the product

Look the product up in `registry/mobile-scope.json` first.

| Bucket | Action |
| --- | --- |
| `include` | Drive it. |
| `noNative` | Stop. No native surface intended. |
| `evaluateLater` | Stop. Reserve no mobile identifier. |
| `excludedPendingReposition` | Stop. Identity is frozen. |
| absent | Stop and ask the owner to classify it. |

Only an exact `include` record authorizes product-targeted lab work; a build, repository, domain or remembered decision is not evidence. Where the product has `healthSensitive`, use synthetic fixtures only. Never capture a screenshot, recording or page source from a build showing real patient data, and never persist one. If you cannot confirm the data is synthetic, treat it as real and stop.

## 2. Start and check

```powershell
pwsh -NoProfile -File $mobile start both -Json              # add -SkipIos to avoid waking a Mac session
pwsh -NoProfile -File $mobile check runtime both -Deep -Json
pwsh -NoProfile -File $mobile test deep -Json               # synthetic smoke on both platforms
pwsh -NoProfile -File $mobile remote <productId> -Apk <synthetic.apk> -Package <app.package> -Screenshot <screen.png>
```

The check stops at the first broken layer; fix only that layer. Nothing restarts after a reboot. Cold Appium takes up to 6 minutes, so keep timeouts generous.

## 3. Exclusivity

Hold the lease around anything that mutates a shared emulator or Simulator: build, install, session. An idle probe alone is not permission. Stop if the lease or idle check fails. If Maestro, Xcode or another Appium session is active, wait; never kill another run. Commands: `references/lab-operations.md`.

## References

- `references/compute.md`. Portable compute ladder; operator exclusions in the private overlay. Mac = ondemand-mac (`mac.md`).
- `references/mac.md`. Read before any iOS, Simulator or Xcode work: vendor choice, spin/destroy.
- `references/mac-daytona.md`. Read before proposing a paid Daytona Mac day and for prior Mac test results.
- `references/inner-loop.md`. Read when choosing rebuild vs reload, building or syncing the app under test, build speed, test tools, or web targets.
- `references/lab-operations.md`. Read for the lease and idle-check commands, guest Appium setup, WDA, signing certificates, or Maestro on Android.
- `references/mobile-mcp.md`. Read before driving a real iPhone or Android device with Mobile MCP, or before iOS build and log work with MobileBuildMCP on ondemand-mac.
- `references/physical-iphone.md`. Read when driving or provisioning the iPhone attached to Windows over USB.

Read when executing this skill for its detailed commands and gates. [Workflow detail](references/workflow-detail.md)
