import 'package:astral/data/tierhub/tierhub_models.dart';

/// 客户端通行令牌会话（服务端 M4 `/api/v1/client` 体系）。
///
/// 与 [TierhubSession] 的区别：
/// - [TierhubSession] 是 Web 侧 Cookie + CSRF 会话，用于管理后台类接口；
/// - 本类走 Bearer 通行令牌，`access_token` 短时有效（默认 1h），
///   `refresh_token` 长期有效且**每次刷新都会轮换**，因此必须落盘。
///
/// 服务端检测到旧 refresh_token 被重放会吊销整个客户端，因此刷新动作
/// 在客户端内部做单飞（同一时刻只允许一个刷新在跑）。
class TierhubClientSession {
  const TierhubClientSession({
    required this.clientId,
    required this.clientName,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.providerSlug = '',
    this.user,
    this.savedAt,
  });

  /// 服务端 `clients` 表行号（字符串化，避免 int/String 混用）。
  final String clientId;

  /// 设备/客户端名，首次配对时提交给服务端，用于同名客户端复用。
  final String clientName;

  final String accessToken;
  final String refreshToken;

  /// access_token 的绝对过期时刻（本地时钟）。
  final DateTime expiresAt;

  /// 本次会话使用的 OAuth provider（服务端 `[oauth.providers]` 里的 slug）。
  ///
  /// 服务端 `/client/token` 不回传该字段，因此由客户端在登录时记下并落盘，
  /// 用于下次登录默认选回同一种登录方式。
  final String providerSlug;

  final TierhubUser? user;
  final DateTime? savedAt;

  /// access_token 是否「足够新」：留 [lead] 余量避免临界过期。
  bool isFresh({Duration lead = const Duration(seconds: 90)}) =>
      expiresAt.isAfter(DateTime.now().add(lead));

  bool get hasRefreshToken => refreshToken.trim().isNotEmpty;

  /// 剩余有效期（可能为负）。
  Duration get remaining => expiresAt.difference(DateTime.now());

  TierhubClientSession copyWith({
    String? clientId,
    String? clientName,
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    String? providerSlug,
    TierhubUser? user,
    DateTime? savedAt,
  }) {
    return TierhubClientSession(
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      providerSlug: providerSlug ?? this.providerSlug,
      user: user ?? this.user,
      savedAt: savedAt ?? this.savedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'client_id': clientId,
        'client_name': clientName,
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_at': expiresAt.toIso8601String(),
        'provider_slug': providerSlug,
        'user': user?.toJson(),
        'saved_at': (savedAt ?? DateTime.now()).toIso8601String(),
      };

  static TierhubClientSession? fromJson(Map<String, dynamic> json) {
    final access = pickString(json, const ['access_token', 'accessToken']);
    final refresh = pickString(json, const ['refresh_token', 'refreshToken']);
    if (access.isEmpty && refresh.isEmpty) return null;
    final userRaw = json['user'];
    return TierhubClientSession(
      clientId: pickString(json, const ['client_id', 'clientId', 'id']),
      clientName: pickString(json, const ['client_name', 'clientName', 'name']),
      accessToken: access,
      refreshToken: refresh,
      expiresAt: tryParseDate(json['expires_at']) ??
          tryParseDate(json['expiresAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      providerSlug: pickString(json, const ['provider_slug', 'providerSlug']),
      user: userRaw is Map
          ? TierhubUser.fromJson(Map<String, dynamic>.from(userRaw))
          : null,
      savedAt: tryParseDate(json['saved_at']),
    );
  }

  /// 日志友好形态：不暴露任何令牌明文。
  String get debugLabel => '${user?.label ?? clientName}@$clientId';
}

/// `/client/credentials/ensure` 的结果。
///
/// [action] 与服务端一致：
/// - `reuse`：现有凭据仍有余量，直接复用（不带 secret）；
/// - `renew`：原凭据临期，服务端撤销后重签（带 secret）；
/// - `issue`：当前没有可用凭据，新签一份（带 secret）。
class TierhubEnsureResult {
  const TierhubEnsureResult({
    required this.action,
    required this.credential,
    this.secret = '',
    this.joinCommand = '',
    this.renewAfter,
    this.quota = const <String, dynamic>{},
    this.raw = const <String, dynamic>{},
  });

  final String action;
  final TierhubCredential credential;
  final String secret;
  final String joinCommand;
  final DateTime? renewAfter;
  final Map<String, dynamic> quota;
  final Map<String, dynamic> raw;

  bool get hasSecret => secret.trim().isNotEmpty;
  bool get isReuse => action == 'reuse';
}

/// 客户端侧的入网公共参数（网络名 + 入口节点）。
class TierhubClientJoinParams {
  const TierhubClientJoinParams({
    this.networkName = '',
    this.peerUris = const <String>[],
  });

  final String networkName;
  final List<String> peerUris;

  bool get isUsable => networkName.trim().isNotEmpty && peerUris.isNotEmpty;
}

/// 服务端启用的登录方式（`GET /api/v1/auth/config` 的 `oauth_providers`）。
///
/// provider 本体由服务端部署配置 `[oauth.providers]` 定义，客户端只做展示与
/// 选择，不自带任何 provider 名单，避免两端硬编码漂移。
class TierhubOAuthProvider {
  const TierhubOAuthProvider({required this.slug, required this.name});

  final String slug;

  /// 展示名，服务端未配置时回退为 slug。
  final String name;

  String get label => name.trim().isEmpty ? slug : name.trim();

  static TierhubOAuthProvider? fromJson(Map<String, dynamic> json) {
    final slug = pickString(json, const ['slug', 'provider_slug', 'id']);
    if (slug.trim().isEmpty) return null;
    return TierhubOAuthProvider(
      slug: slug.trim(),
      name: pickString(json, const ['name', 'provider_name', 'label']),
    );
  }
}
