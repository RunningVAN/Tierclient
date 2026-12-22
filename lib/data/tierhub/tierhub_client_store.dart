import 'dart:convert';
import 'dart:io';

import 'package:astral/data/services/platform_path_service.dart';
import 'package:astral/data/tierhub/tierhub_client_models.dart';

/// 客户端通行令牌的本地持久化（`<配置目录>/tierhub/client_session.json`）。
///
/// 与 [TierhubStore]（Web Cookie 会话）分开落盘，避免两套会话互相覆盖。
///
/// 注意：服务端每次刷新都会轮换 refresh_token，旧令牌一旦被再次使用就会
/// 触发整套客户端吊销，所以这里采用「写临时文件 + rename」的原子写入，
/// 防止进程在写一半时被杀导致令牌丢失。
class TierhubClientStore {
  TierhubClientStore(this._paths);

  final PlatformPathService _paths;

  static const String _fileName = 'client_session.json';

  Future<File> file() async {
    final dir = await _paths.configDir(subDir: 'tierhub');
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<TierhubClientSession?> load() async {
    try {
      final f = await file();
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      if (text.trim().isEmpty) return null;
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      return TierhubClientSession.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // 落盘内容损坏时静默忽略，视为未登录，重新授权即可。
      return null;
    }
  }

  Future<void> save(TierhubClientSession session) async {
    final f = await file();
    final tmp = File('${f.path}.tmp');
    await f.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode(session.toJson()), flush: true);
    if (await f.exists()) {
      await f.delete();
    }
    await tmp.rename(f.path);
  }

  Future<void> clear() async {
    final f = await file();
    if (await f.exists()) {
      await f.delete();
    }
  }
}
