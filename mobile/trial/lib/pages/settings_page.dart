// Yamabiko Android client — the 设置 (settings) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import '../app_state.dart';
import '../config.dart';
import '../models.dart';
import '../main.dart';
import '../widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _updating = false;

  Future<void> _updateRuleBook() async {
    if (_updating) return;
    setState(() => _updating = true);
    final err = await AppState.instance.refreshRuleBook();
    if (!mounted) return;
    setState(() => _updating = false);
    final s = AppState.instance;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err.isEmpty
              ? '规则库已更新：${s.chnrouteDate} · ${s.chnrouteCount} 条网段'
              : '更新失败：$err',
        ),
      ),
    );
  }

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
              const PageHeader(title: '设置', trailing: SizedBox.shrink()),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 4, bottom: 28),
                  children: [
                    const _SectionLabel('分流策略'),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SegmentedControl(
                            value: s.split,
                            onChanged: s.setSplit,
                          ),
                          const SizedBox(height: 12),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      '规则库版本',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${s.chnrouteDate.isEmpty ? '—' : s.chnrouteDate} · '
                                      '${s.chnrouteCount} 条网段 (每 7 天自动更新)',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: YamabikoColors.greyText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: _updating ? null : _updateRuleBook,
                                child: Text(_updating ? '更新中…' : '立即更新'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 2, 16, 0),
                      child: Text(
                        s.split == SplitMode.global
                            ? '全部流量走远端隧道'
                            : '智能分流本地直连与远端隧道流量',
                        style: const TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.greyText,
                        ),
                      ),
                    ),
                    const _SectionLabel('外观与主题'),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Seg3(value: s.themeMode, onChanged: s.setThemeMode),
                          const SizedBox(height: 12),
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 3.2,
                            children: [
                              for (final p in yamabikoPalettes)
                                _PaletteTile(
                                  palette: p,
                                  selected: s.palette == p.id,
                                  onTap: () => s.setPalette(p.id),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const _SectionLabel('网络'),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            value: s.vpnEnabled,
                            onChanged: s.setVpn,
                            title: const Text('系统 VPN'),
                            subtitle: const Text('连接时开启 VpnService，让全部流量走隧道'),
                            contentPadding: EdgeInsets.zero,
                          ),
                          const Divider(height: 16),
                          _kv('SOCKS 代理', CoreAddresses.socksListen),
                          _kv('指标端点', CoreAddresses.metrics),
                          _kv('控制端点', CoreAddresses.control),
                        ],
                      ),
                    ),
                    const _SectionLabel('运行诊断'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.description_outlined,
                          color: YamabikoColors.green,
                        ),
                        title: const Text('诊断日志'),
                        subtitle: const Text('最近 500 行：握手、隧道、报错'),
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: YamabikoColors.greyText,
                        ),
                        onTap: () => _showLogs(context),
                      ),
                    ),
                    const _SectionLabel('关于'),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _kv('内核版本', s.version.isEmpty ? '—' : s.version),
                          const SizedBox(height: 8),
                          const Text(
                            '基于 AFK-in-RL/yamabiko 的 Go 核心（代理模式），'
                            '经 gomobile 绑定运行在本机。系统 VPN 由 VpnService 建 TUN，'
                            '交给 hev-socks5-tunnel（tun2socks），每条流先过内置的 SOCKS5 分流路由'
                            '（规则模式国内直连、其余走核心），再走 tsubasa 隧道。',
                            style: TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.greyText,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Text(
                        'Yamabiko v$kAppVersion',
                        style: const TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.greyText,
                        ),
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
        title: const Text('诊断日志'),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                height: 1.4,
              ),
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
}

/// A grey section caption above a card.
class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 14, 16, 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          color: YamabikoColors.greyText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The 自动 / 浅色 / 深色 three-way control.
class _Seg3 extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _Seg3({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.tileDark : const Color(0xFFE3E3E8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _seg('自动', 'auto', dark),
          _seg('浅色', 'light', dark),
          _seg('深色', 'dark', dark),
        ],
      ),
    );
  }

  Widget _seg(String label, String mode, bool dark) {
    final selected = value == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? (dark ? YamabikoColors.cardDark : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? (dark ? Colors.white : Colors.black87)
                  : YamabikoColors.greyText,
            ),
          ),
        ),
      ),
    );
  }
}

/// One Shinkansen colour chip in the 2×3 grid.
class _PaletteTile extends StatelessWidget {
  final YamabikoPalette palette;
  final bool selected;
  final VoidCallback onTap;
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? palette.accentSoft.withOpacity(dark ? 0.24 : 1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? palette.accent
                : (dark ? YamabikoColors.tileDark : YamabikoColors.tile),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: palette.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    palette.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    palette.kana,
                    style: const TextStyle(
                      fontSize: 10,
                      color: YamabikoColors.greyText,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check, size: 16, color: palette.accent),
          ],
        ),
      ),
    );
  }
}

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        k,
        style: const TextStyle(fontSize: 14, color: YamabikoColors.greyText),
      ),
      Flexible(
        child: Text(
          v,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
        ),
      ),
    ],
  ),
);
