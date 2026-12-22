// TierHub 账户面板 GUI 契约测试。
//
// 目的：把「窗口里到底显示什么、按钮能不能点」变成可回归的断言，
// 而不是只测逻辑层返回值。全部用 fake api/store 驱动 TierhubState，
// 不连真实后端、不落盘。
//
// 注意：bootstrap 会挂一个 30s 周期 Timer，测试必须在体内销毁，
// 否则 flutter_test 会在用例结束时判定 "A Timer is still pending"。

import 'dart:io';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/state/tierhub_state.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:astral/data/tierhub/tierhub_store.dart';
import 'package:astral/di.dart';
import 'package:astral/ui/pages/tierhub_account_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore implements TierhubStore {
  _FakeStore({TierhubPersistedConfig? config})
      : config = config ??
            TierhubPersistedConfig(endpoints: TierhubEndpoints.defaults());

  TierhubPersistedConfig config;
  int clearCount = 0;
  int saveCount = 0;

  @override
  Future<File> configFile() async =>
      File('${Directory.systemTemp.path}${Platform.pathSeparator}unused.json');

  @override
  Future<TierhubPersistedConfig> load() async => config;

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
  Object? meError;
  int meCalls = 0;
  int logoutCalls = 0;
  int joinParamsCalls = 0;

  String? _cookieValue;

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

  int loginCalls = 0;
  int registerCalls = 0;
  String lastLoginName = '';
  String lastRegisterName = '';
  Object? loginError;
  Object? registerError;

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
  }) async {
    registerCalls += 1;
    lastRegisterName = username;
    final err = registerError;
    if (err != null) throw err;
    return TierhubSession(
      user: user,
      csrfToken: 'csrf-token',
      sessionCookie: 'cookie-value',
    );
  }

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
  }) async =>
      throw UnimplementedError('GUI 测试不签发凭据');

  @override
  Future<void> revokeCredential(
    TierhubEndpoints ep, {
    required String csrfToken,
    required String rowId,
  }) async {}
}

TierhubSession _session(_FakeApi api) => TierhubSession(
      user: api.user,
      csrfToken: 'csrf-token',
      sessionCookie: 'cookie-value',
    );

TierhubPersistedConfig _signedInConfig(_FakeApi api) => TierhubPersistedConfig(
      endpoints: TierhubEndpoints.defaults(),
      session: _session(api),
    );

TierhubCredential _credential() => TierhubCredential(
      rowId: 'row-abcdef123456789',
      credentialId: 'th-bb119e61aabbccdd',
      secret: 'c2VjcmV0LXNlY3JldC1zZWNyZXQ=',
      issuedAt: DateTime(2026, 12, 13, 10, 0),
      expiresAt: DateTime(2026, 12, 20, 10, 0),
      type: 'node',
      label: 'TierClient 本机',
      networkName: 'tierhub',
    );

typedef _PanelBody = Future<void> Function(
  WidgetTester tester,
  TierhubState state,
  _FakeApi api,
  _FakeStore store,
);

/// 挂载面板 → 运行用例 → 无条件销毁（Timer 必须在这里收掉）。
void _panelTest(
  String description,
  _PanelBody body, {
  bool signedIn = false,
  void Function(_FakeApi api)? setup,
}) {
  testWidgets(description, (tester) async {
    final api = _FakeApi();
    setup?.call(api);
    final store = _FakeStore(config: signedIn ? _signedInConfig(api) : null);
    final state = TierhubState(api: api, store: store, log: LogService());

    getIt.registerSingleton<TierhubState>(state);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: const TierhubAccountPanel())),
    );
    // bootstrap 是异步的：先放行 microtask，再给一帧渲染。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    try {
      await body(tester, state, api, store);
    } finally {
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await getIt.reset();
    }
  });
}

