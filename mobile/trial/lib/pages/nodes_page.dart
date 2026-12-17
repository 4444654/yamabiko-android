// Yamabiko Android client — the 节点 (nodes) page.
//
// The list of servers the app can tunnel to: tap the circle to make one the
// active exit (the core restarts on it if it is already connected); swipe a
// row left to delete it; the two buttons on the right copy its share link or
// open its parameters. The "+" up in the corner imports a `tsubasa://` link or
// adds a node by hand.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../main.dart';
import '../models.dart';
import '../widgets.dart';
import 'import_page.dart';
import 'node_edit_page.dart';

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
              PageHeader(
                title: '节点',
                trailing: PopupMenuButton<String>(
                  icon: Icon(Icons.add, color: YamabikoColors.green, size: 28),
                  tooltip: '添加节点',
                  onSelected: (v) {
                    if (v == 'import') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ImportNodePage(),
                        ),
                      );
                    } else {
                      _openEdit(context, null);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'import',
                      child: Row(
                        children: [
                          Icon(
                            Icons.link,
                            color: YamabikoColors.green,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          const Text('导入 tsubasa:// 链接'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'manual',
                      child: Row(
                        children: [
                          Icon(
                            Icons.add,
                            color: YamabikoColors.green,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          const Text('手动添加节点'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                child: Text(
                  '已保存节点 (${s.nodes.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    color: YamabikoColors.greyText,
                  ),
                ),
              ),
              Expanded(
                child: s.nodes.isEmpty
                    ? const Center(
                        child: Text(
                          '还没有节点，点右上角「+」导入链接或手动添加',
                          style: TextStyle(color: YamabikoColors.greyText),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(top: 2, bottom: 12),
                        itemCount: s.nodes.length,
                        itemBuilder: (context, i) =>
                            _NodeRow(s: s, index: i, node: s.nodes[i]),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Text(
                  s.nodes.length <= 1
                      ? '轻点选择节点，或点击操作按钮复制分享链接与编辑参数。'
                      : '轻点选择节点，左滑可删除，或点击操作按钮复制分享链接与编辑参数。',
                  style: const TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.greyText,
                    height: 1.4,
                  ),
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
    final card = AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => s.setActive(index),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Icon(
                active ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 22,
                color: active ? YamabikoColors.green : YamabikoColors.greyText,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => s.setActive(index),
              onLongPress: () => _openEdit(context, index),
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          node.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (node.obfs) ...[
                        const SizedBox(width: 6),
                        const FeatureTag('QUIC', green: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    node.server,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: YamabikoColors.greyText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: '复制分享链接',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: node.toLink()));
              if (!context.mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('已复制「${node.name}」的分享链接')));
            },
            icon: Icon(
              Icons.copy_outlined,
              size: 20,
              color: YamabikoColors.green,
            ),
          ),
          IconButton(
            tooltip: '编辑参数',
            onPressed: () => _openEdit(context, index),
            icon: Icon(Icons.tune, size: 20, color: YamabikoColors.green),
          ),
        ],
      ),
    );
    if (s.nodes.length <= 1) return card;
    return Dismissible(
      key: ValueKey('node-$index-${node.name}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.only(right: 24),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: YamabikoColors.red,
          borderRadius: BorderRadius.circular(22),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => s.removeNode(index),
      child: card,
    );
  }
}

void _openEdit(BuildContext context, int? index) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => NodeEditPage(index: index)));
}
