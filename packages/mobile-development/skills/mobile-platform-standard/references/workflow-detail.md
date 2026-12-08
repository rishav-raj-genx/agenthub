# Workflow detail


## 2. Baseline

| Layer | Standard |
| --- | --- |
| Framework | Expo SDK 57, React Native 0.86, TypeScript, Expo Router |
| Native | Continuous Native Generation, config plugins, `expo-dev-client` (not Expo Go) |
| Builds | E2B for compatible Android builds; authorized remote Apple hardware for iOS; EAS cloud only for an authorized workload gap |
| Release | EAS Submit, Update, Workflows, Metadata (`store.config.json`), Environment Variables, Credentials |
| Quality | Maestro E2E, Sentry per product, EAS Observe, `expo-doctor` and `expo install --check` in CI |
| Push, links | `expo-notifications` (APNs, FCM v1); Universal Links, Android App Links |
| Versioning | EAS remote versions, `autoIncrement`, `runtimeVersion: { "policy": "fingerprint" }` |

Unchanged native state ships as EAS Update; changed native state builds and submits. Track npm `latest` of `expo`, never prereleases, and pin the EAS CLI version. Target Android 16 / API 36. Verify the selected Mac's architecture, OS and Xcode support; `registry/mobile-development.json` `expectations.xcode` describes historical x86 guest diagnostics only.

## 3. Build placement

Build Android with `gradlew` on an appropriate E2B SDK template. Select iOS capacity through [remote Apple hardware](../../mobile-device-lab/references/daytona-mac.md): `xcodebuild` for a Simulator `.app`, or `eas build --platform ios --profile <p> --local` for an authorized signed `.ipa`. Here `--local` means the selected Mac, not the operator's Windows PC. Commands, signing checks and installing an `.ipa` on a phone: [release infrastructure](release-infrastructure.md).
