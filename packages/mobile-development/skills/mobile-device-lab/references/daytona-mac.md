# Remote Apple hardware for mobile work

Select authorized Apple hardware for iOS builds, Xcode and Simulator work. Reuse a suitable paid reservation with enough time remaining before purchasing more capacity. E2B remains the first route for compatible Android work; E2B credits do not establish entitlement to a Mac at another provider.

For short non-interactive repository builds, first check an already-authorized standard GitHub Actions macOS runner with included compute remaining, where repository policy permits it and cash overage is blocked. Check artifact/cache storage allowances too. This avoids a dedicated reservation minimum; it does not replace a persistent interactive desktop. Use the current [runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing) and [Actions billing rules](https://docs.github.com/en/billing/concepts/product-billing/github-actions).

## Select and quote

1. Read the existing reservation inventory without creating resources. For the configured Daytona account, use `python scripts/daytona_mac.py status`. Keep account identifiers and balances in private runtime records; `DAYTONA_API_KEY` and `DAYTONA_MAC_ORG` are references, never public values.
2. Verify Apple hardware, architecture, OS, Xcode and Simulator compatibility, current capacity, reservation expiry, and any active lease. A historical successful build does not establish current availability.
3. When new capacity is needed, compare the complete current reservation quote: hardware, reservation duration/minimum, mandatory fees, storage/images, transfer, renewal and retained-resource charges. An OS surcharge alone is not the Mac price. Use the provider catalog and current documentation; do not reuse a remembered region, price or reservation period.
4. Apply existing owner authorization and its budget. If the proposed purchase or renewal exceeds that authorization, present the complete quote for owner approval before buying it. Do not ask again for an already authorized action within its limits.

For Daytona, inspect the current [macOS sandbox documentation](https://www.daytona.com/docs/macos-sandboxes/) and catalog for the API version in use. Always pass an explicit reservation when creating a sandbox. Do not rely on organization defaults for automatic reservation purchase, renewal or persistence; read back the effective settings. Treat undocumented or account-unavailable operations as unsupported.

For AWS EC2 Mac, include the **24-hour minimum Dedicated Host allocation** in the quote. Mac is On-Demand, not Spot. Track the instance and Dedicated Host separately: stopping or terminating the instance does not release its host. Release the host when eligible and verify release; retained EBS/snapshots have their own costs. Stop/terminate also triggers a scrubbing period, so batch nearby jobs instead of assuming instant stop/start reuse. See [EC2 Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html), [Mac stop and release](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/mac-instance-stop.html), and [Dedicated Host pricing](https://aws.amazon.com/ec2/dedicated-hosts/pricing/).

## Execute and release

1. Lease the selected worker. Verify its actual toolchain and Simulator runtime rather than applying the historical x86_64 VMware expectations from `registry/mobile-development.json` to Apple silicon.
2. Transfer the scoped source archive and synthetic fixtures; compare hashes before building. Run package installation and build commands appropriate to that project. The existing Daytona helper can wake a known reservation; it is not authority to recreate an expired one.
3. Report Simulator results as **verified on simulator only**. Report physical-device installation, signing and app-flow coverage separately, only when exercised.
4. Retrieve artifacts and verify their sizes/hashes before reservation expiry or cleanup. Configure persistence explicitly when needed, and verify the resulting image or backup. Do not assume stopping creates a backup, that every sandbox persists, or that an expired reservation has a recovery grace period.
5. Release the task's sessions and lease. Disable renewal only for an owned reservation whose authorized use has ended. Cleanup must not stop another task's worker. Record resource state and any remaining storage or reservation charge.

Keep Apple/Expo sign-in and signing identities in the authorized private credential workflow. Do not bake personal browser sessions, account credentials or signing secrets into shared images. USB attachment and account/session portability require separate verification.

## Historical evidence and recovery

On 2026-11-24, a Daytona `m4pro-12c-24g` reservation in `us-east-bos-1`, using `base-macos`, built two Expo apps as unsigned Release Simulator apps. Build times were 406 seconds and 252 seconds, and retrieved artifacts matched their recorded hashes. Installation and the first screen were exercised; signed installs, USB devices and further app flows were not. These are historical results, not a live price, capacity or reservation claim.

Read `forge-mac.md` only for explicitly requested recovery or migration. Its VM instructions are not an active iOS route. No local VM, backup or cloud-resource deletion, existence or recovery is established by this routing change.

## Android

Use E2B's `android-16` template for compatible Android testing and an appropriate SDK template for Gradle builds. Historical Daytona workers lacked `/dev/kvm`; do not assume emulator support from Linux availability. Check any alternative against the actual workload and account. Use a physical device when required. See [E2B Android](https://docs.e2b.dev/use-cases/android).
