import 'dart:async';

import 'package:astral/config/app_dimensions.dart';
import 'package:astral/config/theme.dart';
import 'package:astral/data/state/tierhub_client_state.dart';
import 'package:astral/data/state/tierhub_state.dart';
import 'package:astral/di.dart';
import 'package:astral/ui/pages/tierhub_account_dialog.dart';
import 'package:astral/ui/pages/tierhub_endpoints_dialog.dart';
import 'package:astral/ui/widgets/astral_snack.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

/// 账户面板：实例页的附属面板，不是并列分类。
///
/// 只承担「账户 → 签发凭据」这一件事，产出物是一个普通实例文件；
/// 入网启停一律回到实例列表，本面板不发连接、不持有虚拟实例。
class TierhubAccountPanel extends StatefulWidget {
  const TierhubAccountPanel({super.key});

  @override
  State<TierhubAccountPanel> createState() => _TierhubAccountPanelState();
}

class _TierhubAccountPanelState extends State<TierhubAccountPanel> {
  late final TierhubState _state;
  TierhubClientState? _client;

  @override
  void initState() {
    super.initState();
    _state = getIt<TierhubState>();
    _client = getIt.isRegistered<TierhubClientState>()
        ? getIt<TierhubClientState>()
        : null;
    unawaited(_state.bootstrap());
    final client = _client;
    if (client != null) {
      unawaited(client.bootstrap());
      unawaited(client.loadProviders(_state.ep));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) showAstralSnack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return Watch((context) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.pagePaddingH,
          AppDimensions.pagePaddingV,
          AppDimensions.pagePaddingH,
          28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(palette),
            const SizedBox(height: 16),
            _accountCard(palette),
            const SizedBox(height: 14),
            _oauthClientCard(palette),
            const SizedBox(height: 14),
            _credentialCard(palette),
            const SizedBox(height: 14),
            _eventsCard(palette),
          ],
        ),
      );
    });
  }

  Widget _header(AppThemePalette palette) {
    final ep = _state.ep;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TierHub 账户',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                ep.url('/'),
                style: TextStyle(color: palette.textTertiary, fontSize: 11.5),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: _openEndpoints,
          style: TextButton.styleFrom(
            foregroundColor: palette.textSecondary,
            textStyle: const TextStyle(fontSize: 12),
          ),
          child: const Text('服务地址'),
        ),
      ],
    );
  }

  Widget _oauthClientCard(AppThemePalette palette) {
    final client = _client;
    if (client == null) return const SizedBox.shrink();
    final session = client.session.value;
    final phase = client.phase.value;
    final busy = client.busy.value;
    final signedIn = session != null;

    return _surface(
      palette,
      title: '客户端账号（OAuth）',
      trailing: signedIn
          ? TextButton(
              onPressed: busy ? null : () => _run(() => client.signOut(_state.ep)),
              style: TextButton.styleFrom(
                foregroundColor: palette.textTertiary,
                textStyle: const TextStyle(fontSize: 12),
              ),
              child: const Text('退出登录'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!signedIn) ...[
            Text(
              '用浏览器完成授权后，客户端可自动续期凭据；实例连接网络前会先确保凭据有效。',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            _providerPicker(palette, client, busy),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => _run(() => client.signIn(_state.ep)),
              icon: const Icon(Icons.login_rounded, size: 16),
              label: const Text('浏览器登录'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                textStyle: const TextStyle(fontSize: 12.5),
              ),
            ),
          ] else ...[
            Row(
              children: [
                Icon(
                  Icons.verified_user_rounded,
                  size: 16,
                  color: palette.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    session.user?.label ?? session.clientName,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '通行令牌剩余 ${_remainLabel(session.remaining)}'
              '${session.hasRefreshToken ? ' · 可自动续期' : ''}',
              style: TextStyle(color: palette.textTertiary, fontSize: 11.5),
            ),
            if (_providerLabel(client, session.providerSlug).isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '登录方式：${_providerLabel(client, session.providerSlug)}',
                style: TextStyle(color: palette.textTertiary, fontSize: 11.5),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _run(() async {
                            await client.refreshToken(_state.ep);
                            if (!mounted) return;
                            final left = client.session.value?.remaining;
                            showAstralSnack(
                              context,
                              left == null
                                  ? '令牌已刷新'
                                  : '令牌已刷新：剩余 ${_remainLabel(left)}',
                            );
                          }),
                  child: const Text('刷新令牌'),
                ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _run(() => client.refreshProfile(_state.ep)),
                  child: const Text('同步账户'),
                ),
              ],
            ),
          ],
          if (phase != TierhubClientPhase.idle) ...[
            const SizedBox(height: 10),
            Text(
              client.statusText.value.isEmpty ? '处理中…' : client.statusText.value,
              style: TextStyle(color: palette.textSecondary, fontSize: 11.5),
            ),
          ],
          if (client.lastError.value != null) ...[
            const SizedBox(height: 6),
            Text(
              client.lastError.value!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// provider slug → 展示名（列表未加载或未知 slug 时回退 slug 本身）。
  String _providerLabel(TierhubClientState client, String slug) {
    final normalized = slug.trim();
    if (normalized.isEmpty) return '';
    for (final p in client.providers.value) {
      if (p.slug == normalized) return p.label;
    }
    return normalized;
  }

  /// 登录方式选择：多 provider 时给下拉，单 provider 或未拉到列表时只做展示。
  ///
  /// provider 名单来自服务端 `/auth/config`，客户端不内置候选，避免与服务端
  /// `config.toml [oauth.providers]` 漂移。
  Widget _providerPicker(
    AppThemePalette palette,
    TierhubClientState client,
    bool busy,
  ) {
    final providers = client.providers.value;
    final selected = client.selectedProviderSlug.value;
    final labelStyle = TextStyle(color: palette.textTertiary, fontSize: 11.5);

    if (providers.isEmpty && client.providersLoaded.value) {
      return Text(
        '服务端未配置登录方式：请在 config.toml 的 [oauth.providers] 中启用',
        style: labelStyle,
      );
    }

    if (providers.length <= 1) {
      final only = providers.isEmpty ? null : providers.first;
      return Text(
        only == null ? '登录方式：$selected（服务端默认）' : '登录方式：${only.label}',
        style: labelStyle,
      );
    }

    final hasSelected = providers.any((p) => p.slug == selected);
    return Row(
      children: [
        Text('登录方式', style: labelStyle),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: hasSelected ? selected : providers.first.slug,
          isDense: true,
          underline: const SizedBox.shrink(),
          borderRadius: BorderRadius.circular(10),
          style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
          items: <DropdownMenuItem<String>>[
            for (final p in providers)
              DropdownMenuItem<String>(
                value: p.slug,
                child: Text(p.label),
              ),
          ],
          onChanged: busy
              ? null
              : (String? value) {
                  if (value != null) client.selectProvider(value);
                },
        ),
      ],
    );
  }

  String _remainLabel(Duration d) {
    if (d.isNegative) return '已过期';
    if (d.inMinutes < 1) return '不足 1 分钟';
    if (d.inHours < 1) return '${d.inMinutes} 分钟';
    return '${d.inHours} 小时';
  }

  Widget _accountCard(AppThemePalette palette) {
    final user = _state.user.value;
    final signedIn = _state.isSignedIn;

    return _surface(
      palette,
      title: '账户',
      trailing: signedIn
          ? TextButton(
              onPressed: _state.isBusy ? null : () => _run(_state.signOut),
              style: TextButton.styleFrom(
                foregroundColor: palette.textTertiary,
                textStyle: const TextStyle(fontSize: 12),
              ),
              child: const Text('退出登录'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (signedIn) ...[
            Row(
              children: [
                Icon(Icons.person_rounded, size: 16, color: palette.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    user == null ? '未知账号' : user.label,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _kv(
              palette,
              '角色',
              (user?.role ?? '').isEmpty ? 'user' : user!.role,
            ),
            _kv(palette, '会话', '已保存（Cookie + CSRF）'),
            const SizedBox(height: 6),
            Text(
              '账户只用于签发凭据：在实例页添加账户实例时填这里登录的账号即可。',
              style: TextStyle(
                color: palette.textTertiary,
                fontSize: 11.5,
                height: 1.5,
              ),
            ),
          ] else ...[
            if (_client?.isSignedIn ?? false) ...[
              Text(
                '已通过 OAuth 客户端账号登录（见上方「客户端账号」），Web Cookie 会话未启用；'
                '下方「当前凭据」展示该客户端账号的凭据状态。',
                style: TextStyle(
                  color: palette.textTertiary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              '登录后可签发凭据，凭据会被写成普通实例文件（TOML 的 [secure_mode] 段），'
              '与手写实例同一套体系，不额外分类。',
              style: TextStyle(
                color: palette.textTertiary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton(
                  onPressed: () => _openAccount(register: false),
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.onAccent,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('登录'),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: () => _openAccount(register: true),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.textSecondary,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('注册新账号'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _credentialCard(AppThemePalette palette) {
    // 凭据优先取 OAuth 客户端账号最近一次签发结果：TierClient 走 Bearer 客户端
    // 体系，Web Cookie 会话（_state）默认不启用，只看 _state.credential 会把
    // 已登录的 OAuth 账号误显示成「未登录，没有凭据」。
    final client = _client;
    final clientSignedIn = client?.isSignedIn ?? false;
    final ensured = client?.lastEnsure.value;
    final cred = ensured?.credential ?? _state.credential.value;
    final signedIn = clientSignedIn || _state.isSignedIn;

    return _surface(
      palette,
      title: '当前凭据',
      trailing: clientSignedIn
          ? TextButton(
              onPressed: (client?.busy.value ?? false)
                  ? null
                  : () => _run(() => client!.refreshProfile(_state.ep)),
              style: TextButton.styleFrom(
                foregroundColor: palette.accent,
                textStyle: const TextStyle(fontSize: 12),
              ),
              child: const Text('同步账户'),
            )
          : signedIn
              ? TextButton(
                  onPressed: _state.isBusy ? null : () => _run(_state.renewNow),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accent,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('续期'),
                )
              : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cred == null)
            Text(
              clientSignedIn
                  ? '已登录 TierHub 账户，本设备凭据在添加「TierHub 账户」实例时按需签发。'
                  : signedIn
                      ? '本会话尚未签发凭据。凭据在添加账户实例时按需签发。'
                      : '未登录，没有凭据。',
              style: TextStyle(
                color: palette.textTertiary,
                fontSize: 12,
                height: 1.5,
              ),
            )
          else ...[
            _kv(palette, '凭据 ID', _shortId(cred.credentialId)),
            _kv(palette, '类型', cred.type),
            _kv(
              palette,
              '到期',
              cred.expiresAt == null ? '未提供' : _fmt(cred.expiresAt!),
            ),
            _kv(palette, '剩余', cred.remainingText),
          ],
        ],
      ),
    );
  }

  Widget _eventsCard(AppThemePalette palette) {
    final events = _state.events.value;

    return _surface(
      palette,
      title: '账户事件',
      trailing: Text(
        '最近 ${events.length} 条',
        style: TextStyle(color: palette.textTertiary, fontSize: 11),
      ),
      child: events.isEmpty
          ? Text(
              '暂无事件',
              style: TextStyle(color: palette.textTertiary, fontSize: 12),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final e in events.take(30))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.timeText,
                          style: TextStyle(
                            color: palette.textTertiary,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            e.message,
                            style: TextStyle(
                              color: e.isError
                                  ? palette.error
                                  : palette.textSecondary,
                              fontSize: 11.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _surface(
    AppThemePalette palette, {
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _kv(
    AppThemePalette palette,
    String key,
    String value, {
    bool mono = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              key,
              style: TextStyle(color: palette.textTertiary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
                height: 1.4,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _shortId(String id) {
    if (id.isEmpty) return '—';
    if (id.length <= 14) return id;
    return '${id.substring(0, 6)}…${id.substring(id.length - 4)}';
  }

  String _fmt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _openEndpoints() async {
    final next = await showTierhubEndpointsDialog(context, _state.ep);
    if (next == null) return;
    await _run(() => _state.saveEndpoints(next));
    // 服务地址变了：登录方式列表属于该站点，需要重新拉取。
    final client = _client;
    if (client != null) {
      await _run(() => client.loadProviders(_state.ep, force: true));
    }
    if (mounted) showAstralSnack(context, '服务地址已保存');
  }

  Future<void> _openAccount({required bool register}) async {
    final input = await showTierhubAccountDialog(context, register: register);
    if (input == null) return;
    final ok = register
        ? await _state.signUp(
            input.username,
            input.password,
            displayName: input.displayName,
          )
        : await _state.signIn(input.username, input.password);
    if (!mounted) return;
    if (ok) {
      showAstralSnack(context, register ? '注册成功，已登录' : '登录成功');
    } else {
      showAstralSnack(context, _state.lastError.value ?? '操作失败');
    }
  }
}
