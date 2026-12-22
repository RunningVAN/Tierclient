import 'package:astral/data/models/instance_toml_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _src = '''
instance_name = "TierClient · demo"
hostname = "demo"

[secure_mode]
local_private_key = "secret-abc"

[network_identity]
network_name = "net1"
network_secret = ""

[flags]
no_tun = true

[custom_user_section]
keep_me = "yes"

[muv]
source = "account"
account = "alice"
account_id = "u_1"
server = "https://hub.example"
api_prefix = "/api"
credential_id = "c_42"
credential_label = "账户 alice"
issued_at = "2026-12-06T03:00:00Z"
expires_at = "2026-12-13T03:00:00Z"
''';

void main() {
  test('[muv] 附加段可读可写且不破坏原生字段', () {
    final cfg = InstanceTomlConfig.fromToml(_src);
    expect(cfg.muv.isCredential, isTrue);
    expect(cfg.muv.source, MuvInstanceSource.account);
    expect(cfg.muv.account, 'alice');
    expect(cfg.muv.credentialId, 'c_42');
    expect(cfg.muv.sourceLabel, contains('alice'));

    final out = cfg.toToml();
    // ignore: avoid_print
    print('----OUT----\n$out\n----END----');
    expect(out, contains('[muv]'));
    expect(out, contains('source = "account"'));
    expect(out, contains('credential_id = "c_42"'));

    // 原生字段与未知 section 都必须原样保留
    expect(out, contains('[secure_mode]'));
    expect(out, contains('local_private_key = "secret-abc"'));
    expect(out, contains('[custom_user_section]'));
    expect(out, contains('keep_me = "yes"'));

    // 二次读写后 [muv] 与凭据仍然在（network_secret 有 'astral' 缺省语义，
    // 不参与幂等断言）
    final again = InstanceTomlConfig.fromToml(out);
    expect(again.muv.credentialId, 'c_42');
    expect(again.muv.source, MuvInstanceSource.account);
    expect(again.secureModeEnabled, isTrue);
    expect(again.localPrivateKey, 'secret-abc');
    final out2 = again.toToml();
    expect(out2, contains('[muv]'));
    expect(out2, contains('local_private_key = "secret-abc"'));
    expect(out2, contains('keep_me = "yes"'));
  });

  test('原生实例没有 [muv] 时保持原生语义', () {
    final cfg = InstanceTomlConfig.fromToml('''
instance_name = "native"

[network_identity]
network_name = "n"
network_secret = "s"
''');
    expect(cfg.muv.isEmpty, isTrue);
    expect(cfg.muv.isCredential, isFalse);
    expect(cfg.toToml(), isNot(contains('[muv]')));
  });
}
