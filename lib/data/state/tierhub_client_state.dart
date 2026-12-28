import 'dart:async';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_client_api.dart';
import 'package:astral/data/tierhub/tierhub_client_models.dart';
import 'package:astral/data/tierhub/tierhub_client_store.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:signals/signals.dart';

/// 客户端账号阶段（Bearer 体系）。
enum TierhubClientPhase { idle, authorizing, refreshing, ensuring, failed }

/// TierHub 客户端账号状态：OAuth 登录、通行令牌自动续期、连接前凭据保障。
///
/// 与 [TierhubState]（Cookie/CSRF 的 Web 会话）分离：TierClient 需要的是
/// 长期免登录的设备令牌，Web Cookie 会话只用于管理后台页面。
class TierhubClientState {
  TierhubClientState(this._api, this._store, this._log) {
    _api.onSessionChanged = _onSessionChanged;
  }

  final TierhubClientApi _api;
  final TierhubClientStore _store;
  final LogService _log;

  static const String _module = 'TierHub/ClientState';

  final session = signal<TierhubClientSession?>(null);
  final phase = signal<TierhubClientPhase>(TierhubClientPhase.idle);
  final statusText = signal<String>('');
  final lastError = signal<String?>(null);
  final quota = signal<Map<String, dynamic>>(const <String, dynamic>{});
  final lastEnsure = signal<TierhubEnsureResult?>(null);
  final joinParams = signal<TierhubClientJoinParams?>(null);

  /// 服务端启用的登录方式（`GET /auth/config`）。
  final providers = signal<List<TierhubOAuthProvider>>(
    const <TierhubOAuthProvider>[],
  );

  /// 当前选中的登录方式 slug（登录成功后沿用上一次会话的 provider）。
  final selectedProviderSlug = signal<String>(
    TierhubClientApi.defaultProviderSlug,
  );

  /// 是否已成功从服务端拉过登录方式列表（失败时不置位，便于下次重试）。
  final providersLoaded = signal<bool>(false);

  /// 上次拉取登录方式所用的服务地址：地址变了要强制重拉，否则会展示旧站点的
  /// provider（例如从 blessingskin 站切到 mua 站）。
  String _providersBaseUrl = '';

  /// 有正在进行的网络动作。
  late final busy = computed(
    () =>
        phase.value == TierhubClientPhase.authorizing ||
        phase.value == TierhubClientPhase.refreshing ||
        phase.value == TierhubClientPhase.ensuring,
  );

  bool get isSignedIn => session.value != null;

  TierhubUser? get user => session.value?.user;

  /// 启动时恢复会话，并尝试静默续期（失败不打扰用户）。
  Future<void> bootstrap() async {
    if (session.value != null) return;
    final saved = await _store.load();
    if (saved == null) return;
    _api.restore(saved);
    session.value = saved;
    final savedProvider = saved.providerSlug.trim();
    if (savedProvider.isNotEmpty) selectedProviderSlug.value = savedProvider;
    _log.info(_module, '已恢复客户端会话（${saved.debugLabel}）');
  }

  /// 拉取服务端启用的登录方式；失败时保留既有选择并记录日志。
  ///
  /// 服务端未配置任何 provider 时返回空列表，仍允许发起登录（登录会以
  /// `provider_not_found` 明确报错，比静默禁用按钮更好排查）。
  Future<void> loadProviders(
    TierhubEndpoints ep, {
    bool force = false,
  }) async {
    if (!ep.isServerConfigured) return;
    final baseUrl = ep.serverBaseUrl.trim();
    if (providersLoaded.value && !force && _providersBaseUrl == baseUrl) return;
    try {
      final list = await _api.fetchProviders(ep);
      providers.value = list;
      providersLoaded.value = true;
      _providersBaseUrl = baseUrl;
      if (list.isEmpty) return;
      if (!list.any((TierhubOAuthProvider p) => p.slug == selectedProviderSlug.value)) {
        selectedProviderSlug.value = list.first.slug;
      }
    } on TierhubApiException catch (e) {
      _log.warn(_module, '读取登录方式失败：${e.message}');
    }
  }

