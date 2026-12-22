import 'package:astral/config/theme.dart';
import 'package:flutter/material.dart';

/// 手动导入密钥的输入结果。
class MuvManualCredentialInput {
  MuvManualCredentialInput({
    required this.secret,
    required this.peerUris,
    required this.networkName,
    required this.persist,
  });

  final String secret;
  final List<String> peerUris;
  final String networkName;
  final bool persist;
}

/// 打开「手动导入密钥」对话框：确定返回输入内容，取消返回 null。
///
/// 用于在账号自动签发之外，直接粘贴一把既有的 EasyTier 密钥入网。
Future<MuvManualCredentialInput?> showMuvManualCredentialDialog(
  BuildContext context, {
  String defaultNetworkName = '',
  List<String> defaultPeerUris = const <String>[],
}) {
  return showDialog<MuvManualCredentialInput>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MuvManualCredentialDialog(
      defaultNetworkName: defaultNetworkName,
      defaultPeerUris: defaultPeerUris,
    ),
  );
}

class _MuvManualCredentialDialog extends StatefulWidget {
  const _MuvManualCredentialDialog({
    required this.defaultNetworkName,
    required this.defaultPeerUris,
  });

  final String defaultNetworkName;
  final List<String> defaultPeerUris;

  @override
  State<_MuvManualCredentialDialog> createState() =>
      _MuvManualCredentialDialogState();
}

class _MuvManualCredentialDialogState
    extends State<_MuvManualCredentialDialog> {
  late final TextEditingController _secret;
  late final TextEditingController _peers;
  late final TextEditingController _network;
  bool _obscure = true;
  bool _persist = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _secret = TextEditingController();
    _peers = TextEditingController(text: widget.defaultPeerUris.join('\n'));
    _network = TextEditingController(text: widget.defaultNetworkName);
  }

  @override
  void dispose() {
    _secret.dispose();
    _peers.dispose();
    _network.dispose();
    super.dispose();
  }

  void _submit() {
    final secret = _secret.text.trim();
    if (secret.isEmpty) {
      setState(() => _error = '请填写密钥');
      return;
    }
    final peers = _peers.text
        .split(RegExp(r'[\r\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    Navigator.of(context).pop(
      MuvManualCredentialInput(
        secret: secret,
        peerUris: peers,
        networkName: _network.text.trim(),
        persist: _persist,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return Dialog(
      backgroundColor: palette.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '手动导入密钥',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '不登录账号，直接用一把既有密钥加入 TierClient 网络',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, size: 20, color: palette.textSecondary),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _secret,
                      obscureText: _obscure,
                      maxLines: _obscure ? 1 : 3,
                      minLines: 1,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: '密钥（必填）',
                        hintText: '粘贴 EasyTier 网络密钥',
                        suffixIcon: IconButton(
                          tooltip: _obscure ? '显示' : '隐藏',
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _error!,
                        style: TextStyle(color: palette.error, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: _network,
                      decoration: const InputDecoration(
                        labelText: '网络名（可选）',
                        hintText: '留空则沿用当前 TierClient 网络参数里的网络名',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _peers,
                      maxLines: 3,
                      minLines: 2,
                      decoration: const InputDecoration(
                        labelText: '入口节点（可选）',
                        hintText: '每行一个，例如 tcp://node.example.com:11010\n留空则沿用当前网络参数里的入口节点',
                      ),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      value: _persist,
                      onChanged: (v) => setState(() => _persist = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      title: Text(
                        '保存在本机（重启后仍可用）',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        '关闭则只在本次运行期间有效，退出后需重新导入',
                        style: TextStyle(color: palette.textSecondary, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('导入'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
