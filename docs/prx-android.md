# Fluxer PRX for Android

The stable OSS variant installs as `com.fluxer.prx` with the launcher label **Fluxer PRX**. The official app keeps its package, account data and public links. Select the self-hosted instance in Fluxer PRX and enter `https://prx-aux.local:8450`. The upstream sign-in screen also offers the official service.

## Trust and build inputs

Obtain the public PEM certificate of the CA that signed the instance certificate. Verify its SHA-256 fingerprint against your trusted CA inventory. Copy that one public certificate to both files below, relative to the repository root.

- `assets/certificates/prx_root.pem` is packaged as a Flutter asset.
- `android/app/src/main/res/raw/prx_root.pem` is packaged as an Android resource.

The two files are ignored by Git. Never supply a CA private key, server key or PKCS#12 bundle. The finished APK contains the public certificate, including its subject metadata. Keep it private if that metadata identifies the operator.

The Dart client adds this trust anchor for HTTPS and WSS on `prx-aux.local:8450`. Android platform clients that use the app's network security configuration trust the anchor on exactly `prx-aux.local`. Android's domain rule covers all ports on that host. Hostname checks stay enabled. Other hosts retain the original app trust policy. The build does not change the device trust store.

## Build a private release for the Fold 7

Use a fresh checkout of this branch. The upstream stable OSS workflow specifies Flutter 3.50.0, JDK 17, Android SDK 37 and Rust with the project's pinned toolchain. Configure the Flutter Android toolchain, SDK build tools and NDK before building. Run these commands from the repository root using a shell with the indicated tools available. Keep the two certificate files in place.

```sh
git submodule update --init --recursive
rustup target add aarch64-linux-android
(cd fluxer && rustup toolchain install && rustup target add aarch64-linux-android)
flutter config --enable-native-assets
dart tool/configure_build.dart --profile=oss
bash tool/apply_macos_pub_overrides.sh
flutter pub get
dart run build_runner build
flutter build apk --release --target-platform android-arm64 \
  --flavor stableUnifiedpush \
  --android-project-arg=fluxer.fdroid=true \
  --dart-define=APP_ENVIRONMENT=stable \
  --dart-define=PRX_LOCAL_CA=true \
  --dart-define=PUSH_PROVIDER=unifiedpush \
  --dart-define=OBSERVABILITY_REPORTING=false
```

The `fluxer.fdroid=true` setting leaves the release unsigned. Omitting it without supplying a private release signing configuration lets upstream Gradle fall back to a **publicly known debug key**. Do not distribute or install an APK signed with that key.

Use your own protected release keystore outside the checkout. For a first installation, generate one with `keytool -genkeypair`, use a distinct alias, enter the passwords at the prompts and retain a protected backup. Future updates require the same signer. Set `PRX_KEYSTORE` to the path of the private keystore. With Android SDK Build Tools on PATH, align and sign the unsigned APK. Enter passwords only at the tool's interactive prompts.

```sh
unsigned=build/app/outputs/flutter-apk/app-stableunifiedpush-release.apk
zipalign -P 16 -f 4 "$unsigned" prx-aligned.apk
apksigner sign --ks "$PRX_KEYSTORE" --ks-key-alias prx-app \
  --out fluxer-prx-release.apk prx-aligned.apk
apksigner verify --verbose --print-certs fluxer-prx-release.apk
aapt dump badging fluxer-prx-release.apk | head -n 1
```

Check the output for your release signer's SHA-256 fingerprint and package `com.fluxer.prx`. The OSS build omits FCM. Receiving notifications requires a compatible UnifiedPush distributor. To build without mobile push, pass `PUSH_PROVIDER=none`.

## Build with the original package ID

To produce a second APK with package ID `com.fluxer`, first save the signed side-by-side APK outside the build output directory. Repeat the same Flutter build command above and add `--android-project-arg=fluxer.originalPackage=true`. Align and sign the result with your private release key and a distinct output name, such as `fluxer-prx-original-id-release.apk`. Verify its certificate with `apksigner verify --verbose --print-certs` and check for package `com.fluxer` in `aapt dump badging`.

Its launcher label is **Fluxer PRX (original ID)**. Both builds use the same local CA rules and custom link schemes. Android rejects a private build as an update to an installed official app with a different signing key. Keep this variant as a build artifact when the official installation and its data must be retained. Omit the extra property for the side-by-side build.

## Install and remove the side-by-side app

Select the intended authorized device by its ADB serial. Installation leaves the official app installed. To remove the custom app and its local data, uninstall only its package.

```sh
adb -s "$FOLD_SERIAL" install -r fluxer-prx-release.apk
adb -s "$FOLD_SERIAL" uninstall com.fluxer.prx
```