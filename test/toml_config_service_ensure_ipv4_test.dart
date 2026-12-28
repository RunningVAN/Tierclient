import 'package:astral/data/services/toml_config_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _base = '''
instance_id = "abc-123"
instance_name = "muv"
dhcp = true
listeners = []

[network_identity]
network_name = "MUV"
network_secret = ""
dhcp = true

[[peer]]
uri = "tcp://muv.jsumc.fun:11010"

[flags]
default_protocol = "tcp"
no_tun = false
''';

void main() {
  final svc = TomlConfigService();

  test('dhcp 模式下补齐静态 ipv4 并关闭顶层 dhcp', () {
    final r = svc.ensureVpnIpv4(_base, seed: 'abc-123');
    expect(r.changed, isTrue);
    expect(r.ipv4, startsWith('10.126.126.'));
    expect(r.ipv4, endsWith('/24'));

    final top = r.toml.split('\n[').first;
    expect(top, contains('dhcp = false'));
    expect(top, contains('ipv4 = "${r.ipv4}"'));
    // [network_identity] 里的 dhcp 不应被改动
    expect(r.toml, contains('[network_identity]'));
    expect(r.toml, contains('[flags]'));
    expect(r.toml, contains('uri = "tcp://muv.jsumc.fun:11010"'));
  });

  test('同一 seed 结果稳定，且二次处理不再变更', () {
    final a = svc.ensureVpnIpv4(_base, seed: 'abc-123');
    final b = svc.ensureVpnIpv4(_base, seed: 'abc-123');
    expect(a.ipv4, b.ipv4);

    final again = svc.ensureVpnIpv4(a.toml, seed: 'abc-123');
    expect(again.changed, isFalse);
    expect(again.ipv4, a.ipv4);
    expect(again.toml, a.toml);
  });

  test('不同 seed 派生出不同地址', () {
    final a = svc.ensureVpnIpv4(_base, seed: 'node-a');
    final b = svc.ensureVpnIpv4(_base, seed: 'node-b');
    expect(a.ipv4 == b.ipv4, isFalse);
  });

  test('已有可用静态 ipv4 且 dhcp 关闭时原样返回', () {
    const staticToml = '''
instance_id = "x"
dhcp = false
ipv4 = "10.126.126.77/24"

[network_identity]
network_name = "MUV"
''';
    final r = svc.ensureVpnIpv4(staticToml, seed: 'x');
    expect(r.changed, isFalse);
    expect(r.ipv4, '10.126.126.77/24');
    expect(r.toml, staticToml);
  });

  test('dhcp 开着但已有静态 ipv4 时保留该地址，只关 dhcp', () {
    const t = '''
dhcp = true
ipv4 = "10.126.126.88/24"

[flags]
no_tun = false
''';
    final r = svc.ensureVpnIpv4(t, seed: 'whatever');
    expect(r.changed, isTrue);
    expect(r.ipv4, '10.126.126.88/24');
    final top = r.toml.split('\n[').first;
    expect(top, contains('dhcp = false'));
    expect(top, contains('ipv4 = "10.126.126.88/24"'));
  });

  test('没有 ipv4 行时插入到顶层且不破坏后续表', () {
    final r = svc.ensureVpnIpv4(_base, seed: 'abc-123');
    final lines = r.toml.split('\n');
    final idxIpv4 = lines.indexWhere((l) => l.startsWith('ipv4 = '));
    final idxTable = lines.indexWhere((l) => l.startsWith('[network_identity]'));
    expect(idxIpv4, isNonNegative);
    expect(idxTable, isNonNegative);
    expect(idxIpv4 < idxTable, isTrue);
  });
}