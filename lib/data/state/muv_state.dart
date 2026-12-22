import 'dart:async';

import 'package:astral/data/muv/muv_credential_service.dart';
import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:astral/data/muv/muv_models.dart';
import 'package:astral/data/muv/muv_oauth_service.dart';
import 'package:astral/data/muv/muv_profile_builder.dart';
import 'package:astral/data/muv/muv_session_store.dart';
import 'package:astral/data/services/instance_connection_service.dart';
import 'package:astral/data/services/log_service.dart';
import 'package:signals/signals.dart';

/// MUV 二代客户端的业务编排层。
///
/// 它把三件事串起来：
/// 1. MUA Union OAuth 登录（拿 Union 登录态）；
/// 2. 用登录态向凭据管理服务换一把 EasyTier 密钥（每次启动 / 每次连接都换新的，
///    这样有效期被重置，长期不用也不会积攒过期密钥）；
/// 3. 用这把密钥起一个 EasyTier 实例，加入 MUV 网络。
class MuvState {
  MuvState({
    required MuvOAuthService oauth,
    required MuvCredentialService credentials,
    required MuvSessionStore store,
    required InstanceConnectionService connection,
    required LogService log,
    MuvProfileBuilder builder = const MuvProfileBuilder(),
  })  : _oauth = oauth,
        _credentials = credentials,
        _store = store,
        _connection = connection,
        _log = log,
        _builder = builder;

  final MuvOAuthService _oauth;
  final MuvCredentialService _credentials;
  final MuvSessionStore _store;
  final InstanceConnectionService _connection;
  final LogService _log;
  final MuvProfileBuilder _builder;

  static const String _module = 'Muv';

  /// 端点参数（可在界面里改，改完落盘）。
  final endpoints = signal<MuvEndpoints>(MuvEndpoints.defaults());

  /// 当前 MUA Union 账号。
  final account = signal<MuvAccount?>(null);

  /// 本次会话使用的凭据（自动签发时仅内存；手动导入时按用户选择可落盘）。
  final credential = signal<MuvCredential?>(null);

  /// 手动导入的凭据是否已保存在本机（用于界面提示）。
  final manualCredentialSaved = signal<bool>(false);

  /// 连接阶段。
  final phase = signal(MuvPhase.idle);

  /// 细粒度状态文案（登录跳转、换密钥等）。
  final statusText = signal<String>('');

  /// 最近一次失败的说明。
  final lastError = signal<String?>(null);

  /// 事件流（新的在前，最多 200 条）。
  final events = signal<List<MuvEvent>>(const <MuvEvent>[]);

  Timer? _renewTimer;
  Timer? _ticker;
  bool _booted = false;

  bool get isLoggedIn => account.value != null;

  bool get isConnected => phase.value == MuvPhase.connected;

  bool get isBusy => phase.value.busy;

  MuvEndpoints get ep => endpoints.value;

  /// 当前凭据是否可用（存在且未过期）。
  bool get hasUsableCredential {
    final cred = credential.value;
    return cred != null && !cred.isExpired;
  }

  /// 当前凭据是否来自手动导入。
  bool get isManualCredential => credential.value?.isManual == true;

  /// 用于内核运行态标识的 pseudo path。
  ///
  /// 与 [MuvProfileBuilder] 的网络名取法保持一致，否则断开时会对不上同一个实例。
  String get instancePath {
    final fromCredential = credential.value?.networkName.trim() ?? '';
    final name = fromCredential.isNotEmpty
        ? fromCredential
        : (ep.networkName.trim().isEmpty ? 'MUV' : ep.networkName.trim());
    return 'muv://$name';
  }

