import 'dart:convert';

/// 登录后的 MUA Union 账号（含 OAuth 令牌）。
class MuvAccount {
  const MuvAccount({
    required this.subject,
    required this.accessToken,
    this.displayName = '',
    this.avatarUrl = '',
    this.email = '',
    this.refreshToken = '',
    this.accessTokenExpiresAt,
    this.raw = const <String, dynamic>{},
  });

  /// 账号唯一标识（OAuth subject）。
  final String subject;

  /// 展示名。
  final String displayName;

  /// 头像地址。
  final String avatarUrl;

  /// 邮箱（若 Union 返回）。
  final String email;

  final String accessToken;
  final String refreshToken;
  final DateTime? accessTokenExpiresAt;

  /// Union 用户信息的原始返回，便于后续扩字段。
  final Map<String, dynamic> raw;

  bool get hasRefreshToken => refreshToken.isNotEmpty;

  bool get isAccessTokenExpired {
    final at = accessTokenExpiresAt;
    if (at == null) return false;
    return DateTime.now().isAfter(at.subtract(const Duration(seconds: 30)));
  }

  String get label {
    if (displayName.isNotEmpty) return displayName;
    if (email.isNotEmpty) return email;
    return subject;
  }

  MuvAccount copyWith({
    String? subject,
    String? displayName,
    String? avatarUrl,
    String? email,
    String? accessToken,
    String? refreshToken,
    DateTime? accessTokenExpiresAt,
    Map<String, dynamic>? raw,
  }) {
    return MuvAccount(
      subject: subject ?? this.subject,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      email: email ?? this.email,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      accessTokenExpiresAt: accessTokenExpiresAt ?? this.accessTokenExpiresAt,
      raw: raw ?? this.raw,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'subject': subject,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'email': email,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'accessTokenExpiresAt': accessTokenExpiresAt?.toIso8601String(),
        'raw': raw,
      };

  factory MuvAccount.fromJson(Map<String, dynamic> json) => MuvAccount(
        subject: '${json['subject'] ?? ''}',
        displayName: '${json['displayName'] ?? ''}',
        avatarUrl: '${json['avatarUrl'] ?? ''}',
        email: '${json['email'] ?? ''}',
        accessToken: '${json['accessToken'] ?? ''}',
        refreshToken: '${json['refreshToken'] ?? ''}',
        accessTokenExpiresAt: _date(json['accessTokenExpiresAt']),
        raw: json['raw'] is Map
            ? Map<String, dynamic>.from(json['raw'] as Map)
            : const <String, dynamic>{},
      );

  static DateTime? _date(Object? v) {
    final s = '${v ?? ''}'.trim();
    if (s.isEmpty || s == 'null') return null;
    return DateTime.tryParse(s);
  }
}

/// 凭据来源：由凭据服务自动签发，或由用户手工导入。
enum MuvCredentialSource {
  /// 登录 MUA Union 后向凭据服务申请。
  auto,

  /// 用户手动粘贴 / 导入的密钥。
  manual;

  String get label => switch (this) {
        MuvCredentialSource.auto => '自动签发',
        MuvCredentialSource.manual => '手动导入',
      };
}

/// 一份 EasyTier 组网凭据（自动签发的只在内存中，手动导入的可选择留在本机）。
class MuvCredential {
  MuvCredential({
    required this.id,
    required this.secret,
    required this.issuedAt,
    this.expiresAt,
    this.source = MuvCredentialSource.auto,
    this.networkName = '',
    List<String>? peerUris,
    this.joinCommand = '',
    this.raw = const <String, dynamic>{},
  }) : peerUris = List<String>.from(peerUris ?? const <String>[]);

  final String id;
  final String secret;
  final DateTime issuedAt;
  final DateTime? expiresAt;

  /// 来源：自动签发 / 手动导入。
  final MuvCredentialSource source;

  /// 手动导入时可单独指定网络名（为空则沿用端点配置里的 networkName）。
  final String networkName;

  /// 服务端返回的入口节点（可覆盖本地配置）。
  final List<String> peerUris;

  /// 服务端给出的参考命令，仅用于展示/排错。
  final String joinCommand;

  final Map<String, dynamic> raw;

