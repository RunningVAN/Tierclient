// 手动校验：Android 静态 ipv4 补全逻辑（dart run test/manual_check_ipv4.dart）
// 不参与 flutter test 收集（文件名不以 _test 结尾）。
import 'package:astral/data/services/toml_config_service.dart';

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

var _failed = 0;

void check(String name, bool ok, [String? detail]) {
  print('${ok ? 'PASS' : 'FAIL'}  $name${detail == null ? '' : '  -> $detail'}');
  if (!ok) _failed++;
}

void main() {
  final svc = TomlConfigService();

  final r = svc.ensureVpnIpv4(_base, seed: 'abc-123');
  final top = r.toml.split('\n[').first;
  check('dhcp 模式触发改写', r.changed);
  check('派生地址在 10.126.126/24 内',
      r.ipv4.startsWith('10.126.126.') && r.ipv4.endsWith('/24'), r.ipv4);
  check('顶层 dhcp 已关闭', top.contains('dhcp = false'));
  check('顶层写入 ipv4', top.contains('ipv4 = "${r.ipv4}"'));
  check('保留 [network_identity]', r.toml.contains('[network_identity]'));
  check('保留 [flags]', r.toml.contains('[flags]'));
  check('保留 peer', r.toml.contains('uri = "tcp://muv.jsumc.fun:11010"'));
  check('表内 dhcp 未被篡改',
      r.toml.split('[network_identity]')[1].contains('dhcp = true'));

  final a = svc.ensureVpnIpv4(_base, seed: 'abc-123');
  final b = svc.ensureVpnIpv4(_base, seed: 'abc-123');
  check('同 seed 稳定', a.ipv4 == b.ipv4, a.ipv4);

  final again = svc.ensureVpnIpv4(r.toml, seed: 'abc-123');
  check('二次处理幂等', !again.changed && again.ipv4 == r.ipv4);
  check('二次处理文本不变', again.toml == r.toml);

  final c = svc.ensureVpnIpv4(_base, seed: 'node-a');
  final d = svc.ensureVpnIpv4(_base, seed: 'node-b');
  check('不同 seed 不同地址', c.ipv4 != d.ipv4, '${c.ipv4} vs ${d.ipv4}');

  const staticToml = '''
instance_id = "x"
dhcp = false
ipv4 = "10.126.126.77/24"

[network_identity]
network_name = "MUV"
''';
  final s = svc.ensureVpnIpv4(staticToml, seed: 'x');
  check('静态可用时不改写', !s.changed && s.ipv4 == '10.126.126.77/24');

  const mixed = '''
dhcp = true
ipv4 = "10.126.126.88/24"

[flags]
no_tun = false
''';
  final m = svc.ensureVpnIpv4(mixed, seed: 'whatever');
  final mTop = m.toml.split('\n[').first;
  check('保留已有地址只关 dhcp',
      m.changed && m.ipv4 == '10.126.126.88/24' && mTop.contains('dhcp = false'));

  final lines = r.toml.split('\n');
  final idxIpv4 = lines.indexWhere((l) => l.startsWith('ipv4 = '));
  final idxTable = lines.indexWhere((l) => l.startsWith('[network_identity]'));
  check('ipv4 位于顶层表格之前', idxIpv4 >= 0 && idxTable > idxIpv4,
      'ipv4@$idxIpv4 table@$idxTable');

  print(_failed == 0 ? '\nALL CHECKS PASSED' : '\n$_failed CHECK(S) FAILED');
}