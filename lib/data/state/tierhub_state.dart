import 'dart:async';
import 'dart:io';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:astral/data/tierhub/tierhub_store.dart';
import 'package:signals/signals.dart';

/// TierHub 账户编排层。
///
/// 只做一件事：**账户 → 凭据**。持有登录态、签发凭据、必要时续期。
/// 入网不由本层负责：凭据会被写成普通实例文件，由实例页的原生实例启停，
/// 全客户端只有一条入网路径，不存在第二套连接流程。
class TierhubState {
  TierhubState({
    required TierhubApi api,
    required TierhubStore store,
    required LogService log,
  })  : _api = api,
        _store = store,
        _log = log;

  final TierhubApi _api;
  final TierhubStore _store;
  final LogService _log;

  static const String _module = 'TierClient';

  /// 默认网络配置（可在界面里改并落盘）。
  final endpoints = signal<TierhubEndpoints>(TierhubEndpoints.defaults());

  /// 当前 TierHub 账号。
  final user = signal<TierhubUser?>(null);

  /// 当前登录会话（Cookie + CSRF）。
  final session = signal<TierhubSession?>(null);

  /// 本会话使用的凭据（自动签发仅在内存；手动填写来自配置）。
  final credential = signal<TierhubCredential?>(null);

  /// 连接阶段。
  final phase = signal(TierhubPhase.idle);

  /// 细粒度状态文案。
  final statusText = signal<String>('');

  /// 最近一次失败说明。
  final lastError = signal<String?>(null);

  /// 事件流（新的在前，最多 200 条）。
  final events = signal<List<TierhubEvent>>(const <TierhubEvent>[]);

  /// 服务端下发的网络名 / 入口节点缓存。
  final serverNetworkName = signal<String>('');
  final serverPeerUris = signal<List<String>>(const <String>[]);

  Timer? _ticker;
  bool _booted = false;

  bool get isSignedIn => session.value != null && user.value != null;

  bool get isBusy => phase.value.busy;

  TierhubEndpoints get ep => endpoints.value;

  /// 手动配置的网络凭据（配置里填了才算存在）。
  TierhubCredential? get manualCredential {
    final e = ep;
    if (!e.hasManualCredential) return null;
    return TierhubCredential(
      rowId: '',
      credentialId: 'manual',
      secret: e.manualSecret.trim(),
      issuedAt: DateTime.now(),
      source: TierhubCredentialSource.manual,
      type: 'manual',
      label: '手动凭据',
      networkName: e.effectiveManualNetworkName,
      peerUris: e.effectiveManualPeerUris,
    );
  }

  bool get hasManualCredential => ep.hasManualCredential;

  /// 自动签发的凭据是否仍可用。
  bool get hasUsableAutoCredential {
    final cred = credential.value;
    return cred != null && !cred.isManual && !cred.isExpired;
  }

  // ------------------------------------------------------------------ 生命周期

