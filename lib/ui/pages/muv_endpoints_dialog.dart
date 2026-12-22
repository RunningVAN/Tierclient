import 'package:astral/config/theme.dart';
import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:flutter/material.dart';

/// 打开「TierClient 网络参数」编辑对话框，点保存返回新配置，取消返回 null。
Future<MuvEndpoints?> showMuvEndpointsDialog(
  BuildContext context,
  MuvEndpoints current,
) {
  return showDialog<MuvEndpoints>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MuvEndpointsDialog(current: current),
  );
}

/// 所有外部依赖参数都在这里改：OAuth 端点、client_id、密钥服务地址、
/// 网络名、入口节点、IP 分配方式、启动行为等。
///
/// 这些值只在本地持久化，改完即生效，不需要重编译。
class _MuvEndpointsDialog extends StatefulWidget {
  const _MuvEndpointsDialog({required this.current});

  final MuvEndpoints current;

  @override
  State<_MuvEndpointsDialog> createState() => _MuvEndpointsDialogState();
}

class _MuvEndpointsDialogState extends State<_MuvEndpointsDialog> {
  late final TextEditingController _authorize;
  late final TextEditingController _token;
  late final TextEditingController _userinfo;
  late final TextEditingController _revoke;
  late final TextEditingController _clientId;
  late final TextEditingController _scopes;
  late final TextEditingController _credBase;
  late final TextEditingController _issuePath;
  late final TextEditingController _revokePath;
  late final TextEditingController _networkName;
  late final TextEditingController _peers;
  late final TextEditingController _ipv4;
  late final TextEditingController _devName;
  late final TextEditingController _mtu;

  late bool _dhcp;
  late bool _autoConnect;
  late bool _autoRenew;
  late bool _revokeOnExit;

  @override
  void initState() {
    super.initState();
    final ep = widget.current;
    _authorize = TextEditingController(text: ep.oauthAuthorizeUrl);
    _token = TextEditingController(text: ep.oauthTokenUrl);
    _userinfo = TextEditingController(text: ep.oauthUserinfoUrl);
    _revoke = TextEditingController(text: ep.oauthRevokeUrl);
    _clientId = TextEditingController(text: ep.oauthClientId);
    _scopes = TextEditingController(text: ep.oauthScopes.join(' '));
    _credBase = TextEditingController(text: ep.credentialApiBase);
    _issuePath = TextEditingController(text: ep.credentialIssuePath);
    _revokePath = TextEditingController(text: ep.credentialRevokePath);
    _networkName = TextEditingController(text: ep.networkName);
    _peers = TextEditingController(text: ep.peerUris.join('\n'));
    _ipv4 = TextEditingController(text: ep.ipv4);
    _devName = TextEditingController(text: ep.devName);
    _mtu = TextEditingController(text: ep.mtu);
    _dhcp = ep.dhcp;
    _autoConnect = ep.autoConnectOnLaunch;
    _autoRenew = ep.autoRenew;
    _revokeOnExit = ep.revokeOnExit;
  }

