import 'dart:convert';
import 'dart:io';

import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:astral/data/muv/muv_models.dart';
import 'package:astral/data/services/platform_path_service.dart';

/// 落盘的一份 MUV 会话：端点参数 + （可选）MUA Union 账号令牌 +
/// （可选）用户手动导入的凭据。
///
/// 注意：由凭据服务**自动签发**的 EasyTier 凭据不落盘，只在进程内存里存在，
/// 每次启动或每次连接都重新申请，避免密钥被复制后长期有效；
/// 只有用户明确选择「保存在本机」的手动导入凭据才会写进 session.json。
class MuvPersistedSession {
  MuvPersistedSession({
    required this.endpoints,
    this.account,
    this.manualCredential,
  });

  final MuvEndpoints endpoints;
  final MuvAccount? account;
  final MuvCredential? manualCredential;

  bool get hasAccount => account != null;

  bool get hasManualCredential => manualCredential != null;
}

/// MUV 会话持久化。
///
/// 文件位置：`<配置目录>/muv/session.json`
/// - Windows：`%ProgramData%\nextAstral\muv\session.json`
/// - 其它平台：应用支持目录下的 `muv/session.json`
///
/// 令牌为明文 JSON（与 Astral 其它本地配置一致）。若后续要做多用户共用机器
/// 的加固，把 [readRaw] / [writeRaw] 换成系统钥匙串（Windows Credential Manager、
/// macOS Keychain）即可，其它代码不需要改。
class MuvSessionStore {
  MuvSessionStore(this._paths);

  final PlatformPathService _paths;

  static const String _fileName = 'session.json';

  /// session.json 里手动导入凭据的键名。
  static const String _manualCredentialKey = 'manualCredential';

  Future<File> sessionFile() async {
    final dir = await _paths.configDir(subDir: 'muv');
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<MuvPersistedSession> load() async {
    final defaults = MuvEndpoints.defaults();
    try {
      final text = await readRaw();
      if (text.trim().isEmpty) {
        return MuvPersistedSession(endpoints: defaults);
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        return MuvPersistedSession(endpoints: defaults);
      }
      final map = Map<String, dynamic>.from(decoded);
      final epRaw = map['endpoints'];
      final endpoints = epRaw is Map
          ? MuvEndpoints.fromJson(Map<String, dynamic>.from(epRaw))
          : defaults;
      final accRaw = map['account'];
      MuvAccount? account;
      if (accRaw is Map) {
        final acc = MuvAccount.fromJson(Map<String, dynamic>.from(accRaw));
        if (acc.subject.isNotEmpty && acc.accessToken.isNotEmpty) {
          account = acc;
        }
      }
      final manualRaw = map[_manualCredentialKey];
      MuvCredential? manual;
      if (manualRaw is Map) {
        final cred = MuvCredential.fromJson(
          Map<String, dynamic>.from(manualRaw),
        );
        if (cred.secret.isNotEmpty) manual = cred;
      }
      return MuvPersistedSession(
        endpoints: endpoints,
        account: account,
        manualCredential: manual,
      );
    } catch (_) {
      // 文件损坏不应该拦住客户端启动，退回默认配置即可。
      return MuvPersistedSession(endpoints: defaults);
    }
  }

  Future<String> readRaw() async {
    final file = await sessionFile();
    if (!await file.exists()) return '';
    return file.readAsString();
  }

  Future<void> writeRaw(String text) async {
    final file = await sessionFile();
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
    required MuvEndpoints endpoints,
    MuvAccount? account,
    bool keepManualCredential = true,
  }) async {
    // 手动导入的凭据独立于端点/账号，重存端点或登录态时要原样保留。
    MuvCredential? manual;
    if (keepManualCredential) {
      manual = await loadManualCredential();
    }
    final payload = <String, dynamic>{
      'version': 1,
      'endpoints': endpoints.toJson(),
      'account': account?.toJson(),
      if (manual != null) _manualCredentialKey: manual.toJson(),
      'savedAt': DateTime.now().toIso8601String(),
    };
    await writeRaw(const JsonEncoder.withIndent('  ').convert(payload));
  }

  Future<void> clearAccount() async {
    final current = await load();
    await save(endpoints: current.endpoints);
  }

  /// 读取保存在本机的手动导入凭据（没有则返回 null）。
  Future<MuvCredential?> loadManualCredential() async {
    try {
      final text = await readRaw();
      if (text.trim().isEmpty) return null;
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      final raw = decoded[_manualCredentialKey];
      if (raw is! Map) return null;
      final cred = MuvCredential.fromJson(Map<String, dynamic>.from(raw));
      return cred.secret.isEmpty ? null : cred;
    } catch (_) {
      return null;
    }
  }

  /// 写入或清除（传 null）手动导入凭据，其余字段保持不变。
  Future<void> saveManualCredential(MuvCredential? credential) async {
    final file = await sessionFile();
    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(await file.readAsString());
      payload = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{'version': 1};
    } catch (_) {
      payload = <String, dynamic>{'version': 1};
    }
    if (credential == null) {
      payload.remove(_manualCredentialKey);
    } else {
      payload[_manualCredentialKey] = credential.toJson();
    }
    payload['savedAt'] = DateTime.now().toIso8601String();
    await writeRaw(const JsonEncoder.withIndent('  ').convert(payload));
  }
}
