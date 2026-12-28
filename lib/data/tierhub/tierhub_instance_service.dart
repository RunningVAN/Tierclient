import 'package:astral/data/models/instance_toml_config.dart';
import 'package:astral/data/services/instance_catalog_service.dart';
import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_client_models.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_secure_key.dart';

/// 以「实例」方式落地的 TierHub 入网结果。
class TierhubInstanceResult {
  const TierhubInstanceResult({
    required this.path,
    required this.instanceName,
    required this.networkName,
    required this.credentialLabel,
    this.expiresAt,
    this.username = '',
  });

  /// 实例配置文件绝对路径。
  final String path;
  final String instanceName;
  final String networkName;

  /// 凭据来源描述，例如「手动填写」「账户 alice」。
  final String credentialLabel;
  final DateTime? expiresAt;

  /// 账户模式下登录成功的用户名（手动模式为空）。
  final String username;
}

/// 把凭据（手动填写或 TierHub 账户自动签发）写成原生「实例」配置文件。
///
/// 与 TierHub 页的「自动入网」区别：此路径产出的是实例目录里的 TOML 文件，
/// 由实例页统一管理启停，因此天然支持多个账户 / 多个网络并存。
/// 凭据 secret 会以 `local_private_key` 形式写入该实例文件（仅本机）。
class TierhubInstanceService {
  TierhubInstanceService(this._catalog, this._log);

  final InstanceCatalogService _catalog;
  final LogService _log;

  static const String _module = 'TierHub/Instance';

  /// 多实例同时运行时网卡名必须互不相同，否则 EasyTier 报 `tun device error`。
  /// 未显式填写节点名时，按实例名派生一个稳定且唯一的网卡名。
  static String _resolveDevName(String instanceName, String devName) {
    final trimmed = devName.trim();
    if (trimmed.isNotEmpty) {
      return trimmed;
    }
    final buf = StringBuffer('tc-');
    for (final r in instanceName.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      if (RegExp(r'[a-z0-9_-]').hasMatch(ch)) {
        buf.write(ch);
      }
    }
    var name = buf.toString();
    if (name == 'tc-') {
      return 'tierclient';
    }
    if (name.length > 24) {
      name = name.substring(0, 24);
    }
    final trimmedTail = name.replaceAll(RegExp(r'[-_]+$'), '');
    return trimmedTail.isEmpty ? 'tierclient' : trimmedTail;
  }

  /// 实例目录里已存在同名配置文件时直接报错，避免覆盖既有实例。
  Future<void> _ensureNameAvailable(String instanceName) async {
    final snapshot = await _catalog.loadSnapshot();
    final target = instanceName.toLowerCase();
    for (final item in snapshot.items) {
      final bare = item.fileName.toLowerCase().endsWith('.toml')
          ? item.fileName.substring(0, item.fileName.length - 5).toLowerCase()
          : item.fileName.toLowerCase();
      if (bare == target || item.name.toLowerCase() == target) {
        throw TierhubInstanceException('实例名「$instanceName」已存在，请换一个名称');
      }
    }
  }

