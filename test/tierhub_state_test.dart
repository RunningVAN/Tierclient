// TierhubState 状态机契约测试（不涉及界面）。
//
// 与 tierhub_account_panel_gui_test.dart 分工：
// - 那个文件断言「界面显示什么、按钮能不能点」；
// - 本文件断言「状态怎么变、什么时候撤销旧凭据、什么时候丢登录态」，
//   是 GUI 表现的上游依据，出错时能一眼分清是逻辑问题还是渲染问题。
//
// 全部用 fake api/store 驱动，不连真实后端、不落盘。
// bootstrap 会挂 30s 周期 Timer，因此用 testWidgets 以便控制时间并保证 dispose。

import 'dart:io';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/state/tierhub_state.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:astral/data/tierhub/tierhub_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore implements TierhubStore {
  _FakeStore({TierhubPersistedConfig? config})
      : config = config ??
            TierhubPersistedConfig(endpoints: TierhubEndpoints.defaults());

  TierhubPersistedConfig config;
  int loadCount = 0;
  int saveCount = 0;
  int clearCount = 0;

  @override
  Future<File> configFile() async =>
      File('${Directory.systemTemp.path}${Platform.pathSeparator}unused.json');

  @override
  Future<TierhubPersistedConfig> load() async {
    loadCount += 1;
    return config;
  }

  @override
  Future<String> readRaw() async => '';

  @override
  Future<void> writeRaw(String text) async {}

  @override
  Future<void> save({
    required TierhubEndpoints endpoints,
    TierhubSession? session,
  }) async {
    saveCount += 1;
    config = TierhubPersistedConfig(endpoints: endpoints, session: session);
  }

  @override
  Future<void> clearSession() async {
    clearCount += 1;
    config = TierhubPersistedConfig(endpoints: config.endpoints);
  }
}

class _FakeApi implements TierhubApi {
  TierhubUser user = const TierhubUser(
    id: 'u-1',
    username: 'alice',
    displayName: '小艾',
    role: 'user',
  );

  String? _cookieValue;
  int loginCalls = 0;
  int meCalls = 0;
  int logoutCalls = 0;
  int joinParamsCalls = 0;
  int issueCalls = 0;
  String lastLoginName = '';
  Object? loginError;
  Object? meError;
  Object? issueError;
  TierhubCredential? nextCredential;
  final List<String> revokedRowIds = <String>[];

  @override
  String? get cookie => _cookieValue;

  @override
  void restoreCookie(String? value) {
    _cookieValue = value;
  }

  @override
  void clearCookie() {
    _cookieValue = null;
  }

  @override
  Future<TierhubSession> login(
    TierhubEndpoints ep, {
    required String username,
    required String password,
  }) async {
    loginCalls += 1;
    lastLoginName = username;
    final err = loginError;
    if (err != null) throw err;
    return TierhubSession(
      user: user,
      csrfToken: 'csrf-token',
      sessionCookie: 'cookie-value',
    );
  }

  @override
  Future<TierhubSession> register(
    TierhubEndpoints ep, {
    required String username,
    required String password,
    String displayName = '',
  }) async =>
      TierhubSession(
        user: user,
        csrfToken: 'csrf-token',
        sessionCookie: 'cookie-value',
      );

  @override
  Future<TierhubUser> me(TierhubEndpoints ep) async {
    meCalls += 1;
    final err = meError;
    if (err != null) throw err;
    return user;
  }

  @override
  Future<void> logout(TierhubEndpoints ep, String csrfToken) async {
    logoutCalls += 1;
  }

  @override
  Future<TierhubJoinParams> joinParams(TierhubEndpoints ep) async {
    joinParamsCalls += 1;
    return const TierhubJoinParams(
      networkName: 'tierhub',
      peerUris: <String>['quic://127.0.0.1:11010'],
    );
  }

  @override
  Future<TierhubCredential> issueCredential(
    TierhubEndpoints ep, {
    required String csrfToken,
    required String type,
    required String label,
    required bool allowRelay,
  }) async {
    issueCalls += 1;
    final err = issueError;
    if (err != null) throw err;
    return nextCredential ?? _credential(rowId: 'row-$issueCalls');
  }

  @override
  Future<void> revokeCredential(
    TierhubEndpoints ep, {
    required String csrfToken,
    required String rowId,
  }) async {
    revokedRowIds.add(rowId);
  }
}

TierhubCredential _credential({
  required String rowId,
  DateTime? expiresAt,
  TierhubCredentialSource source = TierhubCredentialSource.auto,
  String type = 'node',
}) =>
    TierhubCredential(
      rowId: rowId,
      credentialId: 'th-$rowId',
      secret: 'c2VjcmV0LXNlY3JldC1zZWNyZXQ=',
      issuedAt: DateTime(2026, 12, 13, 10, 0),
      expiresAt: expiresAt ?? DateTime.now().add(const Duration(days: 7)),
      source: source,
      type: type,
      label: 'TierClient 本机',
      networkName: 'tierhub',
    );

