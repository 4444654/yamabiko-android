// Yamabiko Android client — the 导入节点 (import) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'node_edit_page.dart';

class ImportNodePage extends StatefulWidget {
  const ImportNodePage({super.key});

  @override
  State<ImportNodePage> createState() => _ImportNodePageState();
}

class _ImportNodePageState extends State<ImportNodePage> {
  static const int _previewLimit = 10;

  final TextEditingController _link = TextEditingController();
  final TextEditingController _remark = TextEditingController();
  bool _importing = false;

  @override
  void dispose() {
    _link.dispose();
    _remark.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData('text/plain');
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('剪贴板为空');
      return;
    }
    setState(() => _link.text = text);
  }

  /// True when [s] is `host:port` with a port in 1..65535.
  static bool _hostPort(String s) {
    final i = s.lastIndexOf(':');
    if (i <= 0) return false;
    final p = int.tryParse(s.substring(i + 1));
    return p != null && p >= 1 && p <= 65535;
  }

  Future<void> _import() async {
    if (_importing) return;
    final raw = _link.text.trim();
    if (raw.isEmpty) {
      _toast('请输入 tsubasa:// 节点链接或 主机:端口');
      return;
    }
    final parsed = NodeConfig.parseLinks(raw);
    if (parsed.nodes.isEmpty) {
      if (parsed.invalidCount > 0 || raw.contains('://')) {
        _toast('无效的 tsubasa:// 链接，请检查主机与端口');
        return;
      }
      // A single bare host:port opens the manual form prefilled with it; it
      // still needs the 连接密钥 that the server shares separately.
      if (raw.contains('\n') || raw.contains('\r')) {
        _toast('未找到有效的 tsubasa:// 链接');
        return;
      }
      if (!raw.contains(':')) {
        _toast('格式错误：需要包含 主机:端口');
        return;
      }
      if (!_hostPort(raw)) {
        _toast('服务器地址无效，请检查 主机:端口');
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NodeEditPage(
            existing: NodeConfig(
              name: _remark.text.trim(),
              server: raw,
              password: '',
            ),
          ),
        ),
      );
      return;
    }

    final remark = _remark.text.trim();
    final isBatch = parsed.nodes.length > 1;
    final toImport = (!isBatch && remark.isNotEmpty)
        ? [parsed.nodes.first.copyWith(name: remark)]
        : parsed.nodes;

    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _importing = true);
    try {
      final added = await AppState.instance.addNodes(
        toImport,
        skipDuplicates: true,
      );
      if (!mounted) return;
      final skipped = toImport.length - added;
      if (added == 0) {
        messenger.showSnackBar(
          const SnackBar(content: Text('节点已存在，未重复导入')),
        );
        return;
      }
      final parts = <String>['已导入 $added 个节点'];
      if (skipped > 0) parts.add('跳过 $skipped 个重复');
      if (parsed.invalidCount > 0) {
        parts.add('忽略 ${parsed.invalidCount} 条无效链接');
      }
      messenger.showSnackBar(SnackBar(content: Text(parts.join('，'))));
      nav.pop();
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final raw = _link.text.trim();
    final canImport = raw.isNotEmpty && !_importing;
    final parsed = NodeConfig.parseLinks(raw);
    final isBatch = parsed.nodes.length > 1;
    final remark = _remark.text.trim();

    final existingLinks = <String>{
      for (final n in AppState.instance.nodes) n.toLink(),
    };
    final seen = <String>{...existingLinks};
    final preview = <({NodeConfig node, String skipLabel})>[];
    var newCount = 0;
    for (final n in parsed.nodes) {
      final effective = (!isBatch && remark.isNotEmpty)
          ? n.copyWith(name: remark)
          : n;
      final link = effective.toLink();
      final skipLabel = existingLinks.contains(link)
          ? '已存在'
          : (seen.add(link) ? '' : '重复');
      if (skipLabel.isEmpty) newCount++;
      preview.add((node: effective, skipLabel: skipLabel));
    }
    final dupCount = preview.length - newCount;
    final actionLabel = isBatch && newCount > 0 ? '导入（$newCount）' : '导入';

    final summary = <String>[
      if (preview.isNotEmpty) '已识别 ${preview.length} 个节点',
      if (dupCount > 0) '跳过 $dupCount 个重复',
      if (parsed.invalidCount > 0) '忽略 ${parsed.invalidCount} 条无效',
    ];
    final shownCount = preview.length > _previewLimit
        ? _previewLimit
        : preview.length;

    return Scaffold(
      backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
      appBar: AppBar(
        backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: const Text(
          '导入节点',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(
              fontSize: 15,
              color: YamabikoColors.muted(context),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: canImport ? _import : null,
            child: Text(
              actionLabel,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: canImport
                    ? YamabikoColors.green
                    : YamabikoColors.muted(context),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
            child: Text(
              '粘贴服务端分享的一条或多条 tsubasa:// 链接（支持换行、空格分隔或 Base64），或输入 主机:端口 手动填写。',
              style: TextStyle(
                fontSize: 13,
                color: YamabikoColors.muted(context),
                height: 1.4,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '节点链接',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _paste,
                  child: Text(
                    '从剪贴板粘贴',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: YamabikoColors.green,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _link,
                  maxLines: 8,
                  minLines: 4,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'tsubasa://…',
                  ),
                ),
                Text(
                  '支持单条或多条 tsubasa://密钥@主机:端口?look=quic&sni=域名#名称',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (!isBatch) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 6),
              child: Text(
                '备注名称（可选）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ),
            AppCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: TextField(
                controller: _remark,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: '留空自动读取链接中的名称',
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
          if (preview.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 6),
              child: Text(
                summary.join(' · '),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < shownCount; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    _PreviewNodeRow(
                      node: preview[i].node,
                      skipLabel: preview[i].skipLabel,
                    ),
                  ],
                  if (preview.length > _previewLimit) ...[
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        '还有 ${preview.length - _previewLimit} 个节点',
                        style: TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (isBatch)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
                child: Text(
                  '批量导入将自动使用各链接中的名称（# 后内容）。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PreviewNodeRow extends StatelessWidget {
  final NodeConfig node;
  final String skipLabel;
  const _PreviewNodeRow({required this.node, required this.skipLabel});

  @override
  Widget build(BuildContext context) {
    final skipped = skipLabel.isNotEmpty;
    final tag = node.look.isNotEmpty
        ? 'Chrome'
        : (node.obfs ? (node.obfsPrefix == 'tls' ? 'TLS' : 'QUIC') : '');
    final flag = nodeFlag(node.name);
    return Opacity(
      opacity: skipped ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    '$flag ${node.name}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (tag.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  FeatureTag(tag, green: !skipped),
                ],
                if (skipped) ...[
                  const SizedBox(width: 6),
                  FeatureTag(skipLabel),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Text(
              node.server,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: YamabikoColors.muted(context),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