  /// 切换登录方式（只影响下一次浏览器登录）。
  void selectProvider(String slug) {
    final next = slug.trim();
    if (next.isEmpty || busy.value) return;
    selectedProviderSlug.value = next;
  }

  /// 浏览器 OAuth 登录。
  ///
  /// [providerSlug] 留空时使用当前选中的登录方式（[selectedProviderSlug]）。
  Future<bool> signIn(
    TierhubEndpoints ep, {
    String? clientName,
    String? providerSlug,
  }) async {
    if (busy.value) return false;
    final preferred = (providerSlug ?? selectedProviderSlug.value).trim();
    final slug = preferred.isEmpty
        ? TierhubClientApi.defaultProviderSlug
        : preferred;
    phase.value = TierhubClientPhase.authorizing;
    lastError.value = null;
    statusText.value = '正在打开授权页面…';
    try {
      final name = (clientName ?? ep.devName).trim().isEmpty
          ? 'tierclient'
          : (clientName ?? ep.devName).trim();
      final next = await _api.login(
        ep,
        clientName: name,
        providerSlug: slug,
        onStatus: (String s) => statusText.value = s,
      );
      phase.value = TierhubClientPhase.idle;
      statusText.value = '';
      selectedProviderSlug.value = slug;
      await _loadProfileQuietly(ep);
      _log.info(_module, '客户端登录成功（${next.debugLabel}）');
      return true;
    } on TierhubApiException catch (e) {
      _fail(e.message);
      return false;
    } catch (e) {
      _fail('$e');
      return false;
    }
  }

  /// 退出登录：服务端吊销客户端，本地清空。
  Future<void> signOut(TierhubEndpoints ep) async {
    if (busy.value) return;
    await _api.logout(ep);
    session.value = null;
    quota.value = const <String, dynamic>{};
    joinParams.value = null;
    lastEnsure.value = null;
    statusText.value = '';
    phase.value = TierhubClientPhase.idle;
  }

  /// 主动刷新通行令牌（UI 上的「刷新令牌」按钮）。
  Future<bool> refreshToken(TierhubEndpoints ep) async {
    if (!isSignedIn || busy.value) return false;
    phase.value = TierhubClientPhase.refreshing;
    lastError.value = null;
    try {
      await _api.refreshNow(ep);
      phase.value = TierhubClientPhase.idle;
      return true;
    } on TierhubApiException catch (e) {
      _fail(e.message);
      return false;
    } finally {
      if (phase.value == TierhubClientPhase.refreshing) {
        phase.value = TierhubClientPhase.idle;
      }
    }
  }

  /// 读取账号资料与配额。
  Future<void> refreshProfile(TierhubEndpoints ep) async {
    if (!isSignedIn) return;
    try {
      final data = await _api.me(ep);
      final userRaw = data['user'];
      if (userRaw is Map) {
        final user = TierhubUser.fromJson(Map<String, dynamic>.from(userRaw));
        final current = session.value;
        if (current != null) {
          final updated = current.copyWith(user: user);
          session.value = updated;
          await _store.save(updated);
        }
      }
      if (data['quota'] is Map) {
        quota.value = Map<String, dynamic>.from(data['quota'] as Map);
      }
    } on TierhubApiException catch (e) {
      _log.warn(_module, '读取账号资料失败：${e.message}');
      lastError.value = e.message;
    }
  }

