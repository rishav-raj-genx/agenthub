# Lab operations

Read when the guest, Appium setup, WDA, signing certificates or Maestro on Android misbehave, or when building Android on this host.

**2026-12-08:** Local VMware / `D:\VMs` / WSL / Docker are removed. The iOS guest is **ondemand-mac** (`ondemand-mac vendor CLI run …`, `ondemand-mac (vendor SSH/session)`). See `mac.md` and `compute.md`. Sections below that mention `vmrun`, VMnet, or `macvm` are **historical** for the retired local guest and for scripts that still refuse `Invoke-MobileLabVmrunStart`; do not follow them to recreate VMware.

## Guest reachability (ondemand-mac)

```powershell
ondemand-mac vendor CLI status
ondemand-mac (vendor SSH/session) 'uptime'
ondemand-mac vendor CLI run 'xcodebuild -version'
```

The guest auto-stops 15 minutes after the last lease. Keep long builds in the foreground of `mac run` so the lease stays open.

## Retired: local VMware reachability

Local `vmrun` / VMnet DHCP path is retired. `MobileLabGuest.psm1` still contains address-resolution helpers for the old guest; `Invoke-MobileLabVmrunStart` refuses unless `AGENTHUB_ALLOW_LOCAL_VM=1`.

## Guest setup and WDA

- `setup-appium-guest.sh` fails closed: it exits non-zero naming the step when an install is off the registry pin, the doctor times out, fails or runs nothing, or the WDA build fails. It rebuilds WDA only when the xcuitest version, WebDriverAgent version or Xcode build changed (`~/mobile-lab/state/wda-build.key`); `--force-wda` overrides.
- Retire a stale runner with `cleanup-wda-guest.sh <udid>`. Never `pkill` or `simctl shutdown all`; other sessions own those processes.
- `usePrebuiltWDA` loops on `connect ECONNREFUSED 127.0.0.1:8100` unless `xcrun simctl listapps booted | grep -i WebDriverAgent` shows WDA installed.
- Install npm packages in the guest as the user, never with `sudo` (nvm-owned node).
- Appium binds `0.0.0.0` on the single private VMnet8 NIC, because the DHCP address changes. It enables only `*:session_discovery`; deep validation depends on it.
- Ask `xcodebuild -version`; never test for `/Applications/Xcode.app` (xcodes installs `Xcode-<version>.app`).
- `applesimutils` stays uninstalled: its tap is untrusted, a supply-chain decision for the owner (`brew trust wix/brew && brew install applesimutils`).

## macOS VM settings

**ondemand-mac** resources and boot flags are owned by the chosen Mac vendor (`mac.md`). Do not edit a local VMX — there is none. Xcode ceilings in `registry/mobile-development.json` `expectations.xcode` apply to the vendor image in use; Apple-silicon Daytona/AWS Macs are separate.

## Android build on Windows

Every local `gradlew` run fails with `Unable to establish loopback connection` unless TEMP is outside `%LOCALAPPDATA%\Temp` (AF_UNIX sockets are rejected there):

```powershell
$env:TEMP='C:\Temp'; $env:TMP='C:\Temp'
cd <repo>\android; .\gradlew.bat :app:assembleRelease -PreactNativeArchitectures=x86_64
```

Do not use `JDK_JAVA_OPTIONS`; its stderr banner breaks the NDK CMake step. Android Studio is not installed; use `sdkmanager` and `avdmanager`. The AVD name and API come from the registry.

## Signed iOS builds in the guest

"Distribution certificate ... hasn't been imported successfully" usually means the WWDR intermediates are missing, so `security find-identity -v` filters the identity out. Diagnose, then import into the login keychain only (no system trust changes):

```bash
security find-certificate -a -c "Apple Worldwide Developer Relations" -p | openssl x509 -noout -subject -dates
for g in G2 G3 G4 G5 G6; do
  curl -fsSL -o "AppleWWDRCA$g.cer" "https://www.apple.com/certificateauthority/AppleWWDRCA$g.cer"
  security import "AppleWWDRCA$g.cer" -k ~/Library/Keychains/login.keychain-db
done
```

Zero valid identities does not distinguish "no certificate" from "unvalidatable certificate".

## Maestro on Android

Run it from the guest over an SSH reverse tunnel, so one Maestro install covers both platforms and adb keeps its loopback bind:

```bash
ondemand-mac (vendor SSH/session) 'adb kill-server'
ssh -f -N -R 5037:127.0.0.1:5037 ondemand-mac
maestro --device emulator-5554 test flow.yaml
```

Always pass `--device`; bare `maestro test` silently picks the guest's iOS simulator. `ADB_SERVER_SOCKET` configures adb but not Maestro. This PC has no WSL; prefer E2B android-16 when a cloud Android lane is enough.

## Fixed choices

- One device-control MCP server (`appium-mcp`, pin in `registry/mcps.json`); do not add Maestro MCP.
- Android and iOS run concurrently; no reboot or alternation.
- Node versions are not standardized; both runtimes already satisfy the packages.
- `build-expo-simulator.sh` defaults to Release (standalone binary); `--dev` is for development.

## Lease and idle check

Acquire before any build, install or session, and release in `finally`. A successful release confirms that the foreground mutex is free.

```powershell
$root = "$env:LOCALAPPDATA\AgentHub\capabilities\mobile-development\skills\mobile-device-lab\scripts"
$lease = (& "$root\Enter-MobileLabLease.ps1" -Action Acquire -Json | ConvertFrom-Json)
try {
  & "$root\Test-MobileLabIdle.ps1" -GuestIp <ip> -LeaseId $lease.leaseId -Json
  # builds, installs, sessions
}
finally { & "$root\Enter-MobileLabLease.ps1" -Action Release -LeaseId $lease.leaseId -Json }
```

## When it breaks

- "Guest down" is usually a degraded `vmrun list`, not a dead guest. Check SSH first.
- `vmrun start` reporting `Unknown error` means a stopped VMware service (`VMAuthdService`, `VMnetDHCP`, `VMware NAT Service`). From an elevated shell, only when startup names stopped services: `$mobile start ios -RepairVmwareServices -Json`. It never self-elevates.
