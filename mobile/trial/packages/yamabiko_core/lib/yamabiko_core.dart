// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'package:flutter/services.dart';

/// yamabiko's proxy mode, running inside the application: the calls of the Go
/// package `mobile`, one for one.
class YamabikoCore {
  static const MethodChannel _channel = MethodChannel('yamabiko_core');

  /// Starts the proxy the configuration describes (yamabiko's TOML with
  /// `socks-listen` set) and completes when it is listening. Throws a
  /// [PlatformException] whose message says why when it could not start.
  static Future<void> start(String config) =>
      _channel.invokeMethod<void>('start', config);

  /// Stops the proxy and completes when it has ended.
  static Future<void> stop() => _channel.invokeMethod<void>('stop');

  /// Whether a proxy is running.
  static Future<bool> running() async =>
      await _channel.invokeMethod<bool>('running') ?? false;

  /// The address the proxy listens on (SOCKS5 and HTTP CONNECT), or nothing.
  static Future<String> listening() async =>
      await _channel.invokeMethod<String>('listening') ?? '';

  /// Why the proxy last ended by itself, or nothing.
  static Future<String> lastError() async =>
      await _channel.invokeMethod<String>('lastError') ?? '';

  /// What the client has logged since the last call, a line each.
  static Future<String> logs() async =>
      await _channel.invokeMethod<String>('logs') ?? '';

  /// The release, the wire protocol and what does the error correction's
  /// arithmetic on this processor.
  static Future<String> version() async =>
      await _channel.invokeMethod<String>('version') ?? '';

  /// Raises the system VPN that feeds the proxy all of the phone's traffic.
  /// [socks] is the address the core listens on; [rule] picks the split:
  /// China addresses leave directly, the rest through the tunnel (false
  /// tunnels everything). Completes true once the tunnel is up; false when
  /// the permission was refused.
  static Future<bool> startVpn(String socks, {bool rule = true}) async =>
      await _channel.invokeMethod<bool>(
          'startVpn', {'socks': socks, 'rule': rule}) ??
      false;

  /// Lowers the VPN tunnel.
  static Future<bool> stopVpn() async =>
      await _channel.invokeMethod<bool>('stopVpn') ?? false;

  /// Whether the VPN tunnel is currently up.
  static Future<bool> vpnActive() async =>
      await _channel.invokeMethod<bool>('vpnActive') ?? false;

  /// The rule book's date and size: `"2026-12-17|8796"` (date `|` count).
  static Future<String> chnrouteInfo() async =>
      await _channel.invokeMethod<String>('chnrouteInfo') ?? '';

  /// Fetch a fresh China IPv4 list from Loyalsoldier/geoip's cn.txt and use
  /// it for the split.
  static Future<void> updateChnroute() =>
      _channel.invokeMethod<void>('updateChnroute');
}
