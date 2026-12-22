import 'dart:convert';

/// TierClient 的默认网络配置。
///
/// 这里同时承载两套**并行**的连接方式，二者互不依赖：
/// 1. TierHub 自动账户：用用户名密码登录 TierHub，由服务端签发凭据；
/// 2. 手动配置自有网络：直接填网络名、入口节点与凭据（[manualSecret]），
///    完全不经过 TierHub。
///
/// 所有字段都可在「网络配置」里改并落盘，不触碰业务流程代码。
class TierhubEndpoints {
  TierhubEndpoints({
    this.serverBaseUrl = defaultServerBaseUrl,
    this.apiPrefix = defaultApiPrefix,
    this.networkName = defaultNetworkName,
    List<String>? peerUris,
    this.credentialType = 'node',
    this.allowRelay = true,
    this.devName = 'tierclient',
    this.mtu = '1380',
    this.noTun = false,
    this.dhcp = true,
    this.ipv4 = '',
    this.manualSecret = '',
    this.manualNetworkName = '',
    List<String>? manualPeerUris,
    this.preferManualCredential = false,
    this.autoConnectOnLaunch = false,
    this.autoRenew = true,
    this.revokeOnExit = false,
    this.renewLeadSeconds = 3600,
    this.requestTimeoutSeconds = 30,
  })  : peerUris = List<String>.from(peerUris ?? const <String>[]),
        manualPeerUris = List<String>.from(manualPeerUris ?? const <String>[]);

  static const String defaultServerBaseUrl = 'http://127.0.0.1:8000';
  static const String defaultApiPrefix = '/api/v1';
  static const String defaultNetworkName = 'tierhub';

  /// TierHub 服务端地址，例如 http://127.0.0.1:8000 。
  final String serverBaseUrl;

  /// TierHub API 前缀。
  final String apiPrefix;

  /// 网络名（必须与网络里的管理节点一致）。
  final String networkName;

  /// 入口节点列表，例如 tcp://1.2.3.4:11010 。
  final List<String> peerUris;

  /// 申请凭据时声明的类型：node / server / user。
  final String credentialType;

  /// 申请凭据时是否允许中继。
  final bool allowRelay;

  /// 虚拟网卡名。
  final String devName;

  /// MTU。
  final String mtu;

  /// 是否禁用 TUN（仅调试用）。
  final bool noTun;

  /// 是否由网络分配虚拟 IP。
  final bool dhcp;

  /// dhcp=false 时使用的静态地址，例如 10.144.0.23/24 。
  final String ipv4;

  // ------------------------------------------------------------ 手动配置网络

  /// 手动填充的网络凭据（EasyTier credential）。填了就能在完全不登录 TierHub
  /// 的情况下加入自有网络。
  final String manualSecret;

  /// 手动模式下单独指定的网络名（为空则沿用 [networkName]）。
  final String manualNetworkName;

  /// 手动模式下单独指定的入口节点（为空则沿用 [peerUris]）。
  final List<String> manualPeerUris;

  /// 同时存在两套可用凭据时，是否优先用手动配置的那一套。
  final bool preferManualCredential;

  // ---------------------------------------------------------------- 行为开关

  /// 启动后自动连接。
  final bool autoConnectOnLaunch;

  /// 凭据到期前自动续期（新建凭据并撤销旧凭据）。
  final bool autoRenew;

  /// 退出客户端时撤销本次自动签发的凭据。
  final bool revokeOnExit;

  /// 提前多少秒开始续期。
  final int renewLeadSeconds;

  /// HTTP 请求超时（秒）。
  final int requestTimeoutSeconds;

  bool get isServerConfigured => serverBaseUrl.trim().isNotEmpty;

  bool get hasManualCredential => manualSecret.trim().isNotEmpty;

  /// 手动模式下最终生效的网络名。
  String get effectiveManualNetworkName {
    final own = manualNetworkName.trim();
    if (own.isNotEmpty) return own;
    final base = networkName.trim();
    return base.isEmpty ? defaultNetworkName : base;
  }

  List<String> get effectiveManualPeerUris =>
      manualPeerUris.isNotEmpty ? manualPeerUris : peerUris;

  /// 拼出完整接口地址。
  String url(String path) {
    final base = serverBaseUrl.trim();
    final prefix = apiPrefix.trim();
    final head = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final mid = prefix.isEmpty
        ? ''
        : (prefix.startsWith('/') ? prefix : '/$prefix');
    final tail = path.startsWith('/') ? path : '/$path';
    return '$head$mid$tail';
  }