void main() {
  _panelTest('未登录：显示登录入口、不显示退出登录', (tester, state, api, store) async {
    expect(find.text('TierHub 账户'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '登录'), findsOneWidget);
    expect(find.text('注册新账号'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);
    expect(find.text('未登录，没有凭据。'), findsOneWidget);
    // 端点地址要在界面上可见，方便排错。
    expect(find.textContaining('http'), findsWidgets);
  });

  _panelTest('未登录：账户事件卡展示启动事件', (tester, state, api, store) async {
    expect(find.text('账户事件'), findsOneWidget);
    expect(find.text('未登录 TierHub'), findsOneWidget);
    expect(find.text('暂无事件'), findsNothing);
  });

  _panelTest(
    '已登录：展示账号标识、角色与退出入口',
    (tester, state, api, store) async {
      expect(find.text('小艾'), findsOneWidget);
      expect(find.text('角色'), findsOneWidget);
      expect(find.text('user'), findsOneWidget);
      expect(find.text('会话'), findsOneWidget);
      expect(find.text('已保存（Cookie + CSRF）'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(find.text('续期'), findsOneWidget);
      expect(find.text('本会话尚未签发凭据。凭据在添加账户实例时按需签发。'), findsOneWidget);
      // 启动只做恢复，不自动入网。
      expect(api.meCalls, greaterThanOrEqualTo(1));
    },
    signedIn: true,
  );

  _panelTest(
    '已登录且有凭据：凭据卡展示 ID、类型、到期、剩余',
    (tester, state, api, store) async {
      state.credential.value = _credential();
      await tester.pump();

      expect(find.text('当前凭据'), findsOneWidget);
      expect(find.text('凭据 ID'), findsOneWidget);
      // 长 ID 走截断展示：前 6 位 + …
      expect(find.textContaining('th-bb1'), findsOneWidget);
      expect(find.text('类型'), findsOneWidget);
      expect(find.text('node'), findsOneWidget);
      expect(find.text('到期'), findsOneWidget);
      expect(find.text('2026-12-20 10:00'), findsOneWidget);
      expect(find.text('剩余'), findsOneWidget);
    },
    signedIn: true,
  );

  _panelTest(
    '忙碌态：退出登录与续期按钮不可点',
    (tester, state, api, store) async {
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '退出登录'))
            .onPressed,
        isNotNull,
      );

      state.phase.value = TierhubPhase.issuing;
      await tester.pump();

      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '退出登录'))
            .onPressed,
        isNull,
      );
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, '续期')).onPressed,
        isNull,
      );
    },
    signedIn: true,
  );

  _panelTest(
    '会话失效（/me 401）：界面回落到未登录并给出提示',
    (tester, state, api, store) async {
      expect(find.text('登录态已失效，请重新登录'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '登录'), findsOneWidget);
      expect(find.text('退出登录'), findsNothing);
      expect(find.text('未登录，没有凭据。'), findsOneWidget);
      expect(store.clearCount, greaterThanOrEqualTo(1));
    },
    signedIn: true,
    setup: (api) => api.meError =
        TierhubApiException('unauthorized', statusCode: 401),
  );

  _panelTest('点击「登录」弹出登录对话框，空提交给出校验提示',
      (tester, state, api, store) async {
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await tester.pumpAndSettle();

    expect(find.text('登录 TierHub'), findsOneWidget);
    expect(find.text('账号'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);

    // 弹窗打开后页面里也有一个「登录」按钮，必须限定在对话框内点击。
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, '登录'),
    ));
    await tester.pump();

    expect(find.text('账号与密码不能为空'), findsOneWidget);
    expect(find.text('登录 TierHub'), findsOneWidget);
  });

  _panelTest('点击「注册新账号」弹出注册对话框并多出显示名字段',
      (tester, state, api, store) async {
    await tester.tap(find.text('注册新账号'));
    await tester.pumpAndSettle();

    expect(find.text('注册 TierHub 账号'), findsOneWidget);
    expect(find.text('显示名（可选）'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '注册并登录'), findsOneWidget);
  });

  _panelTest(
    '退出登录后界面回到未登录态',
    (tester, state, api, store) async {
      expect(find.text('退出登录'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, '退出登录'));
      await tester.pumpAndSettle();

      expect(api.logoutCalls, 1);
      expect(find.text('退出登录'), findsNothing);
      expect(find.widgetWithText(FilledButton, '登录'), findsOneWidget);
      expect(find.text('已退出登录'), findsOneWidget);
      expect(store.clearCount, greaterThanOrEqualTo(1));
    },
    signedIn: true,
  );

  _panelTest(
    '登录成功：弹窗提交后切到已登录并提示',
    (tester, state, api, store) async {
      await tester.tap(find.widgetWithText(FilledButton, '登录'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), ' alice ');
      await tester.enterText(fields.at(1), 'secret');

      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, '登录'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 账号做了 trim，不应把空格带给后端。
      expect(api.loginCalls, 1);
      expect(api.lastLoginName, 'alice');
      expect(find.text('登录成功'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(find.text('小艾'), findsOneWidget);
      expect(store.saveCount, greaterThanOrEqualTo(1));
      // 登录后不应残留错误态。
      expect(state.lastError.value, isNull);
    },
  );

  _panelTest(
    '登录失败：错误文案回到界面上，仍停留未登录',
    (tester, state, api, store) async {
      await tester.tap(find.widgetWithText(FilledButton, '登录'));
      await tester.pumpAndSettle();

      api.loginError = TierhubApiException(
        '用户名或密码错误',
        statusCode: 401,
        code: 'bad_credentials',
      );

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'alice');
      await tester.enterText(fields.at(1), 'wrong');

      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, '登录'),
      ));
      // 等登录弹窗完全退场，避免页面按钮与退场中的弹窗按钮同时命中。
      await tester.pumpAndSettle();

      expect(find.text('HTTP 401: 用户名或密码错误'), findsOneWidget);
      expect(find.text('退出登录'), findsNothing);
      expect(find.widgetWithText(FilledButton, '登录'), findsOneWidget);
      expect(store.saveCount, 0);
    },
  );

  _panelTest(
    '注册成功：显示名字段参与提交并提示注册成功',
    (tester, state, api, store) async {
      await tester.tap(find.text('注册新账号'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), 'bob');
      await tester.enterText(fields.at(1), 'secret');
      await tester.enterText(fields.at(2), '小波');

      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, '注册并登录'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(api.registerCalls, 1);
      expect(api.lastRegisterName, 'bob');
      expect(find.text('注册成功，已登录'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
    },
  );

  _panelTest(
    '服务地址对话框：取消不写盘',
    (tester, state, api, store) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final before = state.ep;
      await tester.tap(find.text('服务地址'));
      await tester.pumpAndSettle();

      expect(find.text('恢复默认'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      expect(store.saveCount, 0);
      expect(find.text('服务地址已保存'), findsNothing);
      // 配置对象内容未变。
      expect(state.ep.serverBaseUrl, before.serverBaseUrl);
    },
  );

  _panelTest(
    '服务地址对话框：保存后提示并落盘',
    (tester, state, api, store) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.tap(find.text('服务地址'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('服务地址已保存'), findsOneWidget);
      expect(store.saveCount, 1);
    },
  );
}
