# Inner loop

Read when choosing between reload and rebuild, speeding a native build, picking a test tool, or testing a web app on a device.

Select compute through `SKILL.md`: E2B first for compatible Android work and authorized remote Apple hardware through `daytona-mac.md` for iOS. The `macvm`, VMnet8 and local guest commands below are historical recovery diagnostics, not default routes or evidence that a VM still exists.

## Reload, don't rebuild

A Debug simulator build embeds no JavaScript; it fetches it from Metro at runtime. Measure build time on the selected worker rather than carrying over timings from a historical guest.

| Change | Cost |
| --- | --- |
| JavaScript, TypeScript, assets | reload |
| `EXPO_PUBLIC_*` value | restart Metro, reload |
| New native dependency | rebuild |
| App config, config plugin, anything under `ios/` | prebuild and rebuild |

Steps:

1. Sync and build the Debug shell once (`build-expo-simulator.sh ... booted --dev`). A red screen on first launch is expected.
2. Run Metro beside the source on the selected worker and verify the device or Simulator can reach it. The local `mobile.ps1 metro ... -Attach` VMnet8 route requires an explicit recovery task; its Android-only fallback uses `-SkipIos`.
3. Update source on that worker and reload the development shell.

## `EXPO_PUBLIC_*` is inlined by Metro

Config must exist on the machine that runs Metro. A source archive may omit gitignored `.env`, producing a build with required values absent. Keep source and Metro on the selected worker and supply only authorized job configuration. Before a Release build, run `scripts/Test-MobileLabAppConfig.ps1 -ProjectPath <app>` (it lists variable names and presence, never values). The historical `Sync-RepoToGuest.ps1 ... -IncludeIgnored 'apps/mobile/.env'` route is recovery-only; use explicit repo-relative paths, never globs, for any authorized transfer.

## Cheaper native builds

- React Native core and Hermes ship prebuilt (including x86_64 simulator slices); every `expo-*` and community pod still compiles from source.
- `build-expo-simulator.sh` builds the host architecture only and enables `ccache` when installed in the guest. `--all-archs` and `--no-ccache` reverse that. `--profile` prints per-phase timings; use it before arguing about where time goes.
- Keep `~/Library/Caches/ReactNative`; a clean prebuild otherwise re-downloads 200 MB.
- Never add `expo prebuild --clean` to a warm path. The script prebuilds only when `ios/` is absent.
- If the log says "reverting to building from source", a prebuilt download failed; fix the network and rebuild.
- Debug does not substitute for Release when the subject is startup time, Hermes bytecode or `__DEV__` behavior.

## Web apps on a device

Test browser targets inside the selected Android sandbox or Mac environment and verify server reachability there. The historical local `mobile.ps1 web <productId> -ProjectPath <app> -Url <url>` path targets both local devices and is recovery-only; `-Platform android` selects its explicit Android-only fallback. Its loopback rewriting uses `10.0.2.2` for Android and VMnet8 for the guest. Do not apply those addresses to a cloud worker or assume that exposing a local dev server makes it remotely reachable.

## Which tool

| Question | Tool |
| --- | --- |
| Does this component or logic behave? | Jest + React Native Testing Library |
| Does this flow still work end to end? | Maestro (committed flows) |
| What is this app doing right now? | Appium MCP (this lab) |

A bug found with Appium should leave a Maestro flow behind. Maestro runs natively on Windows (Java 17+, on `PATH`) and drives development builds; `maestro test --continuous` re-runs on change. Maestro cannot drive a physical iPhone locally. Do not adopt Detox: it needs its own instrumented build and has no supported Expo path on this stack.

Testing Library v14 is async: `await render(...)`, `await fireEvent...`, `await act(...)`. An un-awaited `render` returns a Promise that looks like a broken environment. Jest's `expect` takes one argument. A `console.error` can fail a test where `jest.setup.js` throws on it; the cause is usually a missing `await`, so fix the test.

## The app under test

Place the app artifact where its device server runs: inside the selected Android sandbox or authorized Mac, or on the explicit physical-device host. Address it by `appium:bundleId`.

For JavaScript-only changes, reuse the Debug shell and reload. The following retained example is for an explicitly authorized local recovery task only:

```powershell
ssh macvm 'bash ~/mobile-lab/build-expo-simulator.sh ~/Repos/shmindmaster/<product> "" booted --dev'
pwsh -NoProfile -File $mobile metro <productId> -ProjectPath <repo>\apps\mobile -Attach
```

Rebuild only for a new native dependency, an app config or plugin change, or edits under `ios/`. Before a Release build of an Expo product, run `pwsh -NoProfile -File scripts/Test-MobileLabAppConfig.ps1 -ProjectPath <app>`: a missing `EXPO_PUBLIC_*` value gives a build that succeeds and cannot work. Sync with `$mobile sync <productId> -RepoPath <repo> -GuestPath <guest-path>`; `-IncludeIgnored` takes explicit file paths, never globs.