  /// 应用启动时调用（幂等）。
  ///
  /// 行为：
  /// - 恢复上次的端点参数与登录态；
  /// - 已登录则立刻重新申请一把密钥（重置有效期），但**不强制连接**；
  /// - 端点开了 autoConnectOnLaunch 才自动连。
  Future<void> bootstrap() async {
    if (_booted) return;
    _booted = true;

    final session = await _store.load();
    endpoints.value = session.endpoints;
    account.value = session.account;
    final savedManual = session.manualCredential;
    if (savedManual != null) {
      credential.value = savedManual;
      manualCredentialSaved.value = true;
    }

    // 每秒刷新一次「剩余有效期」的展示。
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      final cred = credential.value;
      if (cred != null) {
        // 触发 UI 重算（signal 依赖 remaining 的界面会跟着刷新）。
        events.value = List<MuvEvent>.of(events.value);
        if (cred.isExpired) {
          _logEvent('密钥已到期', isError: true);
        }
      }
    });

    final acc = session.account;
    if (acc == null) {
      if (savedManual != null && !savedManual.isExpired) {
        _logEvent('未登录账号，将使用本机保存的手动密钥');
        if (session.endpoints.autoConnectOnLaunch) {
          unawaited(connect());
        }
      } else {
        _logEvent('尚未登录 MUA Union 账号');
      }
      return;
    }

    _log.info(_module, '恢复登录态: ${acc.label}');
    _logEvent('已恢复登录：${acc.label}');

    // 密钥只在内存，重启后必须重新拿一把 —— 这也是有效期被重置的时机。
    unawaited(_primeCredential());

    if (session.endpoints.autoConnectOnLaunch) {
      _logEvent('已开启启动自动连接，准备加入 MUV 网络');
      unawaited(connect());
    }
  }

  /// 使用 MUA Union 走一次完整 OAuth 登录。
  Future<bool> login() async {
    if (isBusy) return false;
    lastError.value = null;
    phase.value = MuvPhase.authorizing;
    statusText.value = '正在打开浏览器…';
    try {
      final acc = await _oauth.login(
        ep,
        onStatus: (s) => statusText.value = s,
      );
      account.value = acc;
      await _store.save(endpoints: ep, account: acc);
      _log.info(_module, '登录成功: ${acc.label}');
      _logEvent('登录成功：${acc.label}');
      phase.value = MuvPhase.idle;
      statusText.value = '';

      // 登录完立刻换一把密钥，用户点「连接」时不必再等一次。
      unawaited(_primeCredential());
      return true;
    } catch (e) {
      lastError.value = '$e';
      phase.value = MuvPhase.failed;
      statusText.value = '';
      _log.warn(_module, '登录失败: $e');
      _logEvent('登录失败：$e', isError: true);
      return false;
    }
  }

  /// 退出登录：撤销自动签发的密钥 + 断开 + 清本地账号。
  ///
  /// 手动导入的密钥不随账号一起丢，用户仍可在未登录状态下连接。
  Future<void> logout() async {
    if (isBusy) return;
    final acc = account.value;
    final cred = credential.value;
    final manual = cred != null && cred.isManual ? cred : null;
    await disconnect(silent: true);
    credential.value = manual;
    _renewTimer?.cancel();
    _renewTimer = null;

    if (acc != null && cred != null && !cred.isManual && ep.revokeOnExit) {
      unawaited(_credentials.revoke(ep: ep, account: acc, credential: cred));
    }
    if (acc != null && ep.oauthRevokeUrl.isNotEmpty) {
      unawaited(_oauth.revoke(ep, acc));
    }

    account.value = null;
    await _store.clearAccount();
    phase.value = MuvPhase.idle;
    lastError.value = null;
    _logEvent(manual != null ? '已退出登录，继续使用手动导入的密钥' : '已退出登录');
  }

  /// 连接 MUV 网络。
  ///
  /// 凭据来源有两条：账号自动签发（每次连接重新申请，有效期从此刻算起），
  /// 或用户手动导入的密钥（直接使用，不自动续签）。手动导入的优先。
  Future<bool> connect({bool silent = false}) async {
    if (isBusy) return false;
    final existing = credential.value;
    final manual =
        existing != null && existing.isManual && !existing.isExpired
            ? existing
            : null;
    final acc = account.value;
    if (acc == null && manual == null) {
      if (!silent) {
        lastError.value = '请先登录 MUA Union 账号，或导入手动密钥';
        _logEvent('没有可用凭据，无法连接', isError: true);
      }
      return false;
    }

    lastError.value = null;

    MuvCredential cred;
    if (manual != null) {
      cred = manual;
      credential.value = cred;
      _logEvent('使用手动导入的密钥连接');
    } else {
      phase.value = MuvPhase.issuing;
      statusText.value = '正在申请密钥…';
      try {
        final fresh = await _ensureFreshToken(acc!);
        cred = await _credentials.issue(ep: ep, account: fresh);
        credential.value = cred;
        _logEvent('已获取新密钥（${cred.remainingText}）');
      } catch (e) {
        lastError.value = '$e';
        phase.value = MuvPhase.failed;
        statusText.value = '';
        _log.warn(_module, '申请密钥失败: $e');
        _logEvent('申请密钥失败：$e', isError: true);
        return false;
      }
    }

    final profile = _builder.build(endpoints: ep, credential: cred);
    phase.value = MuvPhase.connecting;
    statusText.value = '正在启动内核实例…';

    final ok = await _connection.start(
      path: profile.instancePath,
      configToml: profile.toml,
      name: profile.instanceName,
    );

    statusText.value = '';
    if (!ok) {
      final note = _connection.consumeLastStartNote() ?? '实例未能启动，请查看日志';
      lastError.value = note;
      phase.value = MuvPhase.failed;
      _logEvent('连接失败：$note', isError: true);
      return false;
    }

    phase.value = MuvPhase.connected;
    _logEvent('已加入 MUV 网络：${_networkNameFor(cred)}');
    _scheduleRenewal(cred);
    return true;
  }

  /// 断开（保留登录态与密钥，便于快速重连）。
  Future<void> disconnect({bool silent = false}) async {
    if (phase.value == MuvPhase.connecting || phase.value == MuvPhase.disconnecting) {
      return;
    }
    final wasConnected = phase.value == MuvPhase.connected;
    if (!wasConnected) {
      if (!silent) phase.value = MuvPhase.idle;
      return;
    }
    phase.value = MuvPhase.disconnecting;
    _renewTimer?.cancel();
    _renewTimer = null;
    try {
      await _connection.stop(path: instancePath, name: 'MUV');
    } catch (e) {
      _log.warn(_module, '断开失败: $e');
    }
    phase.value = MuvPhase.idle;
    if (!silent) _logEvent('已断开 MUV 网络');
  }

  /// 手动换一把新密钥；若当前已连接，会自动用新密钥重连。
  ///
  /// 仅对账号自动签发的凭据有意义；当前用的是手动导入的密钥时，需要先登录账号。
  Future<void> renewCredential() async {
    if (isBusy) return;
    final wasConnected = phase.value == MuvPhase.connected;
    final acc = account.value;
    if (acc == null) {
      lastError.value = '手动导入的密钥不会自动续签，需要登录账号才能重新获取';
      _logEvent('手动导入的密钥无法自动续签', isError: true);
      return;
    }

    phase.value = MuvPhase.issuing;
    statusText.value = '正在重新申请密钥…';
    try {
      final fresh = await _ensureFreshToken(acc);
      final cred = await _credentials.issue(ep: ep, account: fresh);
      credential.value = cred;
      manualCredentialSaved.value = false;
      phase.value = wasConnected ? MuvPhase.connected : MuvPhase.idle;
      statusText.value = '';
      _logEvent('密钥已更新（${cred.remainingText}）');
      _scheduleRenewal(cred);

      if (wasConnected) {
        _logEvent('正在用新密钥重连…');
        await _reconnectInternal();
      }
    } catch (e) {
      lastError.value = '$e';
      phase.value = wasConnected ? MuvPhase.connected : MuvPhase.failed;
      statusText.value = '';
      _logEvent('更新密钥失败：$e', isError: true);
    }
  }

  /// 手动导入一份凭据。
  ///
  /// - [secret] 必填，EasyTier 网络密钥；
  /// - [peerUris] 可选，覆盖端点配置里的入口节点；
  /// - [networkName] 可选，单独指定要加入的网络名；
  /// - [persist] 是否写入本机 session.json（重启后仍可用）。
  Future<bool> importCredential({
    required String secret,
    List<String> peerUris = const <String>[],
    String networkName = '',
    bool persist = true,
  }) async {
    final trimmed = secret.trim();
    if (trimmed.isEmpty) {
      lastError.value = '密钥不能为空';
      _logEvent('手动导入失败：密钥为空', isError: true);
      return false;
    }

    final wasConnected = phase.value == MuvPhase.connected;
    final cred = MuvCredential(
      id: 'manual-${DateTime.now().millisecondsSinceEpoch}',
      secret: trimmed,
      issuedAt: DateTime.now(),
      source: MuvCredentialSource.manual,
      networkName: networkName.trim(),
      peerUris: peerUris
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );

    // 手动密钥没有服务端有效期，不参与自动续签。
    _renewTimer?.cancel();
    _renewTimer = null;
    credential.value = cred;
    manualCredentialSaved.value = persist;
    lastError.value = null;
    await _store.saveManualCredential(persist ? cred : null);
    _log.info(_module, '手动凭据已导入（persist=$persist）');
    _logEvent(persist ? '已导入手动密钥（已保存在本机）' : '已导入手动密钥（仅本次运行）');

    if (wasConnected) {
      _logEvent('正在用导入的密钥重连…');
      await _reconnectInternal();
    }
    return true;
  }

  /// 清除手动导入的凭据（本机保存的那份也一并删掉）。
  Future<void> clearManualCredential() async {
    if (!isManualCredential && !manualCredentialSaved.value) {
      await _store.saveManualCredential(null);
      manualCredentialSaved.value = false;
      return;
    }
    if (phase.value == MuvPhase.connected) {
      await disconnect(silent: true);
    }
    credential.value = null;
    manualCredentialSaved.value = false;
    await _store.saveManualCredential(null);
    phase.value = MuvPhase.idle;
    lastError.value = null;
    _logEvent('已清除手动导入的密钥');
  }

  /// 保存端点参数（界面上改完调用）。
  Future<void> saveEndpoints(MuvEndpoints next) async {
    endpoints.value = next;
    await _store.save(endpoints: next, account: account.value);
    _logEvent('端点配置已保存');
  }

  /// 拉一次 Union 用户信息，刷新昵称/头像。
  Future<void> refreshProfile() async {
    final acc = account.value;
    if (acc == null) return;
    try {
      final fresh = await _ensureFreshToken(acc);
      final profile = await _oauth.fetchProfile(ep, fresh.accessToken);
      if (profile.isEmpty) return;
      final merged = fresh.copyWith(
        displayName: _pick(profile, const [
              'name',
              'nickname',
              'display_name',
              'username',
              'preferred_username',
            ]).ifEmpty(fresh.displayName),
        avatarUrl: _pick(profile, const ['avatar', 'avatar_url', 'picture'])
            .ifEmpty(fresh.avatarUrl),
        email: _pick(profile, const ['email']).ifEmpty(fresh.email),
        raw: profile,
      );
      account.value = merged;
      await _store.save(endpoints: ep, account: merged);
    } catch (e) {
      _log.warn(_module, '拉取用户信息失败: $e');
    }
  }

  void dispose() {
    _renewTimer?.cancel();
    _ticker?.cancel();
  }

  // ---------------------------------------------------------------- 内部实现

  /// 启动时预先换一把密钥（失败不打扰用户，等点连接时再报错）。
  Future<void> _primeCredential() async {
    final acc = account.value;
    if (acc == null) return;
    final current = credential.value;
    if (current != null && !current.isExpired) {
      // 手动导入的密钥优先，不要被账号自动签发覆盖。
      _scheduleRenewal(current);
      return;
    }
    phase.value = MuvPhase.issuing;
    statusText.value = '正在获取启动密钥…';
    try {
      final fresh = await _ensureFreshToken(acc);
      final cred = await _credentials.issue(ep: ep, account: fresh);
      credential.value = cred;
      _log.info(_module, '启动密钥已签发: ${cred.id}');
      _logEvent('已获取启动密钥（${cred.remainingText}）');
      phase.value = MuvPhase.idle;
      _scheduleRenewal(cred);
    } catch (e) {
      phase.value = MuvPhase.idle;
      lastError.value = '$e';
      _log.warn(_module, '启动密钥获取失败: $e');
      _logEvent('启动密钥获取失败：$e', isError: true);
    } finally {
      statusText.value = '';
    }
  }

  Future<void> _reconnectInternal() async {
    final cred = credential.value;
    if (cred == null) return;
    await _connection.stop(path: instancePath, name: 'MUV');
    final profile = _builder.build(endpoints: ep, credential: cred);
    final ok = await _connection.start(
      path: profile.instancePath,
      configToml: profile.toml,
      name: profile.instanceName,
    );
    if (ok) {
      phase.value = MuvPhase.connected;
      _logEvent('已用新密钥重新连入 MUV 网络');
    } else {
      phase.value = MuvPhase.failed;
      lastError.value = _connection.consumeLastStartNote() ?? '重连失败';
      _logEvent('重连失败：${lastError.value}', isError: true);
    }
  }

  /// 到期前自动续签（默认提前 10%，最多提前 1 小时，最少 60 秒）。
  ///
  /// 手动导入的密钥不参与续签：它没有对应的服务端签发流程，续签只会把它换掉。
  void _scheduleRenewal(MuvCredential cred) {
    _renewTimer?.cancel();
    _renewTimer = null;
    if (cred.isManual) return;
    if (!ep.autoRenew) return;
    final expiry = cred.expiresAt;
    if (expiry == null) return;

    final total = expiry.difference(cred.issuedAt);
    var lead = total * 0.1;
    if (lead > const Duration(hours: 1)) lead = const Duration(hours: 1);
    if (lead < const Duration(seconds: 60)) lead = const Duration(seconds: 60);
    final at = expiry.subtract(lead);
    final delay = at.difference(DateTime.now());
    if (delay.isNegative) return;

    _renewTimer = Timer(delay, () {
      _log.info(_module, '密钥临近到期，自动续签');
      unawaited(renewCredential());
    });
  }

  /// 访问令牌过期则刷新；没有 refresh_token 且已过期则抛错让用户重登。
  Future<MuvAccount> _ensureFreshToken(MuvAccount acc) async {
    if (!acc.isAccessTokenExpired) return acc;
    if (!acc.hasRefreshToken) {
      throw MuvApiException('登录态已过期，请重新登录 MUA Union 账号');
    }
    _log.info(_module, '访问令牌过期，尝试刷新');
    final refreshed = await _oauth.refresh(ep, acc);
    account.value = refreshed;
    await _store.save(endpoints: ep, account: refreshed);
    return refreshed;
  }

  void _logEvent(String message, {bool isError = false}) {
    final list = <MuvEvent>[MuvEvent(message, isError: isError), ...events.value];
    events.value = list.length > 200 ? list.sublist(0, 200) : list;
  }

  /// 网络名：手动凭据指定的 > 端点配置 > 默认 MUV（与 ProfileBuilder 一致）。
  String _networkNameFor(MuvCredential cred) {
    final fromCredential = cred.networkName.trim();
    if (fromCredential.isNotEmpty) return fromCredential;
    final fromEndpoints = ep.networkName.trim();
    return fromEndpoints.isEmpty ? 'MUV' : fromEndpoints;
  }

  String _pick(Map<String, dynamic> json, List<String> keys) =>
      muvPickString(json, keys);
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
