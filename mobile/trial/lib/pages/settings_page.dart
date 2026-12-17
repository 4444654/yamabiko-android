// Yamabiko Android client — the 设置 (settings) page.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../config.dart';
import '../models.dart';
import '../main.dart';
import '../widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: '设置'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 4, bottom: 28),
                  children: [
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionHeader('外观'),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            value: s.darkMode,
                            onChanged: s.setDark,
                            title: const Text('深色模式'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ],
                      ),
                    ),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionHeader('网络'),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            value: s.vpnEnabled,
                            onChanged: s.setVpn,
                            title: const Text('系统 VPN'),
                            subtitle: const Text('连接时开启 VpnService，让全部流量走隧道'),
                            contentPadding: EdgeInsets.zero,
                          ),
                          const Divider(height: 24),
                          _kv('SOCKS 代理', CoreAddresses.socksListen),
                          _kv('指标端点', CoreAddresses.metrics),
                          _kv('控制端点', CoreAddresses.control),
                        ],
                      ),
                    ),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionHeader('关于'),
                          const SizedBox(height: 8),
                          _kv('应用', 'Yamabiko for Android'),
                          _kv('内核版本', s.version.isEmpty ? '—' : s.version),
                          _kv('分流默认', s.split == SplitMode.global ? '全局模式' : '规则模式'),
                          const SizedBox(height: 10),
                          const Text(
                            '基于 AFK-in-RL/yamabiko 的 Go 核心（代理模式），'
                            '经 gomobile 绑定运行在本机。隧道连到你自建的 tsubasa 节点。',
                            style: TextStyle(fontSize: 12, color: YamabikoColors.greyText, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(fontSize: 14, color: YamabikoColors.greyText)),
          Text(v, style: const TextStyle(fontSize: 14, fontFamily: 'monospace')),
        ],
      ),
    );
  }
}