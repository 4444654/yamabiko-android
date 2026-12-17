// Yamabiko Android client — the 导入节点 (import a node) page.
//
// Paste a `tsubasa://` share link (or pull it from the clipboard), optionally
// give the node a name of your own, and 导入 adds it to the list.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../main.dart';
import '../models.dart';

class ImportNodePage extends StatefulWidget {
  const ImportNodePage({super.key});

  @override
  State<ImportNodePage> createState() => _ImportNodePageState();
}

class _ImportNodePageState extends State<ImportNodePage> {
  final _linkCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _linkCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  bool get _canImport => _linkCtrl.text.trim().isNotEmpty;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('剪贴板里没有文本')));
      return;
    }
    setState(() => _linkCtrl.text = text);
  }

  void _import() {
    final n = NodeConfig.fromLink(_linkCtrl.text);
    if (n == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('链接无法解析')));
      return;
    }
    final name = _nameCtrl.text.trim();
    AppState.instance.addNode(name.isEmpty ? n : n.copyWith(name: name));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fieldFill = dark ? YamabikoColors.cardDark : Colors.white;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 72,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        centerTitle: true,
        title: const Text(
          '导入节点',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(
            onPressed: _canImport ? _import : null,
            child: const Text('导入'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Row(
            children: [
              const Text(
                '节点链接',
                style: TextStyle(fontSize: 13, color: YamabikoColors.greyText),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste, size: 16),
                label: const Text('从剪贴板粘贴'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: YamabikoColors.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _linkCtrl,
            onChanged: (_) => setState(() {}),
            maxLines: 4,
            minLines: 3,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: InputDecoration(
              filled: true,
              fillColor: fieldFill,
              hintText: 'tsubasa://密钥@主机:端口?obfs=quic&hop=…&sni=域名#名称',
              hintStyle: const TextStyle(
                fontSize: 12,
                color: YamabikoColors.greyText,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '支持 tsubasa://密钥@主机:端口?obfs=quic&hop=15000-15999&sni=域名#名称',
            style: TextStyle(
              fontSize: 12,
              color: YamabikoColors.greyText,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            '备注名称 (可选)',
            style: TextStyle(fontSize: 13, color: YamabikoColors.greyText),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameCtrl,
            decoration: InputDecoration(
              filled: true,
              fillColor: fieldFill,
              hintText: '留空自动读取链接中的名称',
              hintStyle: const TextStyle(
                fontSize: 13,
                color: YamabikoColors.greyText,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
