# The trial application

One screen around yamabiko's proxy mode on iOS. What it is for, how it is built and how it gets onto a phone are in [../README.md](../README.md).

## Android

The same Flutter application also builds for Android. It uses the same
gomobile-bound Go core (`mobile/mobile.go`, proxy mode) and adds two things the
iOS trial does not have:

- `android/app/src/main/kotlin/dev/yamabiko/yamabiko_trial/YamabikoVpnService.kt`
  — a `VpnService` tun2socks. It raises a TUN interface and relays the TCP
  connections and UDP flows the kernel hands it to the core's SOCKS proxy
  (`127.0.0.1:1080`), so the proxy-mode core covers the whole device.
- Three pages (运行 / 节点 / 设置) in `lib/`: node list and editing
  (`tsubasa://` links included), rule/global split, loss-counter stats, rate
  chart, VPN toggle.

`packages/yamabiko_core/android/` is the plugin's Android platform: a Kotlin
MethodChannel bridge (`YamabikoCorePlugin.kt`) to the core, plus
`startVpn` / `stopVpn` / `vpnActive`. It declares the core AAR as
`compileOnly`; the app module carries the AAR into the APK.

### Building the Android client

Needs Go 1.27.3, JDK 17, Android SDK (platform 36, build-tools 36.0.0) and
Flutter 3.50.x. With `CGO_ENABLED=0` no NDK is needed.

1. Build the Go core AAR (from the repository root):

        mobile/trial/tool/build_android_core.sh

   which runs `go get golang.org/x/mobile/bind@latest`, `gomobile init` and
   `CGO_ENABLED=0 gomobile bind -target=android -androidapi 24 -o
   mobile/trial/packages/yamabiko_core/android/libs/yamabiko.aar ./mobile`.
   The AAR is a build artifact and is not kept in git.

2. Build the app:

        cd mobile/trial
        flutter pub get
        flutter build apk --release --split-per-abi

   The APKs land in `build/app/outputs/flutter-apk/app-<abi>-release.apk`
   (arm64-v8a, armeabi-v7a, x86_64).

The release build is signed with the debug key; install it on a phone with
"install unknown apps" allowed. The first connect shows Android's VPN
permission prompt.
