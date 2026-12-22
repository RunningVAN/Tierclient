import 'dart:convert';
import 'dart:io';

import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:astral/data/muv/muv_models.dart';
import 'package:astral/data/services/log_service.dart';
import 'package:http/http.dart' as http;

/// 与 easytier-cred-manager 一类的密钥管理服务对接：用 Union 登录态换一把
/// 一次性 EasyTier 凭据（密钥只存在于本进程内存，签发后立即用于连接）。
///
/// 服务端字段命名存在多种习惯，这里用容错解析覆盖常见形态，避免服务端改字段名
/// 就要改客户端。
class MuvCredentialService {
  MuvCredentialService(this._log);

  final LogService _log;

  static const String _module = 'MuvCredential';

  /// 申请一把新密钥。
  ///
  /// 每次调用都会在服务端新建一条凭据记录（有效期从此刻重新计算），
  /// 这也是「每次启动客户端都重新获取密钥以重置有效期」的实现基础。
  Future<MuvCredential> issue({
    required MuvEndpoints ep,
    required MuvAccount account,
    String? deviceLabel,
  }) async {
    if (!ep.isCredentialConfigured) {
      throw MuvApiException('凭据服务未配置：请先在设置中填写凭据服务地址');
    }
    if (account.accessToken.isEmpty) {
      throw MuvApiException('登录态无效，请重新登录 MUA Union 账号');
    }

    final url = ep.issueUrl;
    final payload = <String, dynamic>{
      'label': '${ep.credentialLabelPrefix}-${_safeHostname()}',
      'name': deviceLabel ?? '${ep.credentialLabelPrefix}-${_safeHostname()}',
      'ttl_seconds': ep.requestedTtlSeconds,
      'network': ep.networkName,
      'network_name': ep.networkName,
      'client': 'muv-desktop',
      'client_version': '2.0.0',
      'platform': Platform.operatingSystem,
      'hostname': _safeHostname(),
    };

    _log.info(_module, '申请凭据: POST $url');
    http.Response resp;
    try {
      resp = await http
          .post(
            Uri.parse(url),
            headers: <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': '${ep.credentialAuthScheme} ${account.accessToken}',
              ...ep.credentialExtraHeaders,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw MuvApiException('申请凭据失败：网络错误（$e）');
    }

    final body = _decodeBody(resp);
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw MuvApiException(
        '凭据服务拒绝了当前登录态（HTTP ${resp.statusCode}），请重新登录',
        statusCode: resp.statusCode,
        body: body,
      );
    }
    if (resp.statusCode >= 400) {
      final json = muvDecodeMap(body);
      final msg = _firstNonEmpty(<String>[
        muvPickString(json, const <String>['message', 'error', 'detail', 'error_description']),
        _snippet(body),
      ]);
      throw MuvApiException(
        '申请凭据失败：${msg.isEmpty ? '服务端返回空响应' : msg}',
        statusCode: resp.statusCode,
        body: body,
      );
    }

    final json = muvDecodeMap(body);
    if (json.isEmpty) {
      throw MuvApiException('申请凭据失败：响应不是合法 JSON', body: _snippet(body));
    }

    final secret = muvPickString(json, const <String>[
      'credential_secret',
      'credentialSecret',
      'secret',
      'credential',
      'key',
      'private_key',
      'privateKey',
      'password',
      'psk',
      'token',
    ]);
    if (secret.isEmpty) {
      throw MuvApiException(
        '申请凭据失败：响应里找不到密钥字段（期望 credential_secret / secret）',
        body: _snippet(body),
      );
    }

    final credential = MuvCredential(
      id: muvPickString(json, const <String>[
        'credential_id',
        'credentialId',
        'id',
        'cred_id',
        'name',
      ]),
      secret: secret,
      issuedAt: DateTime.now(),
      expiresAt: _parseExpiry(json, ep.requestedTtlSeconds),
      peerUris: muvPickStringList(json, const <String>[
        'peer_uris',
        'peers',
        'peer_uri',
        'servers',
        'entry_nodes',
      ]),
      joinCommand: muvPickString(json, const <String>['join_command', 'command']),
      raw: json,
    );

    _log.info(
      _module,
      '凭据已签发 id=${credential.id.isEmpty ? '(无)' : credential.id} '
          '到期=${credential.expiresAt?.toIso8601String() ?? '未提供'}',
    );
    return credential;
  }

  /// 撤销凭据（退出客户端时可选）。
  Future<void> revoke({
    required MuvEndpoints ep,
    required MuvAccount account,
    required MuvCredential credential,
  }) async {
    if (ep.credentialRevokePath.isEmpty || credential.id.isEmpty) return;
    try {
      final resp = await http
          .post(
            Uri.parse(ep.revokeUrl),
            headers: <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': '${ep.credentialAuthScheme} ${account.accessToken}',
              ...ep.credentialExtraHeaders,
            },
            body: jsonEncode(<String, dynamic>{
              'credential_id': credential.id,
              'id': credential.id,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode >= 400) {
        _log.warn(_module, '撤销凭据返回 ${resp.statusCode}');
      } else {
        _log.info(_module, '凭据已撤销: ${credential.id}');
      }
    } catch (e) {
      _log.warn(_module, '撤销凭据失败（已忽略）: $e');
    }
  }

  // ---------------------------------------------------------------- 内部实现

  DateTime? _parseExpiry(Map<String, dynamic> json, int fallbackTtlSeconds) {
    // 1) ISO 字符串
    final isoText = muvPickString(json, const <String>[
      'expires_at',
      'expire_at',
      'expiresAt',
      'expiry_time',
      'expiry',
      'valid_until',
    ]);
    if (isoText.isNotEmpty) {
      final parsed = DateTime.tryParse(isoText);
      if (parsed != null) return parsed.toLocal();
      // 纯数字字符串当作 unix 秒
      final unix = int.tryParse(isoText);
      if (unix != null && unix > 0) {
        return DateTime.fromMillisecondsSinceEpoch(
          unix > 100000000000 ? unix : unix * 1000,
        );
      }
    }

    // 2) unix 秒 / 毫秒
    final unix = muvPickInt(json, const <String>[
      'expires_at',
      'expiry_unix',
      'expire_at',
      'exp',
      'expiresAt',
    ]);
    if (unix != null && unix > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        unix > 100000000000 ? unix : unix * 1000,
      );
    }

    // 3) expires_in 相对秒
    final expiresIn = muvPickInt(json, const <String>['expires_in', 'ttl', 'ttl_seconds']);
    if (expiresIn != null && expiresIn > 0) {
      return DateTime.now().add(Duration(seconds: expiresIn));
    }

    // 4) 兜底：按请求的 TTL 估算
    if (fallbackTtlSeconds > 0) {
      return DateTime.now().add(Duration(seconds: fallbackTtlSeconds));
    }
    return null;
  }

  String _decodeBody(http.Response resp) {
    try {
      return utf8.decode(resp.bodyBytes);
    } catch (_) {
      return resp.body;
    }
  }

  static String _snippet(String body) {
    final t = body.trim();
    if (t.length <= 200) return t;
    return '${t.substring(0, 200)}…';
  }

  static String _firstNonEmpty(List<String> values) {
    for (final v in values) {
      if (v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  static String _safeHostname() {
    try {
      final h = Platform.localHostname.trim();
      return h.isEmpty ? 'device' : h;
    } catch (_) {
      return 'device';
    }
  }
}