  Duration? get remaining {
    final at = expiresAt;
    if (at == null) return null;
    final d = at.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  bool get isExpired {
    final at = expiresAt;
    if (at == null) return false;
    return DateTime.now().isAfter(at);
  }

  String get maskedSecret {
    if (secret.length <= 12) return '${secret.substring(0, secret.length ~/ 2)}…';
    return '${secret.substring(0, 6)}…${secret.substring(secret.length - 4)}';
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

  bool get isManual => source == MuvCredentialSource.manual;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'secret': secret,
        'issuedAt': issuedAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'source': source.name,
        'networkName': networkName,
        'peerUris': peerUris,
        'joinCommand': joinCommand,
      };

  factory MuvCredential.fromJson(Map<String, dynamic> json) => MuvCredential(
        id: '${json['id'] ?? ''}',
        secret: '${json['secret'] ?? ''}',
        issuedAt: MuvAccount._date(json['issuedAt']) ?? DateTime.now(),
        expiresAt: MuvAccount._date(json['expiresAt']),
        source: '${json['source'] ?? ''}' == MuvCredentialSource.manual.name
            ? MuvCredentialSource.manual
            : MuvCredentialSource.auto,
        networkName: '${json['networkName'] ?? ''}',
        peerUris: json['peerUris'] is List
            ? [
                for (final e in json['peerUris'] as List)
                  if ('$e'.trim().isNotEmpty) '$e'.trim(),
              ]
            : const <String>[],
        joinCommand: '${json['joinCommand'] ?? ''}',
      );
}

/// 连接阶段。
enum MuvPhase {
  /// 未登录 / 空闲。
  idle,

  /// 正在走 OAuth 登录。
  authorizing,

  /// 正在向凭据服务申请新密钥。
  issuing,

  /// 正在启动 EasyTier 实例。
  connecting,

  /// 已连入 MUV 网络。
  connected,

  /// 断开中。
  disconnecting,

  /// 出错。
  failed;

  String get label => switch (this) {
        MuvPhase.idle => '未连接',
        MuvPhase.authorizing => '登录中',
        MuvPhase.issuing => '申请密钥',
        MuvPhase.connecting => '连接中',
        MuvPhase.connected => '已连接',
        MuvPhase.disconnecting => '断开中',
        MuvPhase.failed => '连接失败',
      };

  bool get busy =>
      this == MuvPhase.authorizing ||
      this == MuvPhase.issuing ||
      this == MuvPhase.connecting ||
      this == MuvPhase.disconnecting;
}

/// 页面展示用事件（ring buffer）。
class MuvEvent {
  MuvEvent(this.message, {this.isError = false}) : time = DateTime.now();

  final DateTime time;
  final String message;
  final bool isError;

  String get timeText {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

/// 凭据服务 / OAuth 服务返回的错误。
class MuvApiException implements Exception {
  MuvApiException(this.message, {this.statusCode, this.body});

  final String message;
  final int? statusCode;
  final String? body;

  @override
  String toString() {
    final code = statusCode == null ? '' : 'HTTP $statusCode: ';
    return '$code$message';
  }
}

/// 尝试从任意 JSON 结构里取出一个字符串字段。
String muvPickString(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final v = json[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is num) return '$v';
  }
  for (final value in json.values) {
    if (value is Map) {
      final nested = muvPickString(Map<String, dynamic>.from(value), keys);
      if (nested.isNotEmpty) return nested;
    }
  }
  return '';
}

/// 尝试从任意 JSON 结构里取出一个数字字段。
int? muvPickInt(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final v = json[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) {
      final parsed = int.tryParse(v.trim());
      if (parsed != null) return parsed;
    }
  }
  for (final value in json.values) {
    if (value is Map) {
      final nested =
          muvPickInt(Map<String, dynamic>.from(value), keys);
      if (nested != null) return nested;
    }
  }
  return null;
}

/// 尝试从任意 JSON 结构里取出一个字符串数组。
List<String> muvPickStringList(Map<String, dynamic> json, List<String> keys) {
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
  for (final value in json.values) {
    if (value is Map) {
      final nested =
          muvPickStringList(Map<String, dynamic>.from(value), keys);
      if (nested.isNotEmpty) return nested;
    }
  }
  return const <String>[];
}

/// 安全解析 JSON 字符串。
Map<String, dynamic> muvDecodeMap(String body) {
  final text = body.trim();
  if (text.isEmpty) return const <String, dynamic>{};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
      return Map<String, dynamic>.from(decoded.first as Map);
    }
  } catch (_) {}
  return const <String, dynamic>{};
}
