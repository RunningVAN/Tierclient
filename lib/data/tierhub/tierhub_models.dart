import 'dart:convert';

/// TierHub 账号（登录成功后由 /auth/login 与 /me 返回）。
class TierhubUser {
  const TierhubUser({
    required this.id,
    required this.username,
    this.displayName = '',
    this.role = '',
    this.raw = const <String, dynamic>{},
  });

  final String id;
  final String username;
  final String displayName;
  final String role;
  final Map<String, dynamic> raw;

  String get label {
    if (displayName.isNotEmpty) return displayName;
    if (username.isNotEmpty) return username;
    return id;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'username': username,
        'displayName': displayName,
        'role': role,
      };

  factory TierhubUser.fromJson(Map<String, dynamic> json) {
    return TierhubUser(
      id: pickString(json, const ['id', 'user_id', 'uid']),
      username: pickString(json, const ['username', 'name', 'account']),
      displayName: pickString(json, const ['display_name', 'displayName', 'nickname']),
      role: pickString(json, const ['role', 'user_role']),
      raw: json,
    );
  }
}

/// 一次 TierHub 登录会话：账号 + CSRF 令牌 + 会话 Cookie。
///
/// TierHub 用 Cookie `tierhub_session` 认证、用 `X-CSRF-Token` 校验写操作，
/// 客户端没有浏览器，因此自己维护这两样东西。
class TierhubSession {
  const TierhubSession({
    required this.user,
    required this.csrfToken,
    required this.sessionCookie,
    this.savedAt,
  });

  final TierhubUser user;
  final String csrfToken;
  final String sessionCookie;
  final DateTime? savedAt;

  TierhubSession copyWith({
    TierhubUser? user,
    String? csrfToken,
    String? sessionCookie,
  }) {
    return TierhubSession(
      user: user ?? this.user,
      csrfToken: csrfToken ?? this.csrfToken,
      sessionCookie: sessionCookie ?? this.sessionCookie,
      savedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'user': user.toJson(),
        'csrfToken': csrfToken,
        'sessionCookie': sessionCookie,
        'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
      };

  factory TierhubSession.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    return TierhubSession(
      user: rawUser is Map
          ? TierhubUser.fromJson(Map<String, dynamic>.from(rawUser))
          : const TierhubUser(id: '', username: ''),
      csrfToken: '${json['csrfToken'] ?? ''}',
      sessionCookie: '${json['sessionCookie'] ?? ''}',
      savedAt: tryParseDate(json['savedAt']),
    );
  }
}

/// 凭据来源。
enum TierhubCredentialSource {
  /// 由 TierHub 自动签发（只存内存，进程退出即失效）。
  auto,

  /// 用户在默认网络配置里手动填写的自有网络凭据（可选落盘）。
  manual;

  String get label => switch (this) {
        TierhubCredentialSource.auto => 'TierHub 签发',
        TierhubCredentialSource.manual => '手动填写',
      };
}

/// 一份 EasyTier 入网凭据。
class TierhubCredential {
  TierhubCredential({
    required this.rowId,
    required this.credentialId,
    required this.secret,
    required this.issuedAt,
    this.expiresAt,
    this.source = TierhubCredentialSource.auto,
    this.type = '',
    this.label = '',
    this.networkName = '',
    List<String>? peerUris,
    this.joinCommand = '',
    this.raw = const <String, dynamic>{},
  }) : peerUris = List<String>.from(peerUris ?? const <String>[]);

  /// TierHub credentials 表行 id（撤销接口的路径参数）。
  final String rowId;

  /// 对外可见的凭据标识。
  final String credentialId;

  /// 凭据本体（EasyTier credential 私钥），只应存在于内存或用户主动保存处。
  final String secret;

  final DateTime issuedAt;
  final DateTime? expiresAt;
  final TierhubCredentialSource source;
  final String type;

  /// 凭据备注（label）。
  final String label;

  /// 服务端返回的网络名（可覆盖本地配置）。
  final String networkName;

  /// 服务端返回的入口节点。
  final List<String> peerUris;

  /// 服务端给出的参考命令，仅用于展示排错。
  final String joinCommand;

  final Map<String, dynamic> raw;

  bool get isManual => source == TierhubCredentialSource.manual;

  bool get isExpired {
    final at = expiresAt;
    if (at == null) return false;
    return DateTime.now().isAfter(at);
  }

  Duration? get remaining {
    final at = expiresAt;
    if (at == null) return null;
    final d = at.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  String get remainingText {
    final r = remaining;
    if (r == null) return '未提供到期时间';
    if (r == Duration.zero) return '已过期';
    final d = r.inDays;
    final h = r.inHours % 24;
    final m = r.inMinutes % 60;
    if (d > 0) return '$d 天 $h 小时';
    if (h > 0) return '$h 小时 $m 分';
    return '$m 分';
  }

  String get maskedSecret {
    if (secret.length <= 12) {
      final half = secret.length ~/ 2;
      return '${secret.substring(0, half)}…';
    }
    return '${secret.substring(0, 6)}…${secret.substring(secret.length - 4)}';
  }
}

/// 连接阶段。
enum TierhubPhase {
  idle,
  signingIn,
  issuing,
  connecting,
  connected,
  disconnecting,
  failed;

  String get label => switch (this) {
        TierhubPhase.idle => '未连接',
        TierhubPhase.signingIn => '登录中',
        TierhubPhase.issuing => '申请凭据',
        TierhubPhase.connecting => '连接中',
        TierhubPhase.connected => '已连接',
        TierhubPhase.disconnecting => '断开中',
        TierhubPhase.failed => '连接失败',
      };

  bool get busy =>
      this == TierhubPhase.signingIn ||
      this == TierhubPhase.issuing ||
      this == TierhubPhase.connecting ||
      this == TierhubPhase.disconnecting;
}

/// 页面展示用事件。
class TierhubEvent {
  TierhubEvent(this.message, {this.isError = false}) : time = DateTime.now();

  final DateTime time;
  final String message;
  final bool isError;

  String get timeText {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

/// TierHub 接口错误。
class TierhubApiException implements Exception {
  TierhubApiException(this.message, {this.statusCode, this.body, this.code = ''});

  final String message;
  final int? statusCode;
  final String? body;
  final String code;

  bool get isUnauthorized => statusCode == 401 || code == 'unauthorized';

  @override
  String toString() {
    final http = statusCode == null ? '' : 'HTTP $statusCode: ';
    return '$http$message';
  }
}

DateTime? tryParseDate(Object? v) {
  final s = '${v ?? ''}'.trim();
  if (s.isEmpty || s == 'null') return null;
  return DateTime.tryParse(s);
}

/// 从 JSON 里按优先级取字符串。
String pickString(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final v = json[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is num) return '$v';
  }
  return '';
}

/// 从 JSON 里按优先级取字符串列表（支持数组与逗号/空格分隔串）。
List<String> pickStringList(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final v = json[key];
    if (v is List) {
      final out = <String>[
        for (final e in v)
          if ('$e'.trim().isNotEmpty) '$e'.trim(),
      ];
      if (out.isNotEmpty) return out;
    }
    if (v is String && v.trim().isNotEmpty) {
      return v
          .split(RegExp(r'[,\s]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
  }
  return const <String>[];
}

/// 安全解析 JSON 对象。
Map<String, dynamic> decodeMap(String body) {
  final text = body.trim();
  if (text.isEmpty) return const <String, dynamic>{};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return const <String, dynamic>{};
}
