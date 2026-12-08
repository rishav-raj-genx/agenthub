# Workflow detail


## 5. Build, reload and troubleshoot

Reload JavaScript with Metro instead of rebuilding; rebuild only for native changes. Select E2B for compatible Android work and authorized Apple hardware through `daytona-mac.md` for iOS. Read `inner-loop.md` for the app under test. The VMnet8, `macvm` and `vmrun` procedures in `lab-operations.md` are explicit recovery diagnostics, not routine startup instructions.

## 4. Drive

- Android: use adb or the test tool inside the E2B `android-16` sandbox. For an explicitly selected local device, `appium-mobile:select_device` (android), then `appium-mobile:appium_session_management` with `remoteServerUrl` omitted selects the embedded local driver; it does not connect to E2B automatically.
- iOS: obtain `remoteServerUrl` and actual device capabilities from the selected authorized Mac's verified Appium setup. `$mobile catalog device.ios-simulator -Json` gives selection guidance, not a provisioned endpoint. The historical `start ios -Json` route is recovery-only. Do not set `appium:usePrebuiltWDA` on a first session.
- Prefer `appium-mobile:appium_get_page_source` and accessibility ids over screenshots and XPath.
- Web app in mobile browsers: verify server reachability inside the selected worker. The explicit local Android fallback is `$mobile web <productId> -ProjectPath <app> -Url <url> -Platform android`; its local iOS path is recovery-only.
