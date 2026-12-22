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
    TierhubUser? user,
    DateTime? savedAt,
  }) {
    return TierhubClientSession(
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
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