  @override
  void dispose() {
    for (final c in [
      _authorize,
      _token,
      _userinfo,
      _revoke,
      _clientId,
      _scopes,
      _credBase,
      _issuePath,
      _revokePath,
      _networkName,
      _peers,
      _ipv4,
      _devName,
      _mtu,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  MuvEndpoints _collect() {
    return widget.current.copyWith(
      oauthAuthorizeUrl: _authorize.text.trim(),
      oauthTokenUrl: _token.text.trim(),
      oauthUserinfoUrl: _userinfo.text.trim(),
      oauthRevokeUrl: _revoke.text.trim(),
      oauthClientId: _clientId.text.trim(),
      oauthScopes: _scopes.text
          .split(RegExp(r'[\s,]+'))
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      credentialApiBase: _credBase.text.trim(),
      credentialIssuePath: _issuePath.text.trim(),
      credentialRevokePath: _revokePath.text.trim(),
      networkName: _networkName.text.trim(),
      peerUris: _peers.text
          .split(RegExp(r'[\r\n,]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      dhcp: _dhcp,
      ipv4: _ipv4.text.trim(),
      devName: _devName.text.trim(),
      mtu: _mtu.text.trim(),
      autoConnectOnLaunch: _autoConnect,
      autoRenew: _autoRenew,
      revokeOnExit: _revokeOnExit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return Dialog(
      backgroundColor: palette.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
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
                          'TierClient 网络参数',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '改为运营方下发的地址即可，无需重新编译',
                          style: TextStyle(
                            color: palette.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded,
                        size: 18, color: palette.textSecondary),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.divider.withValues(alpha: 0.6)),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _group(palette, 'MUA Union OAuth'),
                    _field(palette, '授权端点', _authorize,
                        hint: 'https://.../oauth2/authorize'),
                    _field(palette, '令牌端点', _token,
                        hint: 'https://.../oauth2/token'),
                    _field(palette, '用户信息端点', _userinfo,
                        hint: 'https://.../oauth2/user'),
                    _field(palette, '注销端点（可空）', _revoke),
                    _field(palette, 'client_id', _clientId),
                    _field(palette, 'scopes（空格分隔，可空）', _scopes),
                    const SizedBox(height: 14),
                    _group(palette, '密钥管理服务'),
                    _field(palette, '服务地址', _credBase,
                        hint: 'https://cred.muv.example.com'),
                    _field(palette, '签发路径', _issuePath),
                    _field(palette, '撤销路径', _revokePath),
                    const SizedBox(height: 14),
                    _group(palette, 'EasyTier 网络'),
                    _field(palette, '网络名（必须与管理节点一致）', _networkName),
                    _field(palette, '入口节点（每行一个）', _peers,
                        maxLines: 3,
                        hint: 'tcp://node.muv.example.com:11010'),
                    Row(
                      children: [
                        Expanded(
                          child: _field(
                            palette,
                            '静态 IP（dhcp=false 时生效）',
                            _ipv4,
                            hint: '10.144.0.23/24',
                            enabled: !_dhcp,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _field(palette, '网卡名', _devName),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 90,
                          child: _field(palette, 'MTU', _mtu),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _switch(
                      palette,
                      '由网络分配 IP（DHCP）',
                      _dhcp,
                      (v) => setState(() => _dhcp = v),
                    ),
                    const SizedBox(height: 14),
                    _group(palette, '启动与续期行为'),
                    _switch(
                      palette,
                      '启动后自动连接',
                      _autoConnect,
                      (v) => setState(() => _autoConnect = v),
                    ),
                    _switch(
                      palette,
                      '密钥到期前自动续签并重连',
                      _autoRenew,
                      (v) => setState(() => _autoRenew = v),
                    ),
                    _switch(
                      palette,
                      '退出登录时撤销本机密钥',
                      _revokeOnExit,
                      (v) => setState(() => _revokeOnExit = v),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: palette.divider.withValues(alpha: 0.6)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      final d = MuvEndpoints.defaults();
                      _authorize.text = d.oauthAuthorizeUrl;
                      _token.text = d.oauthTokenUrl;
                      _userinfo.text = d.oauthUserinfoUrl;
                      _revoke.text = d.oauthRevokeUrl;
                      _clientId.text = d.oauthClientId;
                      _scopes.text = d.oauthScopes.join(' ');
                      _credBase.text = d.credentialApiBase;
                      _issuePath.text = d.credentialIssuePath;
                      _revokePath.text = d.credentialRevokePath;
                      _networkName.text = d.networkName;
                      _peers.text = d.peerUris.join('\n');
                      _ipv4.text = d.ipv4;
                      _devName.text = d.devName;
                      _mtu.text = d.mtu;
                      _dhcp = d.dhcp;
                      _autoConnect = d.autoConnectOnLaunch;
                      _autoRenew = d.autoRenew;
                      _revokeOnExit = d.revokeOnExit;
                    }),
                    child: Text(
                      '恢复默认',
                      style:
                          TextStyle(color: palette.textTertiary, fontSize: 12),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      '取消',
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _collect()),
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.onAccent,
                    ),
                    child: const Text('保存'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _group(AppThemePalette palette, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _field(
    AppThemePalette palette,
    String label,
    TextEditingController controller, {
    String? hint,
    int maxLines = 1,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        enabled: enabled,
        maxLines: maxLines,
        style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          labelStyle: TextStyle(color: palette.textTertiary, fontSize: 12),
          hintStyle: TextStyle(
            color: palette.textTertiary.withValues(alpha: 0.7),
            fontSize: 12,
          ),
          filled: true,
          fillColor: palette.card,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: palette.divider),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: palette.divider.withValues(alpha: 0.8),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: palette.accent),
          ),
        ),
      ),
    );
  }

  Widget _switch(
    AppThemePalette palette,
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: palette.textSecondary, fontSize: 12),
            ),
          ),
          Transform.scale(
            scale: 0.78,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: palette.onAccent,
              activeTrackColor: palette.accent,
            ),
          ),
        ],
      ),
    );
  }
}
