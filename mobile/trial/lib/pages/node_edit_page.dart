// Yamabiko Android client — the 添加节点 / 编辑节点 page.
//
// Mirrors the iOS client's add-node form: 基本配置 (名称, 服务器地址, 连接密钥)
// and 高级网络选项 (伪装协议, 传输策略, 多路径并发, 端口跳跃, TLS 域名 (SNI),
// 内网地址).

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../main.dart';
import '../models.dart';

class NodeEditPage extends StatefulWidget {
  /// null = add a new node; otherwise the index of the node to edit.
  final int? index;
  const NodeEditPage({super.key, this.index});

  @override
  State<NodeEditPage> createState() => _NodeEditPageState();
}

class _NodeEditPageState extends State<NodeEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _server;
  late final TextEditingController _pw;
  late final TextEditingController _hop;
  late final TextEditingController _sni;
  late final TextEditingController _tun;

  late bool _obfs;
  late String _obfsPrefix;
  late int _paths;
  late String _transport;
  late bool _fec;
  bool _showPw = false;
  bool _advOpen = true;

  bool get _editing => widget.index != null;

  @override
  void initState() {
    super.initState();
    final s = AppState.instance;
    final ex = _editing ? s.nodes[widget.index!] : null;
    _name = TextEditingController(text: ex?.name ?? '');
    _server = TextEditingController(text: ex?.server ?? '');
    _pw = TextEditingController(text: ex?.password ?? '');
    _hop = TextEditingController(text: ex?.hop ?? '');
    _sni = TextEditingController(text: ex?.sni ?? '');
    _tun = TextEditingController(text: ex?.tunAddr ?? '');
    _obfs = ex?.obfs ?? true;
    _obfsPrefix = ex?.obfsPrefix ?? 'none';
    _paths = ex?.paths ?? 4;
    _transport = ex?.transport ?? 'auto';
    _fec = ex?.fec ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _pw.dispose();
    _hop.dispose();
    _sni.dispose();
    _tun.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final server = _server.text.trim();
    if (name.isEmpty || server.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('名称和服务器必填')));
      return;
    }
    final n = NodeConfig(
      name: name,
      server: server,
      password: _pw.text,
      obfs: _obfs,
      obfsPrefix: _obfsPrefix,
      paths: _paths,
      transport: _transport,
      hop: _hop.text.trim(),
      fec: _fec,
      sni: _sni.text.trim(),
      tunAddr: _tun.text.trim(),
    );
    final s = AppState.instance;
    if (_editing) {
      s.updateNode(widget.index!, n);
    } else {
      s.addNode(n);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? YamabikoColors.cardDark : Colors.white;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 72,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        centerTitle: true,
        title: Text(
          _editing ? '编辑节点' : '添加节点',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [TextButton(onPressed: _save, child: const Text('保存'))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const _GroupLabel('基本配置'),
          _card(
            fill: fill,
            child: Column(
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    hintText: '节点名称 (如 香港节点)',
                    border: InputBorder.none,
                  ),
                ),
                const Divider(height: 1),
                TextField(
                  controller: _server,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    hintText: '服务器地址 (主机或 IP:端口)',
                    border: InputBorder.none,
                  ),
                ),
                const Divider(height: 1),
                TextField(
                  controller: _pw,
                  obscureText: !_showPw,
                  decoration: InputDecoration(
                    hintText: '连接密钥',
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _showPw ? Icons.visibility_outlined : Icons.visibility,
                        color: YamabikoColors.green,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _showPw = !_showPw),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _card(
            fill: fill,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                InkWell(
                  onTap: () => setState(() => _advOpen = !_advOpen),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '高级网络选项',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          _advOpen
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: YamabikoColors.green,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_advOpen) ...[
                  const Divider(height: 1),
                  _pickerRow(
                    label: '伪装协议',
                    value: !_obfs
                        ? 'none'
                        : (_obfsPrefix == 'tls' ? 'tls' : 'quic'),
                    options: const {
                      'quic': 'QUIC (推荐)',
                      'tls': 'TLS',
                      'none': '关闭',
                    },
                    onChanged: (v) => setState(() {
                      _obfs = v != 'none';
                      _obfsPrefix = v == 'tls' ? 'tls' : 'none';
                    }),
                  ),
                  const Divider(height: 1),
                  _pickerRow(
                    label: '传输策略',
                    value: _transport,
                    options: const {
                      'auto': '自动 (UDP 优先)',
                      'udp': 'UDP',
                      'tcp': 'TCP',
                    },
                    onChanged: (v) => setState(() => _transport = v),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '多路径并发：$_paths 路',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        IconButton(
                          onPressed: _paths > 1
                              ? () => setState(() => _paths -= 1)
                              : null,
                          icon: const Icon(Icons.remove),
                          visualDensity: VisualDensity.compact,
                        ),
                        IconButton(
                          onPressed: _paths < 8
                              ? () => setState(() => _paths += 1)
                              : null,
                          icon: const Icon(Icons.add),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        const Text('端口跳跃', style: TextStyle(fontSize: 14)),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _hop,
                            textAlign: TextAlign.right,
                            decoration: const InputDecoration(
                              hintText: '15000-15999',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: YamabikoColors.greyText,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        const Text(
                          'TLS 域名 (SNI)',
                          style: TextStyle(fontSize: 14),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _sni,
                            textAlign: TextAlign.right,
                            decoration: const InputDecoration(
                              hintText: '可选，TCP 回落校验',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: YamabikoColors.greyText,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        const Text('内网地址', style: TextStyle(fontSize: 14)),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _tun,
                            textAlign: TextAlign.right,
                            decoration: const InputDecoration(
                              hintText: '留空自动分配',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: YamabikoColors.greyText,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          // FEC has no row on the iOS form; keep it reachable here.
          SwitchListTile(
            value: _fec,
            onChanged: (v) => setState(() => _fec = v),
            title: const Text('FEC 前向纠错'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required Color fill,
    required Widget child,
    EdgeInsets? padding,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dark ? YamabikoColors.tileDark : const Color(0xFFE8E8EC),
        ),
      ),
      child: child,
    );
  }

  Widget _pickerRow({
    required String label,
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isDense: true,
              icon: const SizedBox.shrink(),
              style: TextStyle(fontSize: 14, color: YamabikoColors.green),
              items: [
                for (final e in options.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
          Icon(Icons.unfold_more, size: 16, color: YamabikoColors.green),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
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