  /// 连接前确保凭据可用：复用 / 换新 / 新签，并顺带刷新入网参数。
  ///
  /// 返回值语义：
  /// - `null`：本次不介入（未登录 / 关闭自动续期）；
  /// - 其余：服务端返回的凭据决策，调用方据此决定是否重建实例 TOML。
  Future<TierhubEnsureResult?> ensureCredentialBeforeConnect(
    TierhubEndpoints ep, {
    bool force = false,
  }) async {
    if (!isSignedIn) return null;
    if (!force && !ep.autoRenew) return null;
    if (busy.value) return lastEnsure.value;

    phase.value = TierhubClientPhase.ensuring;
    statusText.value = '正在校验网络凭据…';
    lastError.value = null;
    try {
      var result = await _api.ensureCredential(
        ep,
        type: ep.credentialType,
        allowRelay: ep.allowRelay,
        leadSeconds: ep.renewLeadSeconds,
        networkName: ep.networkName,
        force: force,
      );
      if (force &&
          !result.hasSecret &&
          result.credential.rowId.trim().isNotEmpty) {
        // 服务端复用了已有凭据，但密钥只在签发时下发：吊销后重签一次，
        // 否则新建实例拿不到 secret，无法写 [secure_mode]。
        _log.info(
          _module,
          '复用凭据未带密钥，吊销后重签：${result.credential.rowId}',
        );
        await _api.revokeCredential(ep, result.credential.rowId);
        result = await _api.ensureCredential(
          ep,
          type: ep.credentialType,
          allowRelay: ep.allowRelay,
          leadSeconds: ep.renewLeadSeconds,
          networkName: ep.networkName,
          force: true,
        );
      }
      lastEnsure.value = result;
      statusText.value = '';
      _log.info(
        _module,
        '连接前凭据保障：${result.action}（${result.credential.credentialId}）',
      );
      return result;
    } on TierhubApiException catch (e) {
      _log.warn(_module, '连接前凭据保障失败：${e.message}');
      lastError.value = e.message;
      phase.value = TierhubClientPhase.failed;
      return null;
    } finally {
      if (phase.value == TierhubClientPhase.ensuring) {
        phase.value = TierhubClientPhase.idle;
      }
    }
  }

  /// 拉取入网公共参数（网络名 + 入口节点），供实例落地时使用。
  ///
  /// 与 [ensureCredentialBeforeConnect] 不同，这里不做凭据决策，只补齐
  /// 「网络叫什么、从哪个入口连」这两件事，失败时返回 null 由调用方降级。
  Future<TierhubClientJoinParams?> fetchJoinParams(TierhubEndpoints ep) async {
    if (!isSignedIn) return null;
    if (!ep.isServerConfigured) return null;
    try {
      final result = await _api.joinParams(ep);
      joinParams.value = result;
      return result;
    } catch (e) {
      _log.warn(_module, '拉取入网参数失败：$e');
      return null;
    }
  }

  /// 撤销一份凭据。
  Future<bool> revokeCredential(TierhubEndpoints ep, String rowId) async {
    try {
      await _api.revokeCredential(ep, rowId);
      return true;
    } on TierhubApiException catch (e) {
      lastError.value = e.message;
      return false;
    }
  }

  Future<void> _loadProfileQuietly(TierhubEndpoints ep) async {
    try {
      final data = await _api.me(ep);
      if (data['quota'] is Map) {
        quota.value = Map<String, dynamic>.from(data['quota'] as Map);
      }
      final params = await _api.joinParams(ep);
      if (params.isUsable) {
        joinParams.value = params;
      }
    } on TierhubApiException catch (e) {
      _log.warn(_module, '登录后读取账号信息失败：${e.message}');
    }
  }

  void _onSessionChanged(TierhubClientSession? next) {
    session.value = next;
    if (next == null) {
      unawaited(_store.clear());
    } else {
      unawaited(_store.save(next));
    }
  }

  void _fail(String message) {
    phase.value = TierhubClientPhase.failed;
    statusText.value = '';
    lastError.value = message;
    _log.warn(_module, message);
  }

  void clearError() {
    lastError.value = null;
    if (phase.value == TierhubClientPhase.failed) {
      phase.value = TierhubClientPhase.idle;
    }
  }

  void dispose() {
    _api.onSessionChanged = null;
  }
}
