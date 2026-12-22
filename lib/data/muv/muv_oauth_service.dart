import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:astral/data/muv/muv_models.dart';
import 'package:astral/data/services/log_service.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// MUA Union OAuth2 授权码流程（桌面端走 loopback 回调 + PKCE S256）。
///
/// 之所以不用 WebView：一是桌面端 WebView 登录态与系统浏览器隔离，用户每次都要
/// 重新输密码；二是很多 Union 实现会对内嵌浏览器做 UA 限制。loopback + 系统浏览器
/// 是 RFC 8252 推荐的桌面原生客户端做法。
class MuvOAuthService {
  MuvOAuthService(this._log);

  final LogService _log;

  static const String _module = 'MuvOAuth';
  static const String _callbackPath = '/muv/callback';

  /// 打开系统浏览器完成登录，返回带令牌的账号。
  Future<MuvAccount> login(
    MuvEndpoints ep, {
    void Function(String status)? onStatus,
  }) async {
    if (!ep.isOAuthConfigured) {
      throw MuvApiException('MUA Union OAuth 未配置：请先在设置中填写授权/令牌端点与 client_id');
    }

    final verifier = _randomUrlSafe(48);
    final challenge = _s256Challenge(verifier);
    final state = _randomUrlSafe(18);

    HttpServer? server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, ep.callbackPort);
    } on SocketException catch (e) {
      throw MuvApiException('无法监听本地回调端口：$e');
    }

    final port = server.port;
    final redirectUri = 'http://127.0.0.1:$port$_callbackPath';

    try {
      final authorizeUri = _buildAuthorizeUri(
        ep: ep,
        redirectUri: redirectUri,
        state: state,
        challenge: challenge,
      );

      onStatus?.call('正在打开浏览器…');
      _log.info(_module, '发起 OAuth 授权: $authorizeUri');

      final opened = await launchUrl(authorizeUri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw MuvApiException('无法打开系统浏览器，请检查默认浏览器设置');
      }

      onStatus?.call('等待浏览器授权…');
      final code = await _waitForCode(
        server: server,
        state: state,
        timeoutSeconds: ep.handshakeTimeoutSeconds,
      );

      onStatus?.call('正在换取访问令牌…');
      return await _exchangeCode(
        ep: ep,
        code: code,
        redirectUri: redirectUri,
        verifier: verifier,
      );
    } finally {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }

  /// 用 refresh_token 续期。
  Future<MuvAccount> refresh(MuvEndpoints ep, MuvAccount account) async {
    if (!account.hasRefreshToken) {
      throw MuvApiException('没有 refresh_token，需要重新登录');
    }
    final form = <String, String>{
      'grant_type': 'refresh_token',
      'refresh_token': account.refreshToken,
      'client_id': ep.oauthClientId,
    };
    if (ep.oauthClientSecret.isNotEmpty) {
      form['client_secret'] = ep.oauthClientSecret;
    }
    final json = await _postForm(ep.oauthTokenUrl, form, action: '刷新令牌');
    final token = _readTokenPayload(json, fallbackRefresh: account.refreshToken);
    _log.info(_module, '访问令牌已刷新');
    return account.copyWith(
      accessToken: token.accessToken,
      refreshToken: token.refreshToken,
      accessTokenExpiresAt: token.expiresAt,
    );
  }

  /// 尽力撤销令牌（服务端不支持时静默忽略）。
  Future<void> revoke(MuvEndpoints ep, MuvAccount account) async {
    if (ep.oauthRevokeUrl.isEmpty) return;
    try {
      await _postForm(
        ep.oauthRevokeUrl,
        <String, String>{
          'token': account.refreshToken.isNotEmpty
              ? account.refreshToken
              : account.accessToken,
          'client_id': ep.oauthClientId,
        },
        action: '撤销令牌',
      );
    } catch (e) {
      _log.warn(_module, '撤销令牌失败（已忽略）: $e');
    }
  }

  /// 拉取用户信息（可选，失败不影响登录）。
  Future<Map<String, dynamic>> fetchProfile(
    MuvEndpoints ep,
    String accessToken,
  ) async {
    if (ep.oauthUserinfoUrl.isEmpty) return const <String, dynamic>{};
    try {
      final resp = await http.get(
        Uri.parse(ep.oauthUserinfoUrl),
        headers: <String, String>{
          'Accept': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
      ).timeout(const Duration(seconds: 20));
      if (resp.statusCode >= 400) {
        _log.warn(_module, '用户信息接口返回 ${resp.statusCode}');
        return const <String, dynamic>{};
      }
      return muvDecodeMap(_decodeBody(resp));
    } catch (e) {
      _log.warn(_module, '获取用户信息失败: $e');
      return const <String, dynamic>{};
    }
  }

  // ---------------------------------------------------------------- 内部实现

  Uri _buildAuthorizeUri({
    required MuvEndpoints ep,
    required String redirectUri,
    required String state,
    required String challenge,
  }) {
    final base = Uri.parse(ep.oauthAuthorizeUrl);
    final params = <String, String>{
      ...base.queryParameters,
      'response_type': 'code',
      'client_id': ep.oauthClientId,
      'redirect_uri': redirectUri,
      'state': state,
      ...ep.oauthExtraAuthorizeParams,
    };
    if (ep.oauthScopes.isNotEmpty) {
      params['scope'] = ep.oauthScopes.join(' ');
    }
    if (ep.oauthUsePkce) {
      params['code_challenge'] = challenge;
      params['code_challenge_method'] = 'S256';
    }
    return base.replace(queryParameters: params);
  }

  Future<String> _waitForCode({
    required HttpServer server,
    required String state,
    required int timeoutSeconds,
  }) {
    final completer = Completer<String>();
    Timer? timer;
    StreamSubscription<HttpRequest>? sub;

    timer = Timer(Duration(seconds: timeoutSeconds), () {
      if (!completer.isCompleted) {
        completer.completeError(MuvApiException('登录超时：未在浏览器完成授权'));
      }
    });

    sub = server.listen((request) async {
      final path = request.uri.path;
      if (path != _callbackPath) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('Not Found');
        await request.response.close();
        return;
      }
      final q = request.uri.queryParameters;
      final error = q['error'];
      final errorDesc = q['error_description'] ?? '';
      final code = q['code'] ?? '';
      final gotState = q['state'] ?? '';

      final ok = error == null && code.isNotEmpty;
      await _writeCallbackPage(request, ok: ok, detail: error ?? errorDesc);

      if (completer.isCompleted) return;
      if (error != null) {
        completer.completeError(
          MuvApiException('授权被拒绝：$error${errorDesc.isEmpty ? '' : '（$errorDesc）'}'),
        );
        return;
      }
      if (code.isEmpty) {
        completer.completeError(MuvApiException('回调里没有 code 参数'));
        return;
      }
      if (state.isNotEmpty && gotState.isNotEmpty && gotState != state) {
        completer.completeError(MuvApiException('state 校验失败，已中止登录'));
        return;
      }
      completer.complete(code);
    }, onError: (Object e) {
      if (!completer.isCompleted) {
        completer.completeError(MuvApiException('本地回调服务异常：$e'));
      }
    });

    return completer.future.whenComplete(() async {
      timer?.cancel();
      await sub?.cancel();
    });
  }

  Future<void> _writeCallbackPage(
    HttpRequest request, {
    required bool ok,
    required String detail,
  }) async {
    final title = ok ? '登录成功' : '登录失败';
    final hint = ok
        ? '授权已完成，可以关闭本页并返回 MUV 客户端。'
        : '授权未完成：${detail.isEmpty ? '未知原因' : detail}';
    final color = ok ? '#2E7D32' : '#C62828';
    final html = '''
<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title</title>
<style>
 body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;
      font-family:system-ui,-apple-system,"Segoe UI",sans-serif;background:#0f1115;color:#e8eaed}
 .card{padding:40px 48px;border-radius:18px;background:#171a21;box-shadow:0 12px 40px rgba(0,0,0,.45);text-align:center}
 h1{font-size:22px;margin:0 0 12px;color:$color}
 p{margin:0;font-size:14px;color:#9aa0a6;line-height:1.6}
</style></head>
<body><div class="card"><h1>$title</h1><p>$hint</p></div></body></html>
''';
    request.response.headers.contentType = ContentType.html;
    request.response.write(html);
    await request.response.close();
  }

  Future<MuvAccount> _exchangeCode({
    required MuvEndpoints ep,
    required String code,
    required String redirectUri,
    required String verifier,
  }) async {
    final form = <String, String>{
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': ep.oauthClientId,
    };
    if (ep.oauthUsePkce) form['code_verifier'] = verifier;
    if (ep.oauthClientSecret.isNotEmpty) {
      form['client_secret'] = ep.oauthClientSecret;
    }
    final json = await _postForm(ep.oauthTokenUrl, form, action: '换取令牌');
    final token = _readTokenPayload(json, fallbackRefresh: '');
    final profile = await fetchProfile(ep, token.accessToken);

    final subject = _firstNonEmpty(<String>[
      muvPickString(profile, const <String>['sub', 'user_id', 'userId', 'id', 'uuid']),
      muvPickString(json, const <String>['sub', 'user_id', 'userId']),
    ]);

    return MuvAccount(
      subject: subject.isEmpty ? 'mua-union-user' : subject,
      displayName: muvPickString(
        profile,
        const <String>['nickname', 'name', 'display_name', 'displayName', 'username'],
      ),
      avatarUrl: muvPickString(
        profile,
        const <String>['avatar', 'avatar_url', 'avatarUrl', 'picture', 'headimg'],
      ),
      email: muvPickString(profile, const <String>['email', 'mail']),
      accessToken: token.accessToken,
      refreshToken: token.refreshToken,
      accessTokenExpiresAt: token.expiresAt,
      raw: profile,
    );
  }

  ({String accessToken, String refreshToken, DateTime? expiresAt})
      _readTokenPayload(Map<String, dynamic> json, {required String fallbackRefresh}) {
    final accessToken = muvPickString(
      json,
      const <String>['access_token', 'accessToken', 'token'],
    );
    if (accessToken.isEmpty) {
      throw MuvApiException('令牌响应里没有 access_token');
    }
    final refreshToken = _firstNonEmpty(<String>[
      muvPickString(json, const <String>['refresh_token', 'refreshToken']),
      fallbackRefresh,
    ]);
    final expiresIn = muvPickInt(json, const <String>['expires_in', 'expiresIn']);
    return (
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresIn == null || expiresIn <= 0
          ? null
          : DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<Map<String, dynamic>> _postForm(
    String url,
    Map<String, String> form, {
    required String action,
  }) async {
    if (url.isEmpty) {
      throw MuvApiException('$action 失败：端点地址为空');
    }
    http.Response resp;
    try {
      resp = await http
          .post(
            Uri.parse(url),
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: form,
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw MuvApiException('$action 失败：网络错误（$e）');
    }
    final body = _decodeBody(resp);
    if (resp.statusCode >= 400) {
      final json = muvDecodeMap(body);
      final msg = _firstNonEmpty(<String>[
        muvPickString(json, const <String>['error_description', 'message', 'error', 'detail']),
        body,
      ]);
      throw MuvApiException(
        '$action 失败：${msg.isEmpty ? '服务端返回空响应' : msg}',
        statusCode: resp.statusCode,
        body: body,
      );
    }
    return muvDecodeMap(body);
  }

  String _decodeBody(http.Response resp) {
    try {
      return utf8.decode(resp.bodyBytes);
    } catch (_) {
      return resp.body;
    }
  }

  static String _firstNonEmpty(List<String> values) {
    for (final v in values) {
      if (v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  static String _randomUrlSafe(int bytes) {
    final rnd = Random.secure();
    final buf = List<int>.generate(bytes, (_) => rnd.nextInt(256));
    return base64Url.encode(buf).replaceAll('=', '');
  }

  static String _s256Challenge(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }
}
