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
  `YamabikoVpnService` (a Kotlin `VpnService` that raises a TUN interface and
  hands its descriptor to hev-socks5-tunnel, see Third-party below). The
  flows are served by `mobile/router.go`: a SOCKS5 router that passes them to
  the Go core's local proxy (`127.0.0.1:1080`) and, in rule mode, dials
  mainland-China destinations out of the phone directly (`mobile/split.go`).
  `mobile/socks5.go` is the SOCKS5 client (CONNECT + UDP ASSOCIATE).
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

## Third-party

- [`hev-socks5-tunnel`](https://github.com/heiher/hev-socks5-tunnel) 2.21.0
  (`mobile/trial/android/app/libs/hev-socks5-tunnel.aar`, unmodified prebuilt
  AAR from its GitHub release) — MIT License, Copyright (c) 2020-2026 heiher.
  Used as the Android tun2socks behind the system VPN.
- Rule data: [`Loyalsoldier/geoip`](https://github.com/Loyalsoldier/geoip)
  `release/text/cn.txt` — the mainland-China IPv4 CIDRs embedded in
  `internal/chnroute/chnroute.txt` and refreshed in place by the app
  (`mobile/chnroute.go`). Same source as the iOS client.
