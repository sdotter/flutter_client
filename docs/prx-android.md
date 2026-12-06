# Android build with a private instance CA

This branch is based on the official v2026.11.400 release. It retains the upstream Android package ID, label, icon, launcher aliases, link handlers and build flavors. It adds CA trust for one instance. The Dart HTTPS and WebSocket clients support both `prx-aux:8450` and `prx-aux.local:8450`. When the short address is entered, instance discovery keeps first-party endpoints on that short address. Android platform clients use exact hostname rules for `prx-aux` and `prx-aux.local` with no subdomains. Android applies those rules to every port on these two hosts. Normal certificate and hostname verification stays enabled.

## Build inputs

Verify the public CA certificate against your own trust inventory. Copy the same PEM to the following ignored paths.

- `assets/certificates/prx_root.pem`
- `android/app/src/main/res/raw/prx_root.pem`

Never supply private keys or PKCS#12 files at either location. The APK contains the public certificate and its subject metadata. Keep it local if those identify the operator.

Follow the pinned release's `.github/workflows/android-stable-fcm.yml` for the upstream toolchain, submodules, build profile and client configuration. Keep Firebase client configuration and signing material outside version control. Add `--dart-define=PRX_LOCAL_CA=true` to the stable Android release command. Use your own protected signing key. Do not rely on the public upstream debug key. Verify the signed package with `apksigner verify --verbose --print-certs` and `aapt dump badging`.

## Installation

The release package is `com.fluxer` and the app name is **Fluxer**. Android prevents an in-place update when the publisher signatures differ. Replacing an installed official copy requires prior approval to remove it, which clears its local account and settings. Server-side accounts and messages remain on the instance. A private signing key cannot grant access to vendor services restricted to the official signature. To return to the official app, remove the private build and reinstall the original distribution.
