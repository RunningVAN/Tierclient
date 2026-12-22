import 'dart:async';
import 'dart:convert';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:http/http.dart' as http;

/// 服务端 join 参数（网络名 + 入口节点），来自 /credentials/join-params。
class TierhubJoinParams {
  const TierhubJoinParams({
    this.networkName = '',
    this.peerUris = const <String>[],
    this.raw = const <String, dynamic>{},
  });

  final String networkName;
  final List<String> peerUris;
  final Map<String, dynamic> raw;
}

/// TierHub HTTP 客户端。
///
/// 认证方式与服务端实现一致：
/// - 读接口：Cookie `tierhub_session`；
/// - 写接口：额外带 `X-CSRF-Token`（登录/注册响应里下发）。
///
/// 客户端没有浏览器，因此 Cookie 由本类自己保存与回填。
class TierhubApi {
  TierhubApi(this._log);

  final LogService _log;

  static const String _module = 'TierHub';
  static const String sessionCookieName = 'tierhub_session';

  /// 当前会话 Cookie（`tierhub_session=xxxx` 形式，_ 含名称便于直接放进
  /// Cookie 请求头）。
  String? _cookie;

  String? get cookie => _cookie;

  void restoreCookie(String? value) {
    _cookie = (value == null || value.trim().isEmpty) ? null : value.trim();
  }

  void clearCookie() => _cookie = null;

  // -------------------------------------------------------------- 认证相关

  /// 用户名密码登录。
  Future<TierhubSession> login(
    TierhubEndpoints ep, {
    required String username,
    required String password,
  }) async {
    final data = await _json(
      ep,
      'POST',
      '/auth/login',
      body: <String, dynamic>{'username': username, 'password': password},
      captureCookie: true,
    );
    return _session(data);
  }

  /// 注册并直接进入登录态。
  Future<TierhubSession> register(
    TierhubEndpoints ep, {
    required String username,
    required String password,
    String displayName = '',
  }) async {
    final data = await _json(
      ep,
      'POST',
      '/auth/register',
      body: <String, dynamic>{
        'username': username,
        'password': password,
        if (displayName.trim().isNotEmpty) 'display_name': displayName.trim(),
      },
      captureCookie: true,
    );
    return _session(data);
  }

  /// 取当前登录账号（校验会话是否仍然有效）。
  Future<TierhubUser> me(TierhubEndpoints ep) async {
    final data = await _json(ep, 'GET', '/me');
    final user = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : data;
    return TierhubUser.fromJson(user);
  }

  /// 退出登录（服务端销毁会话）。
  Future<void> logout(TierhubEndpoints ep, String csrfToken) async {
    try {
      await _json(ep, 'POST', '/auth/logout', csrfToken: csrfToken);
    } finally {
      clearCookie();
    }
  }

  // -------------------------------------------------------------- 网络参数

  /// 取当前用户的入网参数（网络名、入口节点）。
  Future<TierhubJoinParams> joinParams(TierhubEndpoints ep) async {
    final data = await _json(ep, 'GET', '/credentials/join-params');
    return TierhubJoinParams(
      networkName: pickString(
        data,
        const ['network_name', 'networkName', 'network', 'easytier_network_name'],
      ),
      peerUris: pickStringList(
        data,
        const [
          'peer_uris',
          'peerUris',
          'peer_uri',
          'peerUri',
          'peers',
          'peer',
          'listeners',
        ],
      ),
      raw: data,
    );
  }

  // ---------------------------------------------------------------- 凭据

  /// 申请一份凭据。
  ///
  /// 注意：`credential_secret` 服务端只返回一次且不落库，客户端必须立刻使用
  /// 或丢弃，不要写入日志。
  Future<TierhubCredential> issueCredential(
    TierhubEndpoints ep, {
    required String csrfToken,
    required String type,
    required String label,
    required bool allowRelay,
  }) async {
    final data = await _json(
      ep,
      'POST',
      '/credentials',
      csrfToken: csrfToken,
      body: <String, dynamic>{
        'type': type,
        'label': label,
        'allow_relay': allowRelay,
      },
    );

    final credentialRaw = data['credential'] is Map
        ? Map<String, dynamic>.from(data['credential'] as Map)
        : <String, dynamic>{};
    final secret = pickString(
      data,
      const ['credential_secret', 'credentialSecret', 'secret'],
    );
    if (secret.isEmpty) {
      throw TierhubApiException('服务端未返回 credential_secret');
    }
    final networkName = pickString(
      credentialRaw,
      const ['network_name', 'networkName', 'network'],
    );
    final peers = pickStringList(
      credentialRaw,
      const ['peer_uris', 'peerUris', 'peers'],
    );
    final joinCommand = pickString(
      data,
      const ['join_command', 'joinCommand'],
    );

    return TierhubCredential(
      rowId: pickString(credentialRaw, const ['id', 'row_id', 'cred_row_id']),
      credentialId: pickString(
        credentialRaw,
        const ['credential_id', 'credentialId'],
      ),
      secret: secret,
      issuedAt: tryParseDate(credentialRaw['issued_at']) ??
          tryParseDate(credentialRaw['created_at']) ??
          DateTime.now(),
      expiresAt: tryParseDate(credentialRaw['expiry_at']) ??
          tryParseDate(credentialRaw['expires_at']),
      type: pickString(credentialRaw, const ['type', 'credential_type']),
      label: pickString(credentialRaw, const ['label', 'name']),
      networkName: networkName,
      peerUris: peers,
      joinCommand: joinCommand,
      raw: <String, dynamic>{...credentialRaw, 'join_command': joinCommand},
    );
  }