TierhubSession _session(TierhubUser user) => TierhubSession(
      user: user,
      csrfToken: 'csrf-token',
      sessionCookie: 'cookie-value',
    );

TierhubPersistedConfig _signedIn(
  TierhubUser user, {
  bool revokeOnExit = false,
}) =>
    TierhubPersistedConfig(
      endpoints: TierhubEndpoints(revokeOnExit: revokeOnExit),
      session: _session(user),
    );

/// 建 state → bootstrap → 跑用例 → 无条件 dispose，顺手把 unawaited 任务跑完。
Future<void> _withState(
  WidgetTester tester,
  Future<void> Function(TierhubState state, _FakeApi api, _FakeStore store) body, {
  TierhubPersistedConfig? config,
}) async {
  final api = _FakeApi();
  final resolved = config == null
      ? null
      : (config.session == null
          ? config
          : TierhubPersistedConfig(
              endpoints: config.endpoints,
              session: _session(api.user),
            ));
  final store = _FakeStore(config: resolved);
  final state = TierhubState(api: api, store: store, log: LogService());
  try {
    await state.bootstrap();
    await tester.pump();
    await body(state, api, store);
    // 放行 signIn 之后的 joinParams、撤销旧凭据等 unawaited 分支。
    await tester.pump();
  } finally {
    state.dispose();
  }
}

bool _hasEvent(TierhubState state, String message, {bool? isError}) {
  return state.events.value.any(
    (e) => e.message == message && (isError == null || e.isError == isError),
  );
}

bool _hasEventContaining(
  TierhubState state,
  String fragment, {
  bool? isError,
}) {
  return state.events.value.any(
    (e) => e.message.contains(fragment) && (isError == null || e.isError == isError),
  );
}

