import 'package:astral/config/theme.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:flutter/material.dart';

/// 打开「默认网络配置」对话框：点保存返回新配置，取消返回 null。
Future<TierhubEndpoints?> showTierhubEndpointsDialog(
  BuildContext context,
  TierhubEndpoints current,
) {
  return showDialog<TierhubEndpoints>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TierhubEndpointsDialog(current: current),
  );
}

/// 默认网络配置：TierHub 服务端参数 + 手动配置自有网络两套并行方式。
class _TierhubEndpointsDialog extends StatefulWidget {
  const _TierhubEndpointsDialog({required this.current});

  final TierhubEndpoints current;

  @override
  State<_TierhubEndpointsDialog> createState() =>
      _TierhubEndpointsDialogState();
}

class _TierhubEndpointsDialogState extends State<_TierhubEndpointsDialog> {
  late final TextEditingController _base;
  late final TextEditingController _prefix;
  late final TextEditingController _network;
  late final TextEditingController _peers;
  late final TextEditingController _devName;
  late final TextEditingController _mtu;
  late final TextEditingController _ipv4;
  late final TextEditingController _manualSecret;
  late final TextEditingController _manualNetwork;
  late final TextEditingController _manualPeers;

  late String _credentialType;
  late bool _allowRelay;
  late bool _dhcp;
  late bool _preferManual;
  late bool _autoConnect;
  late bool _autoRenew;
  late bool _revokeOnExit;
  bool _showSecret = false;

  @override
  void initState() {
    super.initState();
    final ep = widget.current;
    _base = TextEditingController(text: ep.serverBaseUrl);
    _prefix = TextEditingController(text: ep.apiPrefix);
    _network = TextEditingController(text: ep.networkName);
    _peers = TextEditingController(text: ep.peerUris.join('\n'));
    _devName = TextEditingController(text: ep.devName);
    _mtu = TextEditingController(text: ep.mtu);
    _ipv4 = TextEditingController(text: ep.ipv4);
    _manualSecret = TextEditingController(text: ep.manualSecret);
    _manualNetwork = TextEditingController(text: ep.manualNetworkName);
    _manualPeers = TextEditingController(text: ep.manualPeerUris.join('\n'));
    _credentialType =
        ep.credentialType.trim().isEmpty ? 'node' : ep.credentialType.trim();
    _allowRelay = ep.allowRelay;
    _dhcp = ep.dhcp;
    _preferManual = ep.preferManualCredential;
    _autoConnect = ep.autoConnectOnLaunch;
    _autoRenew = ep.autoRenew;
    _revokeOnExit = ep.revokeOnExit;
  }

