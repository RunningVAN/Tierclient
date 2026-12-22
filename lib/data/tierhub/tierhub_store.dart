import 'dart:convert';
import 'dart:io';

import 'package:astral/data/services/platform_path_service.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';

/// 落盘的一份 TierClient 配置。
///
/// 文件位置：`<配置目录>/tierhub/session.json`
/// - Windows：`%ProgramData%\TierClient\tierhub\session.json`
///   （TierClient 独占目录，与原生 Astral 的 `nextAstral` 完全分开）
/// - 其它平台：应用支持目录下的 `tierhub/session.json`
///
/// 落盘内容：
/// - 默认网络配置（含用户手动填写的网络凭据）；
/// - TierHub 登录会话（Cookie + CSRF + 账号展示信息）。
///
/// **不落盘**：TierHub 自动签发的 `credential_secret`，它只存在于内存，
/// 每次启动重新申请，避免密钥被复制后长期有效。
class TierhubPersistedConfig {
  TierhubPersistedConfig({
    required this.endpoints,
    this.session,
  });

  final TierhubEndpoints endpoints;
  final TierhubSession? session;

  bool get hasSession =>
      session != null && session!.sessionCookie.trim().isNotEmpty;
}

class TierhubStore {
  TierhubStore(this._paths);

  final PlatformPathService _paths;

  static const String _fileName = 'session.json';

  Future<File> configFile() async {
    final dir = await _paths.configDir(subDir: 'tierhub');
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<TierhubPersistedConfig> load() async {
    try {
      final text = await readRaw();
      if (text.trim().isEmpty) {
        return TierhubPersistedConfig(endpoints: TierhubEndpoints.defaults());
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        return TierhubPersistedConfig(endpoints: TierhubEndpoints.defaults());
      }
      final map = Map<String, dynamic>.from(decoded);
      final epRaw = map['endpoints'];
      final endpoints = epRaw is Map
          ? TierhubEndpoints.fromJson(Map<String, dynamic>.from(epRaw))
          : TierhubEndpoints.defaults();
      TierhubSession? session;
      final sRaw = map['session'];
      if (sRaw is Map) {
        final parsed =
            TierhubSession.fromJson(Map<String, dynamic>.from(sRaw));
        if (parsed.sessionCookie.trim().isNotEmpty) session = parsed;
      }
      return TierhubPersistedConfig(endpoints: endpoints, session: session);
    } catch (_) {
      // 配置损坏不应阻止客户端启动。
      return TierhubPersistedConfig(endpoints: TierhubEndpoints.defaults());
    }
  }

  Future<String> readRaw() async {
    final file = await configFile();
    if (!await file.exists()) return '';
    return file.readAsString();
  }

  Future<void> writeRaw(String text) async {
    final file = await configFile();
    final dir = file.parent;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    // 先写临时文件再 rename，避免进程被杀时留下半截 JSON。
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  Future<void> save({
    required TierhubEndpoints endpoints,
    TierhubSession? session,
  }) async {
    final payload = <String, dynamic>{
      'version': 1,
      'endpoints': endpoints.toJson(),
      'session': session?.toJson(),
      'savedAt': DateTime.now().toIso8601String(),
    };
    await writeRaw(const JsonEncoder.withIndent('  ').convert(payload));
  }

  /// 只清账号，保留默认网络配置（含手动填写的凭据）。
  Future<void> clearSession() async {
    final current = await load();
    await save(endpoints: current.endpoints);
  }
}
