import 'dart:convert';

/// MUV 二代客户端的全部外部依赖参数。
///
/// 这里把 OAuth 端点、凭据签发端点、网络名、入口节点等全部集中成一份可序列化
/// 配置：默认值对应 MUA Union / easytier-cred-manager 的现行约定，实际部署时
/// 只需要在「设置 → MUV 网络」里改字符串，或直接改本文件的 defaults()，
/// 不需要触碰任何业务流程代码。
class MuvEndpoints {
  MuvEndpoints({
    this.oauthAuthorizeUrl = '',
    this.oauthTokenUrl = '',
    this.oauthUserinfoUrl = '',
    this.oauthRevokeUrl = '',
    this.oauthClientId = '',
    this.oauthClientSecret = '',
    List<String>? oauthScopes,
    this.oauthUsePkce = true,
    this.oauthExtraAuthorizeParams = const <String, String>{},
    this.callbackPort = 0,
    this.credentialApiBase = '',
    this.credentialIssuePath = '/api/muv/v2/credential',
    this.credentialRevokePath = '/api/muv/v2/credential/revoke',
    this.credentialUserinfoPath = '/api/me',
    this.credentialAuthScheme = 'Bearer',
    this.credentialExtraHeaders = const <String, String>{},
    this.networkName = 'MUV',
    List<String>? peerUris,
    this.dhcp = true,
    this.ipv4 = '',
    this.devName = 'muv',
    this.mtu = '1380',
    this.noTun = false,
    this.requestedTtlSeconds = 2592000,
    this.credentialLabelPrefix = 'muv2',
    this.autoConnectOnLaunch = false,
    this.autoRenew = true,
    this.revokeOnExit = false,
    this.handshakeTimeoutSeconds = 180,
  })  : oauthScopes = List<String>.from(oauthScopes ?? const <String>[]),
        peerUris = List<String>.from(peerUris ?? const <String>[]);

  /// MUA Union OAuth2 授权端点。
  final String oauthAuthorizeUrl;

  /// MUA Union OAuth2 令牌端点。
  final String oauthTokenUrl;

  /// MUA Union OAuth2 用户信息端点。
  final String oauthUserinfoUrl;

  /// 可选的注销/吊销端点（留空则只清本地状态）。
  final String oauthRevokeUrl;

  /// 客户端在 MUA Union 注册的 client_id。
  final String oauthClientId;

  /// public client 留空；confidential client 才需要。
  final String oauthClientSecret;

  /// 申请的作用域，空表示不带 scope 参数。
  final List<String> oauthScopes;

  /// 是否使用 PKCE(S256)。桌面端推荐 true。
  final bool oauthUsePkce;

  /// 附加到授权 URL 上的自定义参数。
  final Map<String, String> oauthExtraAuthorizeParams;

  /// 本地回调监听端口，0 表示由系统分配（推荐）。
  final int callbackPort;

  /// 凭据管理服务地址，例如 https://cred.muv.example.com
  final String credentialApiBase;

  /// 签发凭据的路径。
  final String credentialIssuePath;

  /// 撤销凭据的路径（可选）。
  final String credentialRevokePath;

  /// 校验登录态的路径（可选，用于 token 有效性检查）。
  final String credentialUserinfoPath;

  /// 调用凭据服务时的认证方案，默认 Bearer。
  final String credentialAuthScheme;

  /// 调用凭据服务时附加的请求头。
  final Map<String, String> credentialExtraHeaders;

  /// MUV 二代的 EasyTier 网络名（必须与管理节点完全一致）。
  final String networkName;

  /// 入口节点（握手节点）列表，例如 tcp://node.muv.example.com:11010。
  final List<String> peerUris;

  /// 是否由网络分配虚拟 IP。
  final bool dhcp;

  /// dhcp=false 时使用的静态地址，例如 10.144.0.23/24。
  final String ipv4;

  /// 虚拟网卡名。
  final String devName;

  /// MTU。
  final String mtu;

  /// 是否禁用 TUN（仅调试用）。
  final bool noTun;

  /// 向凭据服务申请的凭据 TTL（秒）。
  final int requestedTtlSeconds;

  /// 凭据 label 前缀，便于服务端审计区分设备。
  final String credentialLabelPrefix;

  /// 启动后自动连接（登录态有效时）。
  final bool autoConnectOnLaunch;

  /// 密钥到期前自动续签并重连（保持长连接不断）。
  final bool autoRenew;

  /// 退出客户端时是否主动撤销本次凭据。
  final bool revokeOnExit;

  /// 等待浏览器回调的超时时间。
  final int handshakeTimeoutSeconds;

  static const String defaultAuthorize =
      'https://skin.mualliance.ltd/api/union/oauth2/authorize';
  static const String defaultToken =
      'https://skin.mualliance.ltd/api/union/oauth2/token';
  static const String defaultUserinfo =
      'https://skin.mualliance.ltd/api/union/oauth2/user';

