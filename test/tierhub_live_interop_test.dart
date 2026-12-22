// TierClient ↔ 本地 TierHub 服务端契约联调测试。
//
// 需要先在本机启动 TierHub 后端（默认 http://127.0.0.1:8000），否则跳过。
// 覆盖：注册/登录 Cookie + CSRF、/me、join-params、凭据签发、TOML 生成、撤销。
import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:astral/data/tierhub/tierhub_profile_builder.dart';
import 'package:flutter_test/flutter_test.dart';

const String _serverBase = 'http://127.0.0.1:8000';

void main() {
  test('TierClient 与本地 TierHub 端到端契约', () async {
    final api = TierhubApi(LogService());
    final ep = TierhubEndpoints.defaults().copyWith(serverBaseUrl: _serverBase);

    final tag = DateTime.now().millisecondsSinceEpoch % 100000000;
    final username = 'dart$tag';
    const password = 'Passw0rd!2026';

    // 1. 注册即登录（写请求需同源 Origin + Cookie）
    final session = await api.register(
      ep,
      username: username,
      password: password,
      displayName: 'Dart Interop',
    );
    expect(session.csrfToken.isNotEmpty, isTrue, reason: '未拿到 csrf_token');
    expect(session.user.username, username);

    // 2. 会话校验
    final me = await api.me(ep);
    expect(me.username, username);

    // 3. 入网参数
    final join = await api.joinParams(ep);
    expect(join.networkName.isNotEmpty, isTrue, reason: '网络名为空');
    expect(join.peerUris.isNotEmpty, isTrue, reason: '入口节点为空');
    expect(join.peerUris.first, startsWith('tcp://'));

    // 4. 签发凭据
    final cred = await api.issueCredential(
      ep,
      csrfToken: session.csrfToken,
      type: 'node',
      label: 'tierclient-dart',
      allowRelay: false,
    );
    expect(cred.secret.isNotEmpty, isTrue);
    expect(cred.rowId.isNotEmpty, isTrue, reason: '缺少撤销用行 id');
    expect(cred.credentialId.isNotEmpty, isTrue);
    expect(cred.expiresAt, isNotNull);
    expect(cred.isExpired, isFalse);

    // 5. 生成可直接启动的 TOML（凭据模式：不写 network_secret）
    final profile = const TierhubProfileBuilder().build(
      endpoints: ep.copyWith(peerUris: join.peerUris),
      credential: cred,
    );
    expect(profile.networkName, join.networkName);
    expect(profile.toml.contains('network_name'), isTrue);
    expect(profile.toml.contains(cred.secret), isTrue);
    expect(profile.toml.contains(join.peerUris.first), isTrue);
    expect(profile.toml.contains('network_secret'), isFalse);

    // 6. 撤销 + 注销
    await api.revokeCredential(ep, csrfToken: session.csrfToken, rowId: cred.rowId);
    await api.logout(ep, session.csrfToken);

    // 7. 注销后会话应失效
    await expectLater(
      api.me(ep),
      throwsA(
        predicate((e) => e is TierhubApiException && e.isUnauthorized),
      ),
    );
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('TierClient 错误路径：无 CSRF 的写请求被拒', () async {
    final api = TierhubApi(LogService());
    final ep = TierhubEndpoints.defaults().copyWith(serverBaseUrl: _serverBase);
    final tag = DateTime.now().millisecondsSinceEpoch % 100000000;
    final session = await api.register(
      ep,
      username: 'dartcsrf$tag',
      password: 'Passw0rd!2026',
    );
    await expectLater(
      api.issueCredential(
        ep,
        csrfToken: '',
        type: 'node',
        label: 'no-csrf',
        allowRelay: false,
      ),
      throwsA(predicate((e) => e is TierhubApiException && e.statusCode == 403)),
    );
    await api.logout(ep, session.csrfToken);
  }, timeout: const Timeout(Duration(seconds: 120)));
}