  /// 启动时调用（幂等）。
  Future<void> bootstrap() async {
    if (_booted) return;
    _booted = true;

    final loaded = await _store.load();
    endpoints.value = loaded.endpoints;
    final saved = loaded.session;
    if (saved != null) {
      _api.restoreCookie(saved.sessionCookie);
      session.value = saved;
      user.value = saved.user;
      _logEvent('已恢复登录：${saved.user.label}');
      // 后台校验会话是否还有效（不影响启动）。
      unawaited(_refreshProfileQuietly());
    } else {
      _logEvent('未登录 TierHub');
    }

    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      final cred = credential.value;
      if (cred == null) return;
      // 触发 UI 重算剩余有效期。
      events.value = List<TierhubEvent>.of(events.value);
      if (cred.isExpired && !cred.isManual) {
        _logEvent('凭据已到期，请重新连接', isError: true);
      }
    });

    // 启动时不再自动入网：入网只有一条路径——实例页里的实例文件。
    // 账户层只恢复登录态，凭据在「添加账户实例」时按需签发。
  }

  // ------------------------------------------------------------------ 登录

  /// 用户名密码登录 TierHub。
  Future<bool> signIn(String username, String password) async {
    if (isBusy) return false;
    final name = username.trim();
    if (name.isEmpty || password.isEmpty) {
      lastError.value = '账号与密码不能为空';
      return false;
    }
    lastError.value = null;
    phase.value = TierhubPhase.signingIn;
    statusText.value = '正在登录 TierHub…';
    try {
      final s = await _api.login(ep, username: name, password: password);
      session.value = s;
      user.value = s.user;
      await _store.save(endpoints: ep, session: s);
      _log.info(_module, '登录成功: ${s.user.label}');
      _logEvent('登录成功：${s.user.label}');
      phase.value = TierhubPhase.idle;
      statusText.value = '';
      unawaited(_loadJoinParamsQuietly());
      return true;
    } catch (e) {
      lastError.value = '$e';
      phase.value = TierhubPhase.failed;
      statusText.value = '';
      _log.warn(_module, '登录失败: $e');
      _logEvent('登录失败：$e', isError: true);
      return false;
    }
  }

  /// 注册 TierHub 账号并直接登录。
  Future<bool> signUp(
    String username,
    String password, {
    String displayName = '',
  }) async {
    if (isBusy) return false;
    final name = username.trim();
    if (name.isEmpty || password.isEmpty) {
      lastError.value = '账号与密码不能为空';
      return false;
    }
    lastError.value = null;
    phase.value = TierhubPhase.signingIn;
    statusText.value = '正在注册…';
    try {
      final s = await _api.register(
        ep,
        username: name,
        password: password,
        displayName: displayName,
      );
      session.value = s;
      user.value = s.user;
      await _store.save(endpoints: ep, session: s);
      _log.info(_module, '注册成功: ${s.user.label}');
      _logEvent('注册成功：${s.user.label}');
      phase.value = TierhubPhase.idle;
      statusText.value = '';
      unawaited(_loadJoinParamsQuietly());
      return true;
    } catch (e) {
      lastError.value = '$e';
      phase.value = TierhubPhase.failed;
      statusText.value = '';
      _log.warn(_module, '注册失败: $e');
      _logEvent('注册失败：$e', isError: true);
      return false;
    }
  }

  /// 退出登录：断开 → 撤销自动签发的凭据 → 清本地会话。
  ///
  /// 手动填写的网络凭据不受影响，退出后仍可用它连接自有网络。
  Future<void> signOut() async {
    if (isBusy) return;
    final s = session.value;
    final cred = credential.value;
    final auto = cred != null && !cred.isManual ? cred : null;

    if (auto != null) {
      credential.value = null;
      if (ep.revokeOnExit) {
        unawaited(_revokeQuietly(auto));
      }
    }

    if (s != null) {
      try {
        await _api.logout(ep, s.csrfToken);
      } catch (e) {
        _log.warn(_module, '注销会话失败: $e');
      }
    }
    _api.clearCookie();
    session.value = null;
    user.value = null;
    await _store.clearSession();
    phase.value = TierhubPhase.idle;
    lastError.value = null;
    _logEvent('已退出登录');
  }

  /// 重新拉取账号信息。
  Future<void> refreshProfile() => _refreshProfileQuietly(verbose: true);

  Future<void> _refreshProfileQuietly({bool verbose = false}) async {
    final s = session.value;
    if (s == null) return;
    try {
      final u = await _api.me(ep);
      user.value = u;
      if (u.id.isNotEmpty || u.username.isNotEmpty) {
        session.value = s.copyWith(user: u);
        await _store.save(endpoints: ep, session: session.value);
      }
      if (verbose) _logEvent('账号信息已刷新：${u.label}');
    } on TierhubApiException catch (e) {
      if (e.isUnauthorized) {
        _log.warn(_module, '登录态已失效');
        _logEvent('登录态已失效，请重新登录', isError: true);
        _api.clearCookie();
        session.value = null;
        user.value = null;
        await _store.clearSession();
      } else if (verbose) {
        _logEvent('刷新账号失败：$e', isError: true);
      }
    } catch (e) {
      if (verbose) _logEvent('刷新账号失败：$e', isError: true);
    }
  }

  Future<void> _loadJoinParamsQuietly() async {
    if (!isSignedIn) return;
    try {
      final params = await _api.joinParams(ep);
      if (params.networkName.isNotEmpty) {
        serverNetworkName.value = params.networkName;
      }
      if (params.peerUris.isNotEmpty) {
        serverPeerUris.value = params.peerUris;
      }
      if (params.networkName.isNotEmpty || params.peerUris.isNotEmpty) {
        _logEvent(
          '服务端参数：网络 ${params.networkName.isEmpty ? "未提供" : params.networkName}'
          '，入口 ${params.peerUris.isEmpty ? "未提供" : params.peerUris.join(",")}',
        );
      }
    } catch (e) {
      _log.warn(_module, '获取入网参数失败: $e');
    }
  }

  // ------------------------------------------------------------------ 配置

  /// 保存默认网络配置（含手动填写的凭据字段）。
  Future<void> saveEndpoints(TierhubEndpoints next) async {
    endpoints.value = next;
    await _store.save(endpoints: next, session: session.value);
    _logEvent('默认网络配置已保存（${next.url("/")}）');
  }

  /// 只更新手动凭据相关字段。
  Future<void> saveManualCredential({
    required String secret,
    String networkName = '',
    List<String> peerUris = const <String>[],
    bool? preferManual,
  }) async {
    final next = ep.copyWith(
      manualSecret: secret.trim(),
      manualNetworkName: networkName.trim(),
      manualPeerUris: peerUris,
      preferManualCredential: preferManual,
    );
    await saveEndpoints(next);
    if (next.hasManualCredential) {
      _logEvent('手动网络凭据已保存（${next.effectiveManualNetworkName}）');
    } else {
      _logEvent('手动网络凭据已清除');
    }
  }

  Future<void> clearManualCredential() async {
    await saveManualCredential(secret: '');
  }

  Future<void> setPreferManual(bool value) async {
    final next = ep.copyWith(preferManualCredential: value);
    await saveEndpoints(next);
    _logEvent(value ? '已设为「手动配置优先」' : '已设为「TierHub 账户优先」');
  }

  // ------------------------------------------------------------------ 凭据

  /// 向 TierHub 申请一份新凭据。
  Future<TierhubCredential?> _issueCredential() async {
    final s = session.value;
    if (s == null) {
      lastError.value = '未登录 TierHub，无法申请凭据';
      return null;
    }
    phase.value = TierhubPhase.issuing;
    statusText.value = '正在向 TierHub 申请凭据…';
    try {
      final cred = await _api.issueCredential(
        ep,
        csrfToken: s.csrfToken,
        type: ep.credentialType.trim().isEmpty ? 'node' : ep.credentialType.trim(),
        label: 'tierclient-${_deviceTag()}',
        allowRelay: ep.allowRelay,
      );
      credential.value = cred;
      // 签发成功后必须退出 issuing 态，否则 isBusy 常真：
      // 界面上「续期」「退出登录」会一直置灰，而且 renewNow/signOut 会直接 return。
      phase.value = TierhubPhase.idle;
      statusText.value = '';
      lastError.value = null;
      _log.info(
        _module,
        '已申请凭据 ${cred.credentialId.isEmpty ? "(no id)" : cred.credentialId}',
      );
      _logEvent(
        '已申请凭据，有效期 ${cred.remainingText}',
      );
      return cred;
    } on TierhubApiException catch (e) {
      lastError.value = '$e';
      phase.value = TierhubPhase.failed;
      statusText.value = '';
      _log.warn(_module, '申请凭据失败: $e');
      _logEvent('申请凭据失败：$e', isError: true);
      return null;
    } catch (e) {
      lastError.value = '$e';
      phase.value = TierhubPhase.failed;
      statusText.value = '';
      _logEvent('申请凭据失败：$e', isError: true);
      return null;
    }
  }

  /// 手动刷新（按钮）——申请新凭据，必要时轮换掉旧凭据。
  Future<void> renewNow() async {
    if (isBusy) return;
    if (!isSignedIn) {
      _logEvent('未登录 TierHub，无法续期', isError: true);
      return;
    }
    final old = credential.value;
    final next = await _issueCredential();
    if (next == null) return;
    // 新凭据生效后再撤销旧的，避免中间出现无凭据空窗。
    if (old != null && !old.isManual && old.rowId.isNotEmpty) {
      unawaited(_revokeQuietly(old));
    }
  }

  Future<void> _revokeQuietly(TierhubCredential cred) async {
    final s = session.value;
    if (s == null || cred.rowId.isEmpty) return;
    try {
      await _api.revokeCredential(ep, csrfToken: s.csrfToken, rowId: cred.rowId);
      _log.info(_module, '已撤销旧凭据 ${cred.rowId}');
      _logEvent('已撤销旧凭据');
    } catch (e) {
      _log.warn(_module, '撤销凭据失败: $e');
    }
  }

  // ------------------------------------------------------------------ 杂项

  String _deviceTag() {
    try {
      final host = Platform.localHostname;
      final clean = host.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
      if (clean.isNotEmpty) {
        return '${clean.length > 24 ? clean.substring(0, 24) : clean}-${DateTime.now().millisecondsSinceEpoch}';
      }
    } catch (_) {}
    return '${DateTime.now().millisecondsSinceEpoch}';
  }

  void _logEvent(String message, {bool isError = false}) {
    final list = List<TierhubEvent>.of(events.value);
    list.insert(0, TierhubEvent(message, isError: isError));
    if (list.length > 200) list.removeRange(200, list.length);
    events.value = list;
  }

  void dispose() {
    _ticker?.cancel();
    _ticker = null;
  }
}