  @override
  void dispose() {
    for (final c in [
      _base,
      _prefix,
      _network,
      _peers,
      _devName,
      _mtu,
      _ipv4,
      _manualSecret,
      _manualNetwork,
      _manualPeers,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _lines(String text) => text
      .split(RegExp(r'[\r\n,]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  TierhubEndpoints _collect() {
    return widget.current.copyWith(
      serverBaseUrl: _base.text.trim(),
      apiPrefix: _prefix.text.trim(),
      networkName: _network.text.trim(),
      peerUris: _lines(_peers.text),
      credentialType: _credentialType,
      allowRelay: _allowRelay,
      devName: _devName.text.trim(),
      mtu: _mtu.text.trim(),
      ipv4: _ipv4.text.trim(),
      dhcp: _dhcp,
      manualSecret: _manualSecret.text.trim(),
      manualNetworkName: _manualNetwork.text.trim(),
      manualPeerUris: _lines(_manualPeers.text),
      preferManualCredential: _preferManual,
      autoConnectOnLaunch: _autoConnect,
      autoRenew: _autoRenew,
      revokeOnExit: _revokeOnExit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return AlertDialog(
      backgroundColor: palette.card,
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      title: Text(
        '默认网络配置',
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _section(palette, 'TierHub 服务端'),
              _field(palette, _base, '服务端地址', hint: 'http://127.0.0.1:8000'),
              _field(palette, _prefix, 'API 前缀', hint: '/api/v1'),
              const SizedBox(height: 4),
              _switchRow(
                palette,
                '申请凭据时允许中继',
                _allowRelay,
                (v) => setState(() => _allowRelay = v),
              ),
              _credentialTypeRow(palette),
              const SizedBox(height: 8),
              _divider(palette),
              _section(palette, '加入网络（TierHub 账户或手动均使用）'),
              _field(palette, _network, '网络名', hint: 'tierhub'),
              _field(palette, _peers, '入口节点（每行一个）',
                  hint: 'tcp://1.2.3.4:11010', maxLines: 3),
              Row(
                children: [
                  Expanded(child: _field(palette, _devName, '网卡名')),
                  const SizedBox(width: 10),
                  Expanded(child: _field(palette, _mtu, 'MTU')),
                ],
              ),
              _switchRow(palette, '由网络分配虚拟 IP（DHCP）', _dhcp,
                  (v) => setState(() => _dhcp = v)),
              if (!_dhcp) _field(palette, _ipv4, '静态地址', hint: '10.144.0.23/24'),
              const SizedBox(height: 8),
              _divider(palette),
              _section(palette, '手动配置自有网络（不依赖 TierHub 账户）'),
              Text(
                '直接填写 EasyTier 凭据即可加入自有网络；与 TierHub 自动账户并行，'
                '同时存在时由下方「手动优先」决定用哪一套。',
                style: TextStyle(
                  color: palette.textTertiary,
                  fontSize: 11,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _manualSecret,
                obscureText: !_showSecret,
                style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
                decoration: _decoration(
                  palette,
                  '网络凭据',
                  hint: 'EasyTier credential',
                  suffix: IconButton(
                    onPressed: () => setState(() => _showSecret = !_showSecret),
                    icon: Icon(
                      _showSecret
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                  ),
                ),
              ),
              _field(palette, _manualNetwork, '网络名（留空则用上面的网络名）'),
              _field(palette, _manualPeers, '入口节点（每行一个，留空则用上面的）',
                  maxLines: 3),
              _switchRow(palette, '手动配置优先（同时有账户凭据时）', _preferManual,
                  (v) => setState(() => _preferManual = v)),
              const SizedBox(height: 8),
              _divider(palette),
              _section(palette, '启动与续期'),
              _switchRow(palette, '启动后自动连接', _autoConnect,
                  (v) => setState(() => _autoConnect = v)),
              _switchRow(palette, '凭据到期前自动续期', _autoRenew,
                  (v) => setState(() => _autoRenew = v)),
              _switchRow(palette, '退出登录时撤销本机凭据', _revokeOnExit,
                  (v) => setState(() => _revokeOnExit = v)),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            final d = TierhubEndpoints.defaults();
            _base.text = d.serverBaseUrl;
            _prefix.text = d.apiPrefix;
            _network.text = d.networkName;
            _peers.text = '';
            _devName.text = d.devName;
            _mtu.text = d.mtu;
            _ipv4.text = '';
            _dhcp = d.dhcp;
            _credentialType = d.credentialType;
            _allowRelay = d.allowRelay;
            _manualSecret.text = '';
            _manualNetwork.text = '';
            _manualPeers.text = '';
            _preferManual = d.preferManualCredential;
            _autoConnect = d.autoConnectOnLaunch;
            _autoRenew = d.autoRenew;
            _revokeOnExit = d.revokeOnExit;
          }),
          child: Text(
            '恢复默认',
            style: TextStyle(color: palette.textTertiary, fontSize: 12),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_collect()),
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }

  Widget _section(AppThemePalette palette, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _divider(AppThemePalette palette) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Divider(
          height: 1,
          color: palette.divider.withValues(alpha: 0.6),
        ),
      );

  Widget _field(
    AppThemePalette palette,
    TextEditingController controller,
    String label, {
    String? hint,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
        decoration: _decoration(palette, label, hint: hint),
      ),
    );
  }

  InputDecoration _decoration(
    AppThemePalette palette,
    String label, {
    String? hint,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      isDense: true,
      labelStyle: TextStyle(color: palette.textTertiary, fontSize: 11.5),
      hintStyle: TextStyle(color: palette.textTertiary, fontSize: 11.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent),
      ),
    );
  }

  Widget _switchRow(
    AppThemePalette palette,
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _credentialTypeRow(AppThemePalette palette) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '凭据类型',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ),
        DropdownButton<String>(
          value: _credentialType,
          dropdownColor: palette.card,
          underline: const SizedBox.shrink(),
          style: TextStyle(color: palette.textPrimary, fontSize: 12),
          items: const [
            DropdownMenuItem(value: 'node', child: Text('node（节点）')),
            DropdownMenuItem(value: 'server', child: Text('server（服务端）')),
            DropdownMenuItem(value: 'user', child: Text('user（用户）')),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() => _credentialType = v);
          },
        ),
      ],
    );
  }
}