void main() {
  testWidgets('bootstrap：无会话时只记一条未登录事件', (tester) async {
    await _withState(tester, (state, api, store) async {
      expect(state.isSignedIn, isFalse);
      expect(state.ep.serverBaseUrl, TierhubEndpoints.defaultServerBaseUrl);
      expect(state.events.value.length, 1);
      expect(state.events.value.first.message, '未登录 TierHub');
      // 没会话就不该去校验 /me。
      expect(api.meCalls, 0);
    });
  });

  testWidgets('bootstrap：有会话时恢复登录态并后台刷新资料', (tester) async {
    await _withState(
      tester,
      (state, api, store) async {
        expect(state.isSignedIn, isTrue);
        expect(state.user.value?.displayName, '小艾');
        // 恢复登录必须回填 cookie，否则后续请求都会 401。
        expect(api.cookie, 'cookie-value');
        expect(_hasEvent(state, '已恢复登录：小艾'), isTrue);
        expect(api.meCalls, 1);
      },
      config: _signedIn(const TierhubUser(id: 'u-1', username: 'alice')),
    );
  });

  testWidgets('bootstrap：重复调用不会重复拉资料', (tester) async {
    await _withState(
      tester,
      (state, api, store) async {
        await state.bootstrap();
        await tester.pump();
        expect(store.loadCount, 1);
        expect(api.meCalls, 1);
      },
      config: _signedIn(const TierhubUser(id: 'u-1', username: 'alice')),
    );
  });

  testWidgets('登录：空账号或空密码直接拒绝，不发请求', (tester) async {
    await _withState(tester, (state, api, store) async {
      expect(await state.signIn('', 'pw'), isFalse);
      expect(await state.signIn('alice', ''), isFalse);
      expect(await state.signIn('   ', 'pw'), isFalse);
      expect(state.lastError.value, '账号与密码不能为空');
      expect(api.loginCalls, 0);
      expect(state.isSignedIn, isFalse);
    });
  });

  testWidgets('登录成功：账号 trim、落盘、拉入网参数', (tester) async {
    await _withState(tester, (state, api, store) async {
      final ok = await state.signIn(' alice ', 'pw');

      expect(ok, isTrue);
      expect(api.lastLoginName, 'alice');
      expect(state.isSignedIn, isTrue);
      expect(store.saveCount, 1);
      expect(store.config.session, isNotNull);
      expect(state.lastError.value, isNull);
      expect(_hasEvent(state, '登录成功：小艾'), isTrue);

      await tester.pump();
      expect(api.joinParamsCalls, 1);
      expect(state.serverNetworkName.value, 'tierhub');
      expect(state.serverPeerUris.value, contains('quic://127.0.0.1:11010'));
    });
  });

  testWidgets('登录失败：错误进 lastError、phase 置 failed、不落盘', (tester) async {
    await _withState(tester, (state, api, store) async {
      api.loginError = TierhubApiException(
        '用户名或密码错误',
        statusCode: 401,
        code: 'bad_credentials',
      );

      final ok = await state.signIn('alice', 'wrong');

      expect(ok, isFalse);
      expect(state.lastError.value, 'HTTP 401: 用户名或密码错误');
      expect(state.phase.value, TierhubPhase.failed);
      expect(state.isSignedIn, isFalse);
      expect(store.saveCount, 0);
      expect(_hasEventContaining(state, '登录失败', isError: true), isTrue);
    });
  });

  testWidgets('会话失效（/me 401）：清 cookie、清会话、提示重新登录', (tester) async {
    await _withState(
      tester,
      (state, api, store) async {
        api.meError = TierhubApiException(
          'unauthorized',
          statusCode: 401,
          code: 'unauthorized',
        );

        await state.refreshProfile();
        await tester.pump();

        expect(state.isSignedIn, isFalse);
        expect(api.cookie, isNull);
        expect(store.clearCount, 1);
        expect(_hasEvent(state, '登录态已失效，请重新登录', isError: true), isTrue);
      },
      config: _signedIn(const TierhubUser(id: 'u-1', username: 'alice')),
    );
  });

  testWidgets('退出登录：invokeRevokeOnExit 时撤销自动凭据并注销会话', (tester) async {
    await _withState(
      tester,
      (state, api, store) async {
        await state.signIn('alice', 'pw');
        api.nextCredential = _credential(rowId: 'row-auto');
        await state.renewNow();
        expect(state.credential.value?.rowId, 'row-auto');

        await state.signOut();
        await tester.pump();

        expect(api.revokedRowIds, <String>['row-auto']);
        expect(api.logoutCalls, 1);
        expect(api.cookie, isNull);
        expect(state.isSignedIn, isFalse);
        expect(state.credential.value, isNull);
        expect(store.clearCount, 1);
        expect(_hasEvent(state, '已退出登录'), isTrue);
      },
      config: _signedIn(
        const TierhubUser(id: 'u-1', username: 'alice'),
        revokeOnExit: true,
      ),
    );
  });

  testWidgets('退出登录：未开启 revokeOnExit 时保留服务端凭据', (tester) async {
    await _withState(tester, (state, api, store) async {
      await state.signIn('alice', 'pw');
      api.nextCredential = _credential(rowId: 'row-keep');
      await state.renewNow();

      await state.signOut();
      await tester.pump();

      expect(api.revokedRowIds, isEmpty);
      expect(api.logoutCalls, 1);
      expect(state.credential.value, isNull);
    });
  });

  testWidgets('续期：未登录只记错误事件，不发申请', (tester) async {
    await _withState(tester, (state, api, store) async {
      await state.renewNow();
      await tester.pump();

      expect(api.issueCalls, 0);
      expect(_hasEvent(state, '未登录 TierHub，无法续期', isError: true), isTrue);
      expect(state.credential.value, isNull);
    });
  });

  testWidgets('续期：新凭据生效后才撤销旧凭据', (tester) async {
    await _withState(tester, (state, api, store) async {
      await state.signIn('alice', 'pw');

      api.nextCredential = _credential(rowId: 'row-old');
      await state.renewNow();
      expect(state.credential.value?.rowId, 'row-old');
      expect(api.revokedRowIds, isEmpty);
      // 签发成功必须退出 issuing 态，否则界面上「续期」「退出登录」永久置灰。
      expect(state.phase.value, TierhubPhase.idle);
      expect(state.isBusy, isFalse);

      api.nextCredential = _credential(rowId: 'row-new');
      await state.renewNow();
      await tester.pump();

      expect(state.credential.value?.rowId, 'row-new');
      expect(api.revokedRowIds, <String>['row-old']);
    });
  });

  testWidgets('续期失败（配额用尽）：旧凭据保留、错误可见', (tester) async {
    await _withState(tester, (state, api, store) async {
      await state.signIn('alice', 'pw');
      api.nextCredential = _credential(rowId: 'row-old');
      await state.renewNow();

      // 第二次签发被配额挡住：旧凭据必须继续可用，且不能被撤销。
      api.issueError = TierhubApiException(
        'node 类型凭证数量已达配额（5/5）',
        statusCode: 403,
        code: 'quota_exceeded',
      );
      await state.renewNow();
      await tester.pump();

      expect(state.credential.value?.rowId, 'row-old');
      expect(api.revokedRowIds, isEmpty);
      expect(state.phase.value, TierhubPhase.failed);
      // 界面直接把 lastError 显示给用户，文案必须能看出是配额问题而不是网络故障。
      expect(state.lastError.value, contains('403'));
      expect(state.lastError.value, contains('配额'));
      expect(_hasEventContaining(state, '申请凭据失败', isError: true), isTrue);
    });
  });

  testWidgets('周期检查：自动凭据过期后给出错误事件', (tester) async {
    await _withState(tester, (state, api, store) async {
      await state.signIn('alice', 'pw');
      api.nextCredential = _credential(
        rowId: 'row-expired',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      await state.renewNow();
      expect(state.hasUsableAutoCredential, isFalse);

      await tester.pump(const Duration(seconds: 31));

      expect(_hasEvent(state, '凭据已到期，请重新连接', isError: true), isTrue);
    });
  });
}
