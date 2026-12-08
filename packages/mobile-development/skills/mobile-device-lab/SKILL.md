---
name: mobile-device-lab
description: "Drives real iPhones and Android devices (Mobile MCP) and emulators or simulators (Appium MCP): launch, tap, inspect, screenshot, record. Use when testing or debugging a mobile or responsive web app on a device, emulator or simulator. Not for Expo, EAS or store work; use mobile-platform-standard."
---

# Mobile device lab

## Workflow contract

1. Resolve the registered product, target OS, device, and smoke scenario.
2. Select authorized compute, run preflight, obtain an exclusive lease, and execute the scenario. Start Appium only when needed.
3. Retrieve and verify artifacts before cleanup. Release only this task's sessions, leases and resources.
4. Return the actual environment, app identity, smoke verdict, evidence path, cost and cleanup result. Stop on a failed scope, preflight, lease or identity check.

Use E2B's `android-16` template first for compatible Android tests. The `remote` command installs a synthetic APK, launches its declared package and retrieves a screenshot. Run adb or Maestro inside that sandbox for interaction. Prefer E2B with an appropriate Android SDK template for Gradle/APK builds. Use physical hardware when the test requires it. See [E2B Android](https://docs.e2b.dev/use-cases/android).

Run iOS builds and Simulator work on authorized remote Apple hardware. Reuse a suitable paid reservation first; compare complete current quotes when capacity must be acquired. Honor existing authorization and its budget. Read `references/daytona-mac.md` before selecting or releasing a Mac. VMware and forge instructions are recovery-only; they do not establish that a VM, backup or cloud resource exists.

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

Require an exact `include` record; a build, repository or remembered decision does not establish eligibility. For `healthSensitive` products, use synthetic fixtures only. Never capture or persist screenshots, recordings or page source containing real patient data. Stop if synthetic data cannot be confirmed.

## 2. Start and check

```powershell
pwsh -NoProfile -File $mobile catalog build.ios-simulator -Json
pwsh -NoProfile -File $mobile remote <productId> -Apk <synthetic.apk> -Package <app.package> -Screenshot <screen.png>
```

Catalog lookup does not provision a Mac. Check the selected worker's OS, architecture, Xcode, Simulator runtime and Appium readiness. Local guest commands require the explicit recovery exception; do not enable it for routine work.

## 3. Exclusivity

Hold an exclusive lease around builds, installs and sessions on a shared emulator or Simulator. An idle probe grants no permission. Wait for active Maestro, Xcode or Appium work; never kill another run.

## References

- `references/daytona-mac.md`. Read when selecting, using or releasing remote Apple hardware.
- `references/forge-mac.md`. Read for explicitly requested recovery or migration of historical VM contents.
- `references/inner-loop.md`. Read for rebuild/reload and test-tool choices; apply the compute selection above.
- `references/lab-operations.md`. Read for leases, Appium, WDA and explicit local recovery diagnostics.
- `references/mobile-mcp.md`. Read for Mobile MCP or MobileBuildMCP; select the Mac through the current route above.
- `references/physical-iphone.md`. Read for USB iPhone control, provisioning and supported alternatives.

Read when executing this skill for its detailed commands and gates. [Workflow detail](references/workflow-detail.md)