  /// 出厂默认值。
  ///
  /// 说明：MUA Union 的具体 client_id 与 MUV 凭据服务地址需要由 MUV 运营方下发，
  /// 这里给出可直接跑通 OAuth 跳转的占位值，改配置即可生效。
  factory MuvEndpoints.defaults() => MuvEndpoints(
        oauthAuthorizeUrl: defaultAuthorize,
        oauthTokenUrl: defaultToken,
        oauthUserinfoUrl: defaultUserinfo,
        oauthClientId: 'muv-client',
        credentialApiBase: 'https://cred.muv.mualliance.ltd',
        credentialIssuePath: '/api/muv/v2/credential',
        credentialRevokePath: '/api/muv/v2/credential/revoke',
        credentialUserinfoPath: '/api/me',
        networkName: 'MUV',
        peerUris: const <String>['tcp://node.muv.mualliance.ltd:11010'],
      );

  bool get isOAuthConfigured =>
      oauthAuthorizeUrl.isNotEmpty &&
      oauthTokenUrl.isNotEmpty &&
      oauthClientId.isNotEmpty;

  bool get isCredentialConfigured => credentialApiBase.isNotEmpty;

  String get issueUrl => _join(credentialApiBase, credentialIssuePath);

  String get revokeUrl => _join(credentialApiBase, credentialRevokePath);

  String get userinfoUrl => _join(credentialApiBase, credentialUserinfoPath);

  static String _join(String base, String path) {
    final b = base.trim();
    if (b.isEmpty) return path;
    if (path.isEmpty) return b;
    final head = b.endsWith('/') ? b.substring(0, b.length - 1) : b;
    final tail = path.startsWith('/') ? path : '/$path';
    return '$head$tail';
  }

  /// 局部改字段（界面编辑用）。
  MuvEndpoints copyWith({
    String? oauthAuthorizeUrl,
    String? oauthTokenUrl,
    String? oauthUserinfoUrl,
    String? oauthRevokeUrl,
    String? oauthClientId,
    String? oauthClientSecret,
    List<String>? oauthScopes,
    bool? oauthUsePkce,
    Map<String, String>? oauthExtraAuthorizeParams,
    int? callbackPort,
    String? credentialApiBase,
    String? credentialIssuePath,
    String? credentialRevokePath,
    String? credentialUserinfoPath,
    String? credentialAuthScheme,
    Map<String, String>? credentialExtraHeaders,
    String? networkName,
    List<String>? peerUris,
    bool? dhcp,
    String? ipv4,
    String? devName,
    String? mtu,
    bool? noTun,
    int? requestedTtlSeconds,
    String? credentialLabelPrefix,
    bool? autoConnectOnLaunch,
    bool? autoRenew,
    bool? revokeOnExit,
    int? handshakeTimeoutSeconds,
  }) {
    return MuvEndpoints(
        oauthAuthorizeUrl: oauthAuthorizeUrl ?? this.oauthAuthorizeUrl,
        oauthTokenUrl: oauthTokenUrl ?? this.oauthTokenUrl,
        oauthUserinfoUrl: oauthUserinfoUrl ?? this.oauthUserinfoUrl,
        oauthRevokeUrl: oauthRevokeUrl ?? this.oauthRevokeUrl,
        oauthClientId: oauthClientId ?? this.oauthClientId,
        oauthClientSecret: oauthClientSecret ?? this.oauthClientSecret,
        oauthScopes: oauthScopes ?? this.oauthScopes,
        oauthUsePkce: oauthUsePkce ?? this.oauthUsePkce,
        oauthExtraAuthorizeParams: oauthExtraAuthorizeParams ?? this.oauthExtraAuthorizeParams,
        callbackPort: callbackPort ?? this.callbackPort,
        credentialApiBase: credentialApiBase ?? this.credentialApiBase,
        credentialIssuePath: credentialIssuePath ?? this.credentialIssuePath,
        credentialRevokePath: credentialRevokePath ?? this.credentialRevokePath,
        credentialUserinfoPath: credentialUserinfoPath ?? this.credentialUserinfoPath,
        credentialAuthScheme: credentialAuthScheme ?? this.credentialAuthScheme,
        credentialExtraHeaders: credentialExtraHeaders ?? this.credentialExtraHeaders,
        networkName: networkName ?? this.networkName,
        peerUris: peerUris ?? this.peerUris,
        dhcp: dhcp ?? this.dhcp,
        ipv4: ipv4 ?? this.ipv4,
        devName: devName ?? this.devName,
        mtu: mtu ?? this.mtu,
        noTun: noTun ?? this.noTun,
        requestedTtlSeconds: requestedTtlSeconds ?? this.requestedTtlSeconds,
        credentialLabelPrefix: credentialLabelPrefix ?? this.credentialLabelPrefix,
        autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
        autoRenew: autoRenew ?? this.autoRenew,
        revokeOnExit: revokeOnExit ?? this.revokeOnExit,
        handshakeTimeoutSeconds: handshakeTimeoutSeconds ?? this.handshakeTimeoutSeconds,
    );
  }