  /// 撤销凭据。路径参数使用 credentials 表行 id。
  Future<void> revokeCredential(
    TierhubEndpoints ep, {
    required String csrfToken,
    required String rowId,
  }) async {
    if (rowId.trim().isEmpty) {
      throw TierhubApiException('凭据缺少行 id，无法撤销');
    }
    await _json(
      ep,
      'POST',
      '/credentials/${Uri.encodeComponent(rowId.trim())}/revoke',
      csrfToken: csrfToken,
    );
  }

  // -------------------------------------------------------------- 内部实现

  TierhubSession _session(Map<String, dynamic> data) {
    final userRaw = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : data;
    final csrf = pickString(data, const ['csrf_token', 'csrfToken']);
    final cookie = _cookie ?? '';
    return TierhubSession(
      user: TierhubUser.fromJson(userRaw),
      csrfToken: csrf,
      sessionCookie: cookie,
      savedAt: DateTime.now(),
    );
  }

  Future<Map<String, dynamic>> _json(
    TierhubEndpoints ep,
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? csrfToken,
    bool captureCookie = false,
  }) async {
    final uri = Uri.tryParse(ep.url(path));
    if (uri == null) {
      throw TierhubApiException('接口地址非法: ${ep.url(path)}');
    }
    if (!ep.isServerConfigured) {
      throw TierhubApiException('未配置 TierHub 服务端地址');
    }

    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'tierclient',
      if (body != null) 'Content-Type': 'application/json',
      // 服务端 OriginCheckMiddleware 对非安全方法强制同源校验：非浏览器客户端
      // 必须显式携带与请求地址同源的 Origin，否则 403 csrf_failed。
      'Origin': '${uri.scheme}://${uri.authority}',
      'Cookie': ?_cookie,
      if (csrfToken != null && csrfToken.isNotEmpty) 'X-CSRF-Token': csrfToken,
    };

    final timeout = Duration(seconds: ep.requestTimeoutSeconds);
    http.Response resp;
    try {
      final client = http.Client();
      try {
        final req = http.Request(method, uri)..headers.addAll(headers);
        if (body != null) req.body = jsonEncode(body);
        final streamed = await client.send(req).timeout(timeout);
        resp = await http.Response.fromStream(streamed);
      } finally {
        client.close();
      }
    } on TimeoutException {
      throw TierhubApiException('请求超时（${ep.requestTimeoutSeconds}s）: $uri');
    } catch (e) {
      throw TierhubApiException('无法连接 TierHub（$uri）：$e');
    }

    if (captureCookie) {
      _captureCookie(resp);
    }

    final decoded = decodeMap(resp.body);
    final envelopeOk = decoded['ok'];
    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : decoded;

    if (resp.statusCode >= 400 || envelopeOk == false) {
      final errRaw = decoded['error'] is Map
          ? Map<String, dynamic>.from(decoded['error'] as Map)
          : <String, dynamic>{};
      final code = pickString(errRaw, const ['code', 'error_code']);
      final message = pickString(errRaw, const ['message', 'detail', 'msg']);
      final text = message.isNotEmpty
          ? message
          : (resp.body.trim().isEmpty ? 'HTTP ${resp.statusCode}' : resp.body.trim());
      _log.warn(_module, '$method $path 失败(${resp.statusCode}): $text');
      throw TierhubApiException(
        text,
        statusCode: resp.statusCode,
        body: resp.body,
        code: code,
      );
    }

    return data;
  }

  void _captureCookie(http.Response resp) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    for (final part in raw.split(',')) {
      final head = part.split(';').first.trim();
      if (head.startsWith('$sessionCookieName=')) {
        _cookie = head;
        _log.info(_module, '已获取会话 Cookie');
        return;
      }
    }
  }
}
