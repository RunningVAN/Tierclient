import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_client_models.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// TierHub 客户端 API（Bearer 通行令牌，服务端 `/api/v1/client/*`）。
///
/// 与 [TierhubApi]（Cookie + CSRF）并行存在：本类只负责设备侧登录与凭据保障，
/// 不碰管理后台接口。
///
/// 关键行为：
/// - 登录走 OAuth2 授权码 + loopback 回调：服务端把一次性 `code` 回跳到
///   `http://127.0.0.1:<port>/tierhub/callback`，客户端再用它换通行令牌；
/// - `access_token` 到期前 [refreshLead] 自动刷新，刷新令牌轮换并落盘；
/// - 401 时自动刷新一次并重放原请求，避免 UI 层感知令牌过期；
/// - 刷新单飞：并发请求共用同一个刷新 Future，防止旧 refresh_token 被重放
///   而触发服务端的 `client.replay_detected` 全客户端吊销。
class TierhubClientApi {
  TierhubClientApi(this._log);

  final LogService _log;

  static const String _module = 'TierHub/Client';

  /// loopback 回调路径，必须与服务端 `client_service.LOOPBACK_CALLBACK_PATH` 一致。
  static const String callbackPath = '/tierhub/callback';

  /// 默认 OAuth 提供方 slug（Blessing Skin）。
  static const String defaultProviderSlug = 'blessingskin';

  /// access_token 提前刷新的余量。
  static const Duration refreshLead = Duration(seconds: 90);

  /// 等待用户在浏览器完成授权的上限。
  static const Duration loginTimeout = Duration(minutes: 5);

  TierhubClientSession? _session;
  Future<TierhubClientSession>? _refreshing;

  /// 会话变化回调（刷新轮换、登录、登出都会触发；null 表示会话已失效）。
  void Function(TierhubClientSession? session)? onSessionChanged;

  TierhubClientSession? get session => _session;

  bool get isSignedIn => _session != null && _session!.accessToken.trim().isNotEmpty;

  /// 恢复上次落盘的会话（不触发网络请求）。
  void restore(TierhubClientSession? value) {
    _session = value;
  }

  // ------------------------------------------------------------ 登录 / 登出

