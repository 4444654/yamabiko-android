// Yamabiko Android client — the 设置 (settings) page.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';
import 'design_page.dart';
import 'logs_page.dart';
import 'per_app_page.dart';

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
    final s = AppState.instance;
    final err = await s.refreshRuleBook();
    if (!mounted) return;
    setState(() => _updating = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err.isEmpty
              ? '规则库已更新至 ${s.chnrouteDate} · ${_thousands(s.chnrouteCount)} 条网段'
              : '规则更新失败：$err',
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
              const PageHeader(title: '设置'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                    const _SectionLabel('分流策略'),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SplitControl(),
                          const SizedBox(height: 16),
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
                                    const SizedBox(height: 3),
                                    Text(
                                      '${s.chnrouteDate.isEmpty ? '—' : s.chnrouteDate} · '
                                      '${_thousands(s.chnrouteCount)} 条网段（每 7 天自动更新）',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: YamabikoColors.greyText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: _updating ? null : _updateRuleBook,
                                child: _updating
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(
                                        '立即更新',
                                        style: TextStyle(
                                          color: YamabikoColors.green,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.split == SplitMode.global
                                ? '所有公网流量均经隧道传输'
                                : '智能分流本地直连与远端隧道流量',
                            style: const TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.greyText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const _SectionLabel('分应用代理'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.apps_outlined,
                            color: YamabikoColors.green,
                            size: 22,
                          ),
                          title: const Text(
                            '分应用代理',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            _perAppLine(s),
                            style: const TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.greyText,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: YamabikoColors.greyText,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const PerAppPage(),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const _SectionLabel('外观与主题'),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SegmentedControl<String>(
                            values: const ['auto', 'light', 'dark'],
                            labels: const ['自动', '浅色', '深色'],
                            value: s.themeMode,
                            onChanged: s.setThemeMode,
                          ),
                          const SizedBox(height: 14),
                          GridView.count(
                            crossAxisCount: 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 2.9,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              for (final p in yamabikoPalettes)
                                _PaletteTile(
                                  palette: p,
                                  selected: p.id == s.palette,
                                  onTap: () => s.setPalette(p.id),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const _SectionLabel('流量'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          value: s.ipLookup,
                          onChanged: s.setIpLookup,
                          title: const Text(
                            'IP 归属查询',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '把没有域名的地址交给 ip-api.com 标注归属，离线时退回只显示 IP',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                    const _SectionLabel('运行诊断'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      // ListTile paints its ink on the nearest Material; with none
                      // inside the card it falls behind the card's colour.
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.bug_report_outlined,
                            color: YamabikoColors.green,
                            size: 22,
                          ),
                          title: const Text(
                            '诊断日志',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: YamabikoColors.greyText,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const LogsPage(),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const _SectionLabel('设计'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.tune,
                            color: YamabikoColors.green,
                            size: 22,
                          ),
                          title: const Text(
                            '设计参数',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '圆角 · 间距 · 字号 · 阴影 · 玻璃材质，随时可调',
                            style: TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.greyText,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: YamabikoColors.greyText,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const DesignPage(),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const _SectionLabel('版本与更新'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.system_update_outlined,
                            color: YamabikoColors.green,
                            size: 22,
                          ),
                          title: const Text(
                            '检查更新',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            updateLine(s),
                            style: const TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.greyText,
                            ),
                          ),
                          trailing: s.updateChecking
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.chevron_right,
                                  color: YamabikoColors.greyText,
                                ),
                          onTap: s.updateChecking
                              ? null
                              : () => onUpdateTap(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Center(
                      child: Text(
                        'Yamabiko v$kAppVersion',
                        style: TextStyle(
                          fontSize: 13,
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
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: YamabikoColors.greyText,
        ),
      ),
    );
  }
}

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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? YamabikoColors.greenSoft
              : (dark ? YamabikoColors.cardDark : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? YamabikoColors.green
                : (dark ? YamabikoColors.tileDark : YamabikoColors.tile),
            width: selected ? 2 : 1.2,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    palette.name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    palette.kana,
                    style: const TextStyle(
                      fontSize: 11,
                      color: YamabikoColors.greyText,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: palette.accent,
                shape: BoxShape.circle,
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 4),
              Icon(Icons.check_circle, size: 16, color: YamabikoColors.green),
            ],
          ],
        ),
      ),
    );
  }
}

String _perAppLine(AppState s) {
  if (s.perAppMode == 'off' || s.perApp.isEmpty) return '关闭 · 全部应用走隧道';
  return s.perAppMode == 'allow'
      ? '仅选中的 ${s.perApp.length} 个应用走隧道'
      : '${s.perApp.length} 个应用不走隧道';
}

String _thousands(int n) {
  final t = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    if (i > 0 && (t.length - i) % 3 == 0) b.write(',');
    b.write(t[i]);
  }
  return b.toString();
}
