import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:flutter/material.dart';

/// 「添加凭据实例」对话框的输入。
class CredentialInstanceInput {
  const CredentialInstanceInput({
    required this.name,
    required this.networkName,
    required this.secret,
    required this.devName,
    required this.peerUris,
    required this.dhcp,
  });

  final String name;
  final String networkName;
  final String secret;
  final String devName;
  final List<String> peerUris;
  final bool dhcp;
}

/// 「添加 TierHub 账户实例」对话框的输入。
class TierhubAccountInstanceInput {
  const TierhubAccountInstanceInput({
    required this.name,
    required this.serverBaseUrl,
    required this.apiPrefix,
    required this.username,
    required this.password,
    required this.networkName,
  });

  final String name;
  final String serverBaseUrl;
  final String apiPrefix;
  final String username;
  final String password;
  final String networkName;
}

/// 凭据实例的来源：两者都产出同一种原生实例文件，只是凭据从哪来不同。
enum CredentialInstanceSource { manual, tierhubAccount }

/// 实例页唯一的「添加凭据实例」入口：先选凭据来源，再走对应表单。
///
/// 不再把两种凭据来源拆成两个并列分类，实例列表也不因此分栏。
Future<CredentialInstanceSource?> showCredentialInstanceSourceDialog(
  BuildContext context,
) {
  return showDialog<CredentialInstanceSource>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('添加凭据实例'),
      children: [
        ListTile(
          leading: const Icon(Icons.vpn_key_outlined),
          title: const Text('手动填写凭据'),
          subtitle: const Text('已从管理员处拿到网络名与凭据'),
          onTap: () =>
              Navigator.of(ctx).pop(CredentialInstanceSource.manual),
        ),
        ListTile(
          leading: const Icon(Icons.person_add_alt_1_outlined),
          title: const Text('TierHub 账户'),
          subtitle: const Text('登录后自动签发凭据，可添加多个账户'),
          onTap: () =>
              Navigator.of(ctx).pop(CredentialInstanceSource.tierhubAccount),
        ),
      ],
    ),
  );
}

/// 实例页：手动填写凭据 → 生成实例。
Future<CredentialInstanceInput?> showCredentialInstanceDialog(
  BuildContext context, {
  String initialNetworkName = '',
}) {
  return showDialog<CredentialInstanceInput>(
    context: context,
    builder: (ctx) =>
        _CredentialInstanceDialog(initialNetworkName: initialNetworkName),
  );
}

/// 实例页：TierHub 账户登录 → 自动签发凭据 → 生成实例（可添加多个）。
Future<TierhubAccountInstanceInput?> showTierhubAccountInstanceDialog(
  BuildContext context, {
  String initialServerBaseUrl = TierhubEndpoints.defaultServerBaseUrl,
  String initialApiPrefix = TierhubEndpoints.defaultApiPrefix,
  String initialUsername = '',
  bool allowEmptyPassword = false,
}) {
  return showDialog<TierhubAccountInstanceInput>(
    context: context,
    builder: (ctx) => _TierhubAccountInstanceDialog(
      initialServerBaseUrl: initialServerBaseUrl,
      initialApiPrefix: initialApiPrefix,
      initialUsername: initialUsername,
      allowEmptyPassword: allowEmptyPassword,
    ),
  );
}