  TierhubEndpoints copyWith({
    String? serverBaseUrl,
    String? apiPrefix,
    String? networkName,
    List<String>? peerUris,
    String? credentialType,
    bool? allowRelay,
    String? devName,
    String? mtu,
    bool? noTun,
    bool? dhcp,
    String? ipv4,
    String? manualSecret,
    String? manualNetworkName,
    List<String>? manualPeerUris,
    bool? preferManualCredential,
    bool? autoConnectOnLaunch,
    bool? autoRenew,
    bool? revokeOnExit,
    int? renewLeadSeconds,
    int? requestTimeoutSeconds,
  }) {
    return TierhubEndpoints(
      serverBaseUrl: serverBaseUrl ?? this.serverBaseUrl,
      apiPrefix: apiPrefix ?? this.apiPrefix,
      networkName: networkName ?? this.networkName,
      peerUris: peerUris ?? this.peerUris,
      credentialType: credentialType ?? this.credentialType,
      allowRelay: allowRelay ?? this.allowRelay,
      devName: devName ?? this.devName,
      mtu: mtu ?? this.mtu,
      noTun: noTun ?? this.noTun,
      dhcp: dhcp ?? this.dhcp,
      ipv4: ipv4 ?? this.ipv4,
      manualSecret: manualSecret ?? this.manualSecret,
      manualNetworkName: manualNetworkName ?? this.manualNetworkName,
      manualPeerUris: manualPeerUris ?? this.manualPeerUris,
      preferManualCredential:
          preferManualCredential ?? this.preferManualCredential,
      autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
      autoRenew: autoRenew ?? this.autoRenew,
      revokeOnExit: revokeOnExit ?? this.revokeOnExit,
      renewLeadSeconds: renewLeadSeconds ?? this.renewLeadSeconds,
      requestTimeoutSeconds:
          requestTimeoutSeconds ?? this.requestTimeoutSeconds,
    );
  }

  TierhubEndpoints copy() => TierhubEndpoints.fromJson(toJson());

  Map<String, dynamic> toJson() => <String, dynamic>{
        'serverBaseUrl': serverBaseUrl,
        'apiPrefix': apiPrefix,
        'networkName': networkName,
        'peerUris': peerUris,
        'credentialType': credentialType,
        'allowRelay': allowRelay,
        'devName': devName,
        'mtu': mtu,
        'noTun': noTun,
        'dhcp': dhcp,
        'ipv4': ipv4,
        'manualSecret': manualSecret,
        'manualNetworkName': manualNetworkName,
        'manualPeerUris': manualPeerUris,
        'preferManualCredential': preferManualCredential,
        'autoConnectOnLaunch': autoConnectOnLaunch,
        'autoRenew': autoRenew,
        'revokeOnExit': revokeOnExit,
        'renewLeadSeconds': renewLeadSeconds,
        'requestTimeoutSeconds': requestTimeoutSeconds,
      };

  factory TierhubEndpoints.defaults() => TierhubEndpoints();

  factory TierhubEndpoints.fromJson(Map<String, dynamic> json) {
    final base = TierhubEndpoints();
    return TierhubEndpoints(
      serverBaseUrl: _str(json['serverBaseUrl'], base.serverBaseUrl),
      apiPrefix: _str(json['apiPrefix'], base.apiPrefix),
      networkName: _str(json['networkName'], base.networkName),
      peerUris: _strList(json['peerUris'], base.peerUris),
      credentialType: _str(json['credentialType'], base.credentialType),
      allowRelay: _bool(json['allowRelay'], base.allowRelay),
      devName: _str(json['devName'], base.devName),
      mtu: _str(json['mtu'], base.mtu),
      noTun: _bool(json['noTun'], base.noTun),
      dhcp: _bool(json['dhcp'], base.dhcp),
      ipv4: _str(json['ipv4'], base.ipv4),
      manualSecret: _str(json['manualSecret'], base.manualSecret),
      manualNetworkName: _str(json['manualNetworkName'], base.manualNetworkName),
      manualPeerUris: _strList(json['manualPeerUris'], base.manualPeerUris),
      preferManualCredential:
          _bool(json['preferManualCredential'], base.preferManualCredential),
      autoConnectOnLaunch:
          _bool(json['autoConnectOnLaunch'], base.autoConnectOnLaunch),
      autoRenew: _bool(json['autoRenew'], base.autoRenew),
      revokeOnExit: _bool(json['revokeOnExit'], base.revokeOnExit),
      renewLeadSeconds:
          _int(json['renewLeadSeconds'], base.renewLeadSeconds),
      requestTimeoutSeconds:
          _int(json['requestTimeoutSeconds'], base.requestTimeoutSeconds),
    );
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  static String _str(Object? v, String fallback) {
    if (v is String) return v;
    if (v == null) return fallback;
    return '$v';
  }

  static int _int(Object? v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? fallback;
  }

  static bool _bool(Object? v, bool fallback) {
    if (v is bool) return v;
    if (v is String) {
      final s = v.toLowerCase().trim();
      if (s == 'true') return true;
      if (s == 'false') return false;
    }
    return fallback;
  }

  static List<String> _strList(Object? v, List<String> fallback) {
    if (v is List) {
      return <String>[
        for (final e in v)
          if ('$e'.trim().isNotEmpty) '$e'.trim(),
      ];
    }
    if (v is String && v.trim().isNotEmpty) {
      return v
          .split(RegExp(r'[,\n]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return List<String>.from(fallback);
  }
}
