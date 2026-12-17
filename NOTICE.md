# NOTICE — Android client

This repository is a derivative of **AFK-in-RL/yamabiko**.

- Upstream: https://github.com/AFK-in-RL/yamabiko
- Base commit: `f45bacfaf9188df1190095ea605d6267aa8cf704` (2026-12-16, "The tools are Go: no Python is left in the tree")
- License: PolyForm Noncommercial License 1.0.0 — see [`LICENSE`](LICENSE). The upstream required notice is kept unchanged in [`NOTICE`](NOTICE): `Required Notice: Copyright 2026 AFK-in-RL (https://github.com/AFK-in-RL)`.

## Changes

All changes are confined to the trial Flutter application under `mobile/trial/`
and the Go module files needed to bind the core for Android.

- `mobile/trial/android/` — new Android platform for the Flutter app:
  package `dev.yamabiko.yamabiko_trial`, `MainActivity`, and
  `YamabikoVpnService` (a Kotlin `VpnService` tun2socks that raises a TUN
  interface and relays TCP/UDP flows to the proxy the Go core listens on at
  `127.0.0.1:1080`, making the proxy-mode core a full-device VPN).
- `mobile/trial/lib/` — the UI rewritten into three pages (运行 / 节点 / 设置):
  `app_state.dart`, `config.dart`, `models.dart`, `widgets.dart`,
  `pages/{run_page,nodes_page,settings_page}.dart`; `main.dart` rewritten.
  The previous single-screen iOS trial files (`report.dart`, `strings.dart`)
  and their tests were removed.
- `mobile/trial/packages/yamabiko_core/` — Android platform added to the
  plugin: `android/build.gradle.kts` (the AAR is a `compileOnly` dependency),
  `android/src/main/kotlin/dev/yamabiko/core/YamabikoCorePlugin.kt`
  (MethodChannel bridge to the gomobile-bound core plus `startVpn` /
  `stopVpn` / `vpnActive`), and the `android` entry in `pubspec.yaml`.
- `go.mod` / `go.sum` — `golang.org/x/mobile` (for `gomobile bind -target=android`)
  and its dependencies added.
- `mobile/trial/tool/build_android_core.sh` — build script for the Go core
  AAR (`gomobile bind -target=android ./mobile`).
- `mobile/trial/README.md` — Android build notes added.