  MuvEndpoints copy() => MuvEndpoints.fromJson(toJson());

  Map<String, dynamic> toJson() => <String, dynamic>{
        'oauthAuthorizeUrl': oauthAuthorizeUrl,
        'oauthTokenUrl': oauthTokenUrl,
        'oauthUserinfoUrl': oauthUserinfoUrl,
        'oauthRevokeUrl': oauthRevokeUrl,
        'oauthClientId': oauthClientId,
        'oauthClientSecret': oauthClientSecret,
        'oauthScopes': oauthScopes,
        'oauthUsePkce': oauthUsePkce,
        'oauthExtraAuthorizeParams': oauthExtraAuthorizeParams,
        'callbackPort': callbackPort,
        'credentialApiBase': credentialApiBase,
        'credentialIssuePath': credentialIssuePath,
        'credentialRevokePath': credentialRevokePath,
        'credentialUserinfoPath': credentialUserinfoPath,
        'credentialAuthScheme': credentialAuthScheme,
        'credentialExtraHeaders': credentialExtraHeaders,
        'networkName': networkName,
        'peerUris': peerUris,
        'dhcp': dhcp,
        'ipv4': ipv4,
        'devName': devName,
        'mtu': mtu,
        'noTun': noTun,
        'requestedTtlSeconds': requestedTtlSeconds,
        'credentialLabelPrefix': credentialLabelPrefix,
        'autoConnectOnLaunch': autoConnectOnLaunch,
        'autoRenew': autoRenew,
        'revokeOnExit': revokeOnExit,
        'handshakeTimeoutSeconds': handshakeTimeoutSeconds,
      };

  factory MuvEndpoints.fromJson(Map<String, dynamic> json) {
    final base = MuvEndpoints.defaults();
    return MuvEndpoints(
      oauthAuthorizeUrl:
          _str(json['oauthAuthorizeUrl'], base.oauthAuthorizeUrl),
      oauthTokenUrl: _str(json['oauthTokenUrl'], base.oauthTokenUrl),
      oauthUserinfoUrl:
          _str(json['oauthUserinfoUrl'], base.oauthUserinfoUrl),
      oauthRevokeUrl: _str(json['oauthRevokeUrl'], base.oauthRevokeUrl),
      oauthClientId: _str(json['oauthClientId'], base.oauthClientId),
      oauthClientSecret:
          _str(json['oauthClientSecret'], base.oauthClientSecret),
      oauthScopes: _strList(json['oauthScopes'], base.oauthScopes),
      oauthUsePkce: _bool(json['oauthUsePkce'], base.oauthUsePkce),
      oauthExtraAuthorizeParams:
          _strMap(json['oauthExtraAuthorizeParams'], base.oauthExtraAuthorizeParams),
      callbackPort: _int(json['callbackPort'], base.callbackPort),
      credentialApiBase:
          _str(json['credentialApiBase'], base.credentialApiBase),
      credentialIssuePath:
          _str(json['credentialIssuePath'], base.credentialIssuePath),
      credentialRevokePath:
          _str(json['credentialRevokePath'], base.credentialRevokePath),
      credentialUserinfoPath:
          _str(json['credentialUserinfoPath'], base.credentialUserinfoPath),
      credentialAuthScheme:
          _str(json['credentialAuthScheme'], base.credentialAuthScheme),
      credentialExtraHeaders:
          _strMap(json['credentialExtraHeaders'], base.credentialExtraHeaders),
      networkName: _str(json['networkName'], base.networkName),
      peerUris: _strList(json['peerUris'], base.peerUris),
      dhcp: _bool(json['dhcp'], base.dhcp),
      ipv4: _str(json['ipv4'], base.ipv4),
      devName: _str(json['devName'], base.devName),
      mtu: _str(json['mtu'], base.mtu),
      noTun: _bool(json['noTun'], base.noTun),
      requestedTtlSeconds:
          _int(json['requestedTtlSeconds'], base.requestedTtlSeconds),
      credentialLabelPrefix:
          _str(json['credentialLabelPrefix'], base.credentialLabelPrefix),
      autoConnectOnLaunch:
          _bool(json['autoConnectOnLaunch'], base.autoConnectOnLaunch),
      autoRenew: _bool(json['autoRenew'], base.autoRenew),
      revokeOnExit: _bool(json['revokeOnExit'], base.revokeOnExit),
      handshakeTimeoutSeconds:
          _int(json['handshakeTimeoutSeconds'], base.handshakeTimeoutSeconds),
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

  static Map<String, String> _strMap(Object? v, Map<String, String> fallback) {
    if (v is Map) {
      final out = <String, String>{};
      v.forEach((k, value) {
        out['$k'] = '$value';
      });
      return out;
    }
    return Map<String, String>.from(fallback);
  }
}