List<String> _splitUris(String raw) {
  return raw
      .split(RegExp(r'[\s,;]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
}

class _CredentialInstanceDialog extends StatefulWidget {
  const _CredentialInstanceDialog({required this.initialNetworkName});

  final String initialNetworkName;

  @override
  State<_CredentialInstanceDialog> createState() =>
      _CredentialInstanceDialogState();
}

class _CredentialInstanceDialogState extends State<_CredentialInstanceDialog> {
  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _network =
      TextEditingController(text: widget.initialNetworkName);
  final TextEditingController _secret = TextEditingController();
  final TextEditingController _devName = TextEditingController();
  final TextEditingController _peers = TextEditingController();
  bool _dhcp = true;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _network.dispose();
    _secret.dispose();
    _devName.dispose();
    _peers.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final network = _network.text.trim();
    final secret = _secret.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写实例名');
      return;
    }
    if (network.isEmpty) {
      setState(() => _error = '请填写网络名（需与网络管理端的网络名一致）');
      return;
    }
    if (secret.isEmpty) {
      setState(() => _error = '请填写凭据');
      return;
    }
    Navigator.of(context).pop(
      CredentialInstanceInput(
        name: name,
        networkName: network,
        secret: secret,
        devName: _devName.text.trim(),
        peerUris: _splitUris(_peers.text),
        dhcp: _dhcp,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加凭据实例'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '实例名',
                  hintText: '例如 home-cred',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _network,
                decoration: const InputDecoration(
                  labelText: '网络名',
                  hintText: '与网络管理端一致，例如 tierhub',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _secret,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: '凭据',
                  hintText: '管理节点签发的 credential secret',
                  suffixIcon: IconButton(
                    tooltip: _obscure ? '显示' : '隐藏',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _peers,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '入口节点（可选）',
                  hintText: 'tcp://1.2.3.4:11010，多个用逗号或换行分隔',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _devName,
                decoration: const InputDecoration(
                  labelText: '节点名（可选）',
                  hintText: '留空按实例名生成，多实例并存请留空',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _dhcp,
                onChanged: (v) => setState(() => _dhcp = v),
                title: const Text('自动获取 IP（DHCP）'),
                subtitle: const Text('关闭后使用实例配置里的固定 IP'),
              ),
              const SizedBox(height: 4),
              Text(
                '凭据会以明文写入该实例的配置文件（仅本机），'
                '实例页启停与其他实例一致。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('添加')),
      ],
    );
  }
}

class _TierhubAccountInstanceDialog extends StatefulWidget {
  const _TierhubAccountInstanceDialog({
    required this.initialServerBaseUrl,
    required this.initialApiPrefix,
    required this.initialUsername,
    this.allowEmptyPassword = false,
  });

  final String initialServerBaseUrl;
  final String initialApiPrefix;
  final String initialUsername;

  /// 已用 OAuth 登录时，无需密码即可签发凭据（服务端也可能关闭了密码登录）。
  final bool allowEmptyPassword;

  @override
  State<_TierhubAccountInstanceDialog> createState() =>
      _TierhubAccountInstanceDialogState();
}

class _TierhubAccountInstanceDialogState
    extends State<_TierhubAccountInstanceDialog> {
  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _server =
      TextEditingController(text: widget.initialServerBaseUrl);
  late final TextEditingController _prefix =
      TextEditingController(text: widget.initialApiPrefix);
  late final TextEditingController _username = TextEditingController(
    text: widget.initialUsername,
  );
  final TextEditingController _password = TextEditingController();
  final TextEditingController _network = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _prefix.dispose();
    _username.dispose();
    _password.dispose();
    _network.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final server = _server.text.trim();
    final username = _username.text.trim();
    final password = _password.text;
    if (name.isEmpty) {
      setState(() => _error = '请填写实例名');
      return;
    }
    if (server.isEmpty) {
      setState(() => _error = '请填写 TierHub 服务地址');
      return;
    }
    if (username.isEmpty && !widget.allowEmptyPassword) {
      setState(() => _error = '请填写账号');
      return;
    }
    if (password.isEmpty && !widget.allowEmptyPassword) {
      setState(() => _error = '请填写密码');
      return;
    }
    Navigator.of(context).pop(
      TierhubAccountInstanceInput(
        name: name,
        serverBaseUrl: server,
        apiPrefix: _prefix.text.trim(),
        username: username,
        password: password,
        networkName: _network.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加 TierHub 账户实例'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '实例名',
                  hintText: '例如 alice-node',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _server,
                decoration: const InputDecoration(
                  labelText: 'TierHub 服务地址',
                  hintText: 'http://127.0.0.1:8000',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _prefix,
                decoration: const InputDecoration(
                  labelText: 'API 前缀',
                  hintText: '/api/v1',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _username,
                decoration: const InputDecoration(labelText: '账号'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: '密码',
                  suffixIcon: IconButton(
                    tooltip: _obscure ? '显示' : '隐藏',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _network,
                decoration: const InputDecoration(
                  labelText: '网络名（可选）',
                  hintText: '留空则用服务端 join 参数',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '登录成功后由 TierHub 自动签发凭据，凭据写入该实例配置文件（仅本机）。'
                '不同账户可各自添加为独立实例，同时入网。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('登录并添加')),
      ],
    );
  }
}
