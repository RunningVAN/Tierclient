import 'dart:convert';

import 'package:astral/data/tierhub/tierhub_client_models.dart';
import 'package:astral/data/tierhub/tierhub_client_toml.dart';
import 'package:astral/data/tierhub/tierhub_secure_key.dart';
import 'package:flutter_test/flutter_test.dart';

const _toml = '''
instance_name = "TierClient · demo"
hostname = "demo"
[network_identity]
network_name = "tierhub"
network_secret = ""
local_private_key = "OLD_PRIVATE"
local_public_key = "OLD_PUBLIC"
''';

void main() {
  group('applyCredentialToToml', () {
    test('替换私钥并同步推导公钥', () {
      final secret = base64Url.encode(List<int>.filled(32, 7));
      final out = applyCredentialToToml(_toml, secret);

      expect(out, contains('local_private_key = "$secret"'));
      expect(
        out,
        contains(
          'local_public_key = "${TierhubSecureKey.publicKeyBase64(secret)}"',
        ),
      );
      expect(out, isNot(contains('OLD_PRIVATE')));
      expect(out, isNot(contains('OLD_PUBLIC')));
    });

    test('空凭据不改写配置', () {
      expect(applyCredentialToToml(_toml, '   '), _toml);
    });

    test('缺少密钥行时保持原样', () {
      const plain = 'instance_name = "x"\n';
      expect(applyCredentialToToml(plain, base64Url.encode(List<int>.filled(32, 9))), plain);
      // 非法凭据同样不得改写配置
      expect(applyCredentialToToml(_toml, 'not-base64'), _toml);
    });
  });

  group('TierhubClientSession', () {
    test('json 往返保持令牌与过期时间', () {
      final issued = DateTime.now().toUtc();
      final session = TierhubClientSession(
        clientId: '7',
        clientName: 'tierclient',
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: issued.add(const Duration(hours: 1)),
        savedAt: issued,
      );

      final back = TierhubClientSession.fromJson(session.toJson());
      expect(back, isNotNull);
      expect(back!.clientId, '7');
      expect(back.accessToken, 'access');
      expect(back.refreshToken, 'refresh');
      expect(back.hasRefreshToken, isTrue);
      expect(back.isFresh(), isTrue);
      expect(back.debugLabel, isNot(contains('refresh')));
      final expired = TierhubClientSession(
        clientId: '7',
        clientName: 'tierclient',
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.utc(2020),
        savedAt: issued,
      );
      expect(expired.isFresh(), isFalse);
    });
  });
}