  /// 浏览器 OAuth 登录：开本地回调服务 → 打开系统浏览器 → 换通行令牌。
  Future<TierhubClientSession> login(
    TierhubEndpoints ep, {
    required String clientName,
    String providerSlug = defaultProviderSlug,
    void Function(String status)? onStatus,
  }) async {
    if (!ep.isServerConfigured) {
      throw TierhubApiException('未配置 TierHub 服务端地址');
    }

    final server = await _bindLoopback();
    final port = server.port;
    final completer = Completer<Uri>();
    late final StreamSubscription<HttpRequest> sub;

    sub = server.listen((HttpRequest req) async {
      if (req.uri.path != callbackPath) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final q = req.uri.queryParameters;
      final ok = (q['code'] ?? '').isNotEmpty;
      await _writeResultPage(req.response, ok: ok, reason: q['error'] ?? '');
      if (!completer.isCompleted) completer.complete(req.uri);
    });

    onStatus?.call('已在浏览器打开授权页面，请在浏览器中完成登录…');
    try {
      final startUri = buildStartUri(
        ep,
        port: port,
        clientName: clientName,
        providerSlug: providerSlug,
      );
      final opened = await launchUrl(startUri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw TierhubApiException('无法打开系统浏览器完成授权');
      }

      final callback = await completer.future.timeout(loginTimeout);
      final error = (callback.queryParameters['error'] ?? '').trim();
      if (error.isNotEmpty) {
        throw TierhubApiException(
          describeOAuthError(error, providerSlug),
          code: error,
        );
      }
      final code = (callback.queryParameters['code'] ?? '').trim();
      if (code.isEmpty) {
        throw TierhubApiException('授权回调缺少 code');
      }
      onStatus?.call('授权成功，正在换取通行令牌…');
      return await exchangeCode(
        ep,
        code: code,
        clientName: clientName,
        providerSlug: providerSlug,
      );
    } on TimeoutException {
      throw TierhubApiException('授权超时（${loginTimeout.inMinutes} 分钟未完成）');
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  /// 构造服务端授权入口地址（loopback 端口 + 客户端名）。
  Uri buildStartUri(
    TierhubEndpoints ep, {
    required int port,
    required String clientName,
    String providerSlug = defaultProviderSlug,
  }) {
    final base = Uri.tryParse(ep.url('/client/auth/${Uri.encodeComponent(providerSlug)}/start'));
    if (base == null) {
      throw TierhubApiException('授权地址非法: ${ep.url('/client/auth/$providerSlug/start')}');
    }
    return base.replace(queryParameters: <String, String>{
      'port': '$port',
      'client_name': clientName,
    });
  }

  /// 用一次性授权码换通行令牌。
  Future<TierhubClientSession> exchangeCode(
    TierhubEndpoints ep, {
    required String code,
    required String clientName,
    String providerSlug = defaultProviderSlug,
  }) {
    return _tokenRequest(ep, <String, dynamic>{
      'grant_type': 'authorization_code',
      'code': code,
      'client_name': clientName,
    }, providerSlug: providerSlug);
  }

  /// 服务端启用的登录方式（`GET /auth/config` 的 `oauth_providers`）。
  ///
  /// 拉取失败时抛异常，由调用方决定回退策略；空列表表示服务端未配置任何
  /// provider（此时登录必然返回 `provider_not_found`）。
  Future<List<TierhubOAuthProvider>> fetchProviders(TierhubEndpoints ep) async {
    final data = await _send(
      ep,
      'GET',
      '/auth/config',
      auth: false,
      retryOn401: false,
    );
    final raw = data['oauth_providers'];
    if (raw is! List) return const <TierhubOAuthProvider>[];
    return raw
        .whereType<Map>()
        .map((Map e) => TierhubOAuthProvider.fromJson(
              Map<String, dynamic>.from(e),
            ))
        .whereType<TierhubOAuthProvider>()
        .toList(growable: false);
  }

  /// 把服务端回跳的 `error` 码翻成可执行的中文提示。
  static String describeOAuthError(String code, String providerSlug) {
    switch (code) {
      case 'provider_not_found':
        return '服务端未配置登录方式「$providerSlug」：请在服务端 config.toml 的 '
            '[oauth.providers] 中增加该 provider 后重试';
      case 'state_invalid':
      case 'state_expired':
        return '授权状态已失效（$code）：授权页停留过久或被重复使用，请重新发起登录';
      case 'access_denied':
        return '授权被取消：你在授权页拒绝了本次登录';
      case 'network_error':
        return '服务端与登录提供方通信失败（$code）：请检查服务端出网与 provider 配置';
      case 'provider_error':
        return '登录提供方返回错误（$code）：请稍后重试或联系管理员核对 provider 配置';
      default:
        return '授权失败：$code';
    }
  }

  /// 主动刷新通行令牌（单飞）。
  Future<TierhubClientSession> refreshNow(TierhubEndpoints ep) {
    final running = _refreshing;
    if (running != null) return running;
    final future = _refresh(ep);
    _refreshing = future;
    return future.whenComplete(() {
      _refreshing = null;
    });
  }

  Future<TierhubClientSession> _refresh(TierhubEndpoints ep) async {
    final current = _session;
    final refreshToken = current?.refreshToken ?? '';
    if (refreshToken.trim().isEmpty) {
      _dropSession('缺少刷新令牌');
      throw TierhubApiException('尚未登录或缺少刷新令牌',
          statusCode: 401, code: 'unauthorized');
    }
    try {
      final next = await _tokenRequest(
        ep,
        <String, dynamic>{
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
        },
        keepRefreshToken: refreshToken,
        keepUser: current?.user,
      );
      _log.info(_module, '通行令牌已刷新（${next.debugLabel}）');
      return next;
    } on TierhubApiException catch (e) {
      if (e.statusCode == 401) {
        _dropSession('刷新令牌已失效：${e.message}');
      }
      rethrow;
    }
  }

  /// 保证拿到一个可用的通行令牌；必要时自动刷新。
  Future<TierhubClientSession> ensureAccessToken(
    TierhubEndpoints ep, {
    bool force = false,
  }) async {
    final current = _session;
    if (current == null) {
      throw TierhubApiException('尚未登录 TierHub 账号',
          statusCode: 401, code: 'unauthorized');
    }
    if (!force && current.isFresh(lead: refreshLead)) return current;
    return refreshNow(ep);
  }

  /// 退出登录：吊销当前客户端并清空本地会话。
  Future<void> logout(TierhubEndpoints ep) async {
    try {
      if (isSignedIn) {
        await _send(ep, 'POST', '/client/logout');
      }
    } on TierhubApiException catch (e) {
      _log.warn(_module, '退出登录时服务端返回异常（本地照常清理）：${e.message}');
    } finally {
      _dropSession('用户主动退出');
    }
  }

  // ---------------------------------------------------------------- 账号

  /// `/client/me`：账号信息 + 客户端 + 配额。
  Future<Map<String, dynamic>> me(TierhubEndpoints ep) {
    return _send(ep, 'GET', '/client/me');
  }

  /// `/client/join-params`：入网公共参数（网络名 + 入口节点）。
  Future<TierhubClientJoinParams> joinParams(TierhubEndpoints ep) async {
    final data = await _send(ep, 'GET', '/client/join-params');
    return TierhubClientJoinParams(
      networkName: pickString(data, const ['network_name', 'networkName']),
      peerUris: pickStringList(data, const ['peer_uri', 'peer_uri_list', 'peerUris'])
          .where((String e) => e.trim().isNotEmpty)
          .toList(growable: false),
    );
  }

  // ---------------------------------------------------------------- 凭据

  /// 连接前确保凭据可用：复用 / 换新 / 新签。
  Future<TierhubEnsureResult> ensureCredential(
    TierhubEndpoints ep, {
    String type = 'node',
    String label = '',
    bool allowRelay = false,
    String credentialId = '',
    int? leadSeconds,
    String networkName = '',
    String peerUri = '',
    bool force = false,
  }) async {
    final data = await _send(
      ep,
      'POST',
      '/client/credentials/ensure',
      body: <String, dynamic>{
        'type': type,
        if (label.trim().isNotEmpty) 'label': label.trim(),
        'allow_relay': allowRelay,
        if (credentialId.trim().isNotEmpty) 'credential_id': credentialId.trim(),
        'lead_seconds': (leadSeconds ?? ep.renewLeadSeconds).clamp(60, 86400),
        if (networkName.trim().isNotEmpty) 'network_name': networkName.trim(),
        if (peerUri.trim().isNotEmpty) 'peer_uri': peerUri.trim(),
        // 新建实例需要一份独立密钥：显式申请新签，服务端不支持时忽略该字段。
        if (force) 'force': true,
      },
    );
    return _ensureResult(data);
  }

  /// 撤销一份凭据（按 credentials 表行 id）。
  Future<void> revokeCredential(TierhubEndpoints ep, String rowId) async {
    if (rowId.trim().isEmpty) {
      throw TierhubApiException('凭据缺少行 id，无法撤销');
    }
    await _send(
      ep,
      'POST',
      '/client/credentials/${Uri.encodeComponent(rowId.trim())}/revoke',
    );
  }

  /// 当前用户有效凭据列表（不含密钥）。
  Future<List<TierhubCredential>> listCredentials(TierhubEndpoints ep) async {
    final data = await _send(ep, 'GET', '/client/credentials');
    final items = data['items'];
    if (items is! List) return const <TierhubCredential>[];
    return items
        .whereType<Map>()
        .map((Map e) => _credentialFrom(Map<String, dynamic>.from(e), ''))
        .toList(growable: false);
  }

  // -------------------------------------------------------------- 内部实现

  Future<HttpServer> _bindLoopback() async {
    for (var i = 0; i < 16; i++) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      // 服务端只接受 1024..65535 的 loopback 端口。
      if (server.port >= 1024) return server;
      await server.close(force: true);
    }
    throw TierhubApiException('无法分配本地回调端口（1024-65535）');
  }

  Future<void> _writeResultPage(
    HttpResponse resp, {
    required bool ok,
    required String reason,
  }) async {
    resp.statusCode = HttpStatus.ok;
    resp.headers.contentType = ContentType.html;
    final title = ok ? '授权完成' : '授权失败';
    final detail = ok
        ? '可以关闭此页面，返回 TierClient 继续操作。'
        : '请返回 TierClient 重试。${reason.isEmpty ? '' : '（$reason）'}';
    resp.write(
      '<!doctype html><html><head><meta charset="utf-8"><title>$title</title></head>'
      '<body style="font-family:system-ui;padding:48px;text-align:center">'
      '<h2>$title</h2><p>$detail</p></body></html>',
    );
    await resp.close();
  }

  Future<TierhubClientSession> _tokenRequest(
    TierhubEndpoints ep,
    Map<String, dynamic> body, {
    String keepRefreshToken = '',
    TierhubUser? keepUser,
    String providerSlug = '',
  }) async {
    final data = await _send(ep, 'POST', '/client/token', body: body, auth: false);
    final access = pickString(data, const ['access_token', 'accessToken']);
    if (access.trim().isEmpty) {
      throw TierhubApiException('服务端未返回 access_token');
    }
    final ttlRaw = data['expires_in'] ?? data['expiresIn'];
    final ttl = ttlRaw is num ? ttlRaw.toInt() : 3600;
    final client = data['client'] is Map
        ? Map<String, dynamic>.from(data['client'] as Map)
        : <String, dynamic>{};
    final userRaw = data['user'];
    final user = userRaw is Map
        ? TierhubUser.fromJson(Map<String, dynamic>.from(userRaw))
        : keepUser;
    final refresh = pickString(data, const ['refresh_token', 'refreshToken']);

    final next = TierhubClientSession(
      clientId: pickString(client, const ['id', 'client_id']),
      clientName: pickString(client, const ['name', 'client_name']),
      accessToken: access,
      refreshToken: refresh.trim().isEmpty ? keepRefreshToken : refresh,
      expiresAt: DateTime.now().add(Duration(seconds: ttl)),
      // 刷新时服务端不回传 provider：沿用上一次会话记下的值。
      providerSlug: providerSlug.trim().isEmpty
          ? (_session?.providerSlug ?? '')
          : providerSlug.trim(),
      user: user,
      savedAt: DateTime.now(),
    );
    _session = next;
    onSessionChanged?.call(next);
    return next;
  }

  TierhubEnsureResult _ensureResult(Map<String, dynamic> data) {
    final credRaw = data['credential'] is Map
        ? Map<String, dynamic>.from(data['credential'] as Map)
        : const <String, dynamic>{};
    var secret = pickString(
      data,
      const ['credential_secret', 'credentialSecret', 'secret'],
    );
    if (secret.trim().isEmpty) {
      // 部分服务端把密钥放在 credential 对象内，这里做兼容取出。
      secret = pickString(credRaw, const [
        'credential_secret',
        'credentialSecret',
        'secret',
        'local_private_key',
        'private_key',
      ]);
    }
    final joinCommand = pickString(data, const ['join_command', 'joinCommand']);
    final quota = data['quota'] is Map
        ? Map<String, dynamic>.from(data['quota'] as Map)
        : const <String, dynamic>{};
    return TierhubEnsureResult(
      action: pickString(data, const ['action']),
      credential: _credentialFrom(credRaw, secret, joinCommand: joinCommand),
      secret: secret,
      joinCommand: joinCommand,
      renewAfter: tryParseDate(data['renew_after']),
      quota: quota,
      raw: data,
    );
  }

  TierhubCredential _credentialFrom(
    Map<String, dynamic> raw,
    String secret, {
    String joinCommand = '',
  }) {
    return TierhubCredential(
      rowId: pickString(raw, const ['id', 'row_id', 'cred_row_id']),
      credentialId: pickString(raw, const ['credential_id', 'credentialId']),
      secret: secret,
      issuedAt: tryParseDate(raw['issued_at']) ??
          tryParseDate(raw['created_at']) ??
          DateTime.now(),
      expiresAt: tryParseDate(raw['expiry_at']) ?? tryParseDate(raw['expires_at']),
      type: pickString(raw, const ['type', 'credential_type']),
      label: pickString(raw, const ['label', 'name']),
      joinCommand: joinCommand,
      raw: raw,
    );
  }

  Future<Map<String, dynamic>> _send(
    TierhubEndpoints ep,
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool retryOn401 = true,
  }) async {
    final url = ep.url(path);
    final uri = Uri.tryParse(url);
    if (uri == null) {
      throw TierhubApiException('接口地址非法: $url');
    }
    if (!ep.isServerConfigured) {
      throw TierhubApiException('未配置 TierHub 服务端地址');
    }

    String token = '';
    if (auth) {
      final current = await ensureAccessToken(ep);
      token = current.accessToken;
    }

    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'tierclient',
      if (body != null) 'Content-Type': 'application/json',
      // 服务端 OriginCheckMiddleware 对 `/api/v1/client/` 前缀已豁免，
      // 这里仍填同源 Origin，避免自建网关时被二次校验拦下。
      'Origin': '${uri.scheme}://${uri.authority}',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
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

      if (resp.statusCode == 401 && auth && retryOn401) {
        // 令牌可能已被服务端判定过期或客户端被吊销：强制刷新后重放一次。
        await _tryForcedRefresh(ep);
        return _send(
          ep,
          method,
          path,
          body: body,
          auth: true,
          retryOn401: false,
        );
      }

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

  Future<void> _tryForcedRefresh(TierhubEndpoints ep) async {
    try {
      await ensureAccessToken(ep, force: true);
    } on TierhubApiException catch (e) {
      _log.warn(_module, '401 后强制刷新失败：${e.message}');
    }
  }

  void _dropSession(String reason) {
    if (_session == null) return;
    _log.info(_module, '客户端会话已清除（$reason）');
    _session = null;
    onSessionChanged?.call(null);
  }
}
