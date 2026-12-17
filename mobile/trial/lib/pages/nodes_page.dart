// Yamabiko Android client — the 节点 (nodes) page.
//
// The list of servers the app can tunnel to. Tap one to make it the active
// exit; the core restarts on it if it is already connected. Add a node by
// pasting a `tsubasa://` share-link or filling the fields by hand.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../main.dart';
import '../models.dart';
import '../widgets.dart';

class NodesPage extends StatelessWidget {
  const NodesPage({super.key});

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
              const PageHeader(title: '节点'),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '点按切换出口 · 长按编辑',
                        style: TextStyle(
                          fontSize: 13,
                          color: YamabikoColors.greyText,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _showEditor(context, null),
                      icon: const Icon(Icons.add),
                      label: const Text('添加'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: s.nodes.isEmpty
                    ? const Center(
                        child: Text(
                          '还没有节点，点「添加」',
                          style: TextStyle(color: YamabikoColors.greyText),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(top: 4, bottom: 28),
                        itemCount: s.nodes.length,
                        itemBuilder: (context, i) =>
                            _NodeRow(s: s, index: i, node: s.nodes[i]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NodeRow extends StatelessWidget {
  final AppState s;
  final int index;
  final NodeConfig node;
  const _NodeRow({required this.s, required this.index, required this.node});

  @override
  Widget build(BuildContext context) {
    final active = index == s.activeIndex;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => s.setActive(index),
              onLongPress: () => _showEditor(context, index),
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          node.name,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: active ? YamabikoColors.green : null,
                          ),
                        ),
                      ),
                      if (active)
                        const Icon(
                          Icons.check_circle,
                          color: YamabikoColors.green,
                          size: 20,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    node.server,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: YamabikoColors.greyText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: node.featureTags
                        .map((t) => FeatureTag(t, green: t == 'QUIC 伪装'))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => _showEditor(context, index),
            icon: const Icon(
              Icons.edit_outlined,
              size: 20,
              color: YamabikoColors.greyText,
            ),
          ),
          IconButton(
            onPressed: s.nodes.length <= 1 ? null : () => s.removeNode(index),
            icon: const Icon(
              Icons.delete_outline,
              size: 20,
              color: YamabikoColors.greyText,
            ),
          ),
        ],
      ),
    );
  }
}

void _showEditor(BuildContext context, int? index) {
  final s = AppState.instance;
  final editing = index != null;
  final existing = editing ? s.nodes[index] : null;
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final serverCtrl = TextEditingController(text: existing?.server ?? '');
  final pwCtrl = TextEditingController(text: existing?.password ?? '');
  final linkCtrl = TextEditingController();
  final hopCtrl = TextEditingController(text: existing?.hop ?? '');
  var obfs = existing?.obfs ?? true;
  var fec = existing?.fec ?? true;
  var paths = existing?.paths ?? 4;
  var transport = existing?.transport ?? 'auto';

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
          left: 20,
          right: 20,
          top: 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                editing ? '编辑节点' : '添加节点',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              if (!editing) ...[
                TextField(
                  controller: linkCtrl,
                  decoration: const InputDecoration(
                    labelText: '粘贴 tsubasa:// 链接（可留空手填）',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    final n = NodeConfig.fromLink(linkCtrl.text);
                    if (n == null) {
                      ScaffoldMessenger.of(
                        ctx,
                      ).showSnackBar(const SnackBar(content: Text('链接无法解析')));
                      return;
                    }
                    nameCtrl.text = n.name;
                    serverCtrl.text = n.server;
                    pwCtrl.text = n.password;
                    hopCtrl.text = n.hop;
                    setSheetState(() {
                      obfs = n.obfs;
                      fec = n.fec;
                      paths = n.paths;
                      transport = n.transport;
                    });
                  },
                  icon: const Icon(Icons.content_paste),
                  label: const Text('解析链接填入'),
                ),
                const Divider(height: 28),
              ],
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: serverCtrl,
                decoration: const InputDecoration(
                  labelText: '服务器 host:port',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwCtrl,
                decoration: const InputDecoration(
                  labelText: '密码 (PSK)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: hopCtrl,
                decoration: const InputDecoration(
                  labelText: '端口跳跃（可留空）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: transport,
                decoration: const InputDecoration(
                  labelText: '传输',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'udp', child: Text('UDP')),
                  DropdownMenuItem(value: 'tcp', child: Text('TCP')),
                  DropdownMenuItem(value: 'auto', child: Text('自动')),
                ],
                onChanged: (v) => setSheetState(() => transport = v ?? 'auto'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      value: obfs,
                      onChanged: (v) => setSheetState(() => obfs = v ?? true),
                      title: const Text('QUIC 伪装'),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  Expanded(
                    child: CheckboxListTile(
                      value: fec,
                      onChanged: (v) => setSheetState(() => fec = v ?? true),
                      title: const Text('FEC'),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('多路并发', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  DropdownButton<int>(
                    value: paths,
                    items: const [1, 2, 4, 8]
                        .map(
                          (p) => DropdownMenuItem(value: p, child: Text('$p')),
                        )
                        .toList(),
                    onChanged: (v) => setSheetState(() => paths = v ?? 4),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final server = serverCtrl.text.trim();
                  if (name.isEmpty || server.isEmpty) {
                    ScaffoldMessenger.of(
                      ctx,
                    ).showSnackBar(const SnackBar(content: Text('名称和服务器必填')));
                    return;
                  }
                  final n = NodeConfig(
                    name: name,
                    server: server,
                    password: pwCtrl.text,
                    obfs: obfs,
                    obfsPrefix: obfs ? 'none' : 'none',
                    paths: paths,
                    transport: transport,
                    hop: hopCtrl.text.trim(),
                    fec: fec,
                  );
                  if (editing) {
                    s.updateNode(index, n);
                  } else {
                    s.addNode(n);
                  }
                  Navigator.pop(ctx);
                },
                child: Text(editing ? '保存' : '添加'),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    ),
  );
}
