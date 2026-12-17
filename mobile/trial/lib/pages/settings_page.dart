// Yamabiko Android client — the 设置 (settings) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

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
                            '经 gomobile 绑定运行在本机。系统 VPN 由 VpnService 建 TUN，'
                            '交给 hev-socks5-tunnel（tun2socks），每条流先过内置的 SOCKS5 分流路由'
                            '（规则模式国内直连、其余走核心），再走 tsubasa 隧道。',
                            style: TextStyle(fontSize: 12, color: YamabikoColors.greyText, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionHeader('诊断'),
                          const SizedBox(height: 8),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text('核心日志'),
                            subtitle: const Text('最近 500 行：握手、隧道、报错'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _showLogs(context),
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

  Future<void> _showLogs(BuildContext context) async {
    var text = '';
    try {
      text = await YamabikoCore.logs();
    } catch (e) {
      text = '读取失败: $e';
    }
    if (text.trim().isEmpty) text = '（暂无日志）';
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('核心日志'),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace', height: 1.4),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('复制并关闭'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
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