  /// 手动填写凭据 → 生成实例文件。
  Future<TierhubInstanceResult> createManualCredentialInstance({
    required String name,
    required String networkName,
    required String secret,
    String devName = '',
    String mtu = '1380',
    bool dhcp = true,
    String ipv4 = '',
    List<String> peerUris = const <String>[],
  }) async {
    final instanceName = name.trim();
    final net = networkName.trim();
    final key = secret.trim();
    if (instanceName.isEmpty) {
      throw const TierhubInstanceException('实例名不能为空');
    }
    if (net.isEmpty) {
      throw const TierhubInstanceException('网络名不能为空');
    }
    if (key.isEmpty) {
      throw const TierhubInstanceException('凭据不能为空');
    }

    final toml = buildCredentialToml(
      networkName: net,
      secret: key,
      instanceName: 'TierClient · $instanceName',
      devName: _resolveDevName(instanceName, devName),
      mtu: mtu,
      dhcp: dhcp,
      ipv4: ipv4,
      peerUris: peerUris,
      muv: MuvInstanceMeta(
        source: MuvInstanceSource.manual,
        credentialLabel: '手动填写凭据',
        issuedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    await _ensureNameAvailable(instanceName);
    final path = await _catalog.createInstanceFile(instanceName);
    await _catalog.writeToml(path, toml);
    _log.info(_module, '已按手动凭据创建实例「$instanceName」($net)');
    return TierhubInstanceResult(
      path: path,
      instanceName: instanceName,
      networkName: net,
      credentialLabel: '手动填写凭据',
    );
  }

  /// TierHub 账户登录 → 自动签发凭据 → 生成实例文件。
  ///
  /// 使用独立的 [TierhubApi] 实例，避免污染 TierHub 页当前登录态。
  Future<TierhubInstanceResult> createAccountInstance({
    required String name,
    required String serverBaseUrl,
    required String apiPrefix,
    required String username,
    required String password,
    String? networkName,
    String devName = '',
    String mtu = '1380',
    bool dhcp = true,
    String ipv4 = '',
  }) async {
    final instanceName = name.trim();
    if (instanceName.isEmpty) {
      throw const TierhubInstanceException('实例名不能为空');
    }
    if (serverBaseUrl.trim().isEmpty) {
      throw const TierhubInstanceException('TierHub 服务地址不能为空');
    }
    if (username.trim().isEmpty || password.isEmpty) {
      throw const TierhubInstanceException('用户名和密码不能为空');
    }
    await _ensureNameAvailable(instanceName);

    final api = TierhubApi(_log);
    final prefix = apiPrefix.trim().isEmpty
        ? TierhubEndpoints.defaultApiPrefix
        : apiPrefix.trim();
    final declaredNetwork = (networkName ?? '').trim();
    final ep = TierhubEndpoints(
      serverBaseUrl: serverBaseUrl.trim(),
      apiPrefix: prefix,
      networkName: declaredNetwork.isEmpty
          ? TierhubEndpoints.defaultNetworkName
          : declaredNetwork,
      devName: devName,
      mtu: mtu,
      dhcp: dhcp,
      ipv4: ipv4,
    );

    final session = await api.login(
      ep,
      username: username.trim(),
      password: password,
    );

    var net = ep.networkName;
    var peers = <String>[];
    try {
      final join = await api.joinParams(ep);
      if (join.networkName.trim().isNotEmpty) net = join.networkName.trim();
      if (join.peerUris.isNotEmpty) peers = List<String>.from(join.peerUris);
    } catch (e) {
      _log.info(_module, 'join-params 不可用，沿用本地网络配置：$e');
    }

    final credential = await api.issueCredential(
      ep,
      csrfToken: session.csrfToken,
      type: ep.credentialType,
      label: 'TierClient · $instanceName',
      allowRelay: ep.allowRelay,
    );

    if (credential.networkName.trim().isNotEmpty) {
      net = credential.networkName.trim();
    }
    if (credential.peerUris.isNotEmpty) {
      peers = List<String>.from(credential.peerUris);
    }

    final toml = buildCredentialToml(
      networkName: net,
      secret: credential.secret,
      instanceName: 'TierClient · $instanceName',
      devName: _resolveDevName(instanceName, devName),
      mtu: mtu,
      dhcp: dhcp,
      ipv4: ipv4,
      peerUris: peers,
      muv: MuvInstanceMeta(
        source: MuvInstanceSource.account,
        account: session.user.username,
        accountId: session.user.id,
        server: ep.serverBaseUrl,
        apiPrefix: ep.apiPrefix,
        credentialId: credential.credentialId,
        credentialLabel: '账户 ${session.user.username}',
        issuedAt: credential.issuedAt.toUtc().toIso8601String(),
        expiresAt: credential.expiresAt?.toUtc().toIso8601String() ?? '',
      ),
    );
    final path = await _catalog.createInstanceFile(instanceName);
    await _catalog.writeToml(path, toml);
    _log.info(
      _module,
      '账户 ${session.user.username} 已签发凭据并生成实例「$instanceName」($net)',
    );
    return TierhubInstanceResult(
      path: path,
      instanceName: instanceName,
      networkName: net,
      credentialLabel: '账户 ${session.user.username}',
      expiresAt: credential.expiresAt,
      username: session.user.username,
    );
  }

  /// 复用已登录的客户端会话（OAuth / 已存会话）签发凭据并落地实例。
  ///
  /// 服务端关闭密码登录时 [createAccountInstance] 的密码路径走不通，这里直接
  /// 用会话态下拿到的 ensure 结果落地：secret 同样写进
  /// `[secure_mode] local_private_key`，并按「账户」来源打标，便于后续自动续期。
  Future<TierhubInstanceResult> createAccountInstanceFromEnsured({
    required String name,
    required TierhubEndpoints ep,
    required TierhubEnsureResult ensured,
    required String accountName,
    required String accountId,
    String devName = '',
    String mtu = '1380',
    bool dhcp = true,
    String ipv4 = '',
    String networkName = '',
    List<String> peerUris = const <String>[],
  }) async {
    final instanceName = name.trim();
    if (instanceName.isEmpty) {
      throw const TierhubInstanceException('实例名不能为空');
    }
    final secret = ensured.secret.trim();
    if (secret.isEmpty) {
      throw const TierhubInstanceException('服务端未返回凭据内容，请重新登录后再试');
    }
    await _ensureNameAvailable(instanceName);

    final cred = ensured.credential;
    final net = cred.networkName.trim().isNotEmpty
        ? cred.networkName.trim()
        : (networkName.trim().isNotEmpty ? networkName.trim() : ep.networkName);
    final peers = cred.peerUris.isNotEmpty
        ? List<String>.from(cred.peerUris)
        : List<String>.from(peerUris);
    final owner = accountName.trim();
    final label = owner.isEmpty ? '账户' : '账户 $owner';

    final toml = buildCredentialToml(
      networkName: net,
      secret: secret,
      instanceName: 'TierClient · $instanceName',
      devName: _resolveDevName(instanceName, devName),
      mtu: mtu,
      dhcp: dhcp,
      ipv4: ipv4,
      peerUris: peers,
      muv: MuvInstanceMeta(
        source: MuvInstanceSource.account,
        account: owner,
        accountId: accountId.trim(),
        server: ep.serverBaseUrl,
        apiPrefix: ep.apiPrefix,
        credentialId: cred.credentialId,
        credentialLabel: label,
        issuedAt: cred.issuedAt.toUtc().toIso8601String(),
        expiresAt: cred.expiresAt?.toUtc().toIso8601String() ?? '',
      ),
    );
    final path = await _catalog.createInstanceFile(instanceName);
    await _catalog.writeToml(path, toml);
    _log.info(_module, '已用登录会话签发凭据并生成实例「$instanceName」($net，$label)');
    return TierhubInstanceResult(
      path: path,
      instanceName: instanceName,
      networkName: net,
      credentialLabel: label,
      expiresAt: cred.expiresAt,
      username: owner,
    );
  }

  /// 凭据模式 EasyTier TOML（`--credential` 隐式开启 secure mode，无需 network_secret）。
  String buildCredentialToml({
    required String networkName,
    required String secret,
    String instanceName = 'TierClient',
    String devName = '',
    String mtu = '1380',
    bool dhcp = true,
    String ipv4 = '',
    List<String> peerUris = const <String>[],
    MuvInstanceMeta? muv,
  }) {
    final config = InstanceTomlConfig(
      instanceName: instanceName.trim().isEmpty ? 'TierClient' : instanceName.trim(),
      hostname: '',
      dhcp: dhcp,
      ipv4: dhcp ? '' : ipv4.trim(),
      networkName: networkName.trim(),
      networkSecret: '',
      secureModeEnabled: true,
      localPrivateKey: secret.trim(),
      localPublicKey: TierhubSecureKey.publicKeyBase64(secret.trim()),
      bindDevice: false,
      peerUris: peerUris,
      devName: devName.trim().isEmpty ? 'tierclient' : devName.trim(),
      mtu: mtu.trim().isEmpty ? '1380' : mtu.trim(),
      enableEncryption: true,
      enableIpv6: true,
      multiThread: true,
      disableP2p: false,
      p2pOnly: false,
      lazyP2p: false,
    );
    if (muv != null && !muv.isEmpty) {
      config.muv = muv;
    }
    return config.toToml();
  }
}

class TierhubInstanceException implements Exception {
  const TierhubInstanceException(this.message);

  final String message;

  @override
  String toString() => message;
}
