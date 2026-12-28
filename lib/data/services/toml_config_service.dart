/// TOML 默认模板与轻量读取。
library;
import 'package:astral/data/models/instance_toml_config.dart';

class TomlConfigService {
  String defaultToml() => InstanceTomlConfig.defaults().toToml();

  /// 顶层 `instance_id = "..."`。
  String? readInstanceId(String input) {
    final match = RegExp(
      r'''^\s*(?!#)instance_id\s*=\s*"([^"\n]*)"''',
      multiLine: true,
    ).firstMatch(input);
    final value = match?.group(1)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// 顶层 `ipv4 = "x.x.x.x/n"`（Android VpnService 用）。
  String? readIpv4(String input) {
    try {
      final cfg = InstanceTomlConfig.fromToml(input);
      if (cfg.dhcp) return null;
      final ip = cfg.ipv4.trim();
      return ip.isEmpty ? null : ip;
    } catch (_) {
      final match = RegExp(
        r'''^\s*(?!#)ipv4\s*=\s*"([^"\n]*)"''',
        multiLine: true,
      ).firstMatch(input);
      final value = match?.group(1)?.trim();
      return (value == null || value.isEmpty) ? null : value;
    }
  }

  /// Android VpnService 只认顶层静态 `ipv4`：`dhcp = true` 时拿不到地址，
  /// 也就无法建立系统 VPN。
  ///
  /// 这里按 [seed]（实例 id 或配置路径）稳定派生一个同网段地址，并在 TOML 里
  /// 关闭 dhcp，让「运行配置」和「VPN 地址」保持一致。
  /// 已经可用（静态 ipv4 且 dhcp 关）时原样返回，[changed] 为 false。
  ({String toml, String ipv4, bool changed}) ensureVpnIpv4(
    String input, {
    required String seed,
  }) {
    final end = _topLevelEnd(input);
    final top = input.substring(0, end);
    final tail = input.substring(end);

    final ipRe = RegExp(
      r'''^([ \t]*)(ipv4[ \t]*=[ \t]*)"([^"\n]*)"''',
      multiLine: true,
    );
    final dhcpRe = RegExp(
      r'''^[ \t]*dhcp[ \t]*=[ \t]*(true|false)''',
      multiLine: true,
    );

    final ipMatch = ipRe.firstMatch(top);
    final dhcpMatch = dhcpRe.firstMatch(top);

    var currentIp = ipMatch?.group(3)?.trim() ?? '';
    if (currentIp.isEmpty) {
      // 兜底：文件布局不规整时退回整篇匹配。
      currentIp = readIpv4(input) ?? '';
    }
    final dhcpOn = dhcpMatch == null ? false : dhcpMatch.group(1) == 'true';
    final usable = _usableIpv4(currentIp);

    if (usable && !dhcpOn) {
      return (toml: input, ipv4: currentIp, changed: false);
    }

    final derived = usable
        ? currentIp
        : _deriveIpv4(seed, _prefixOf(currentIp) ?? '10.126.126');

    var topText = top;
    if (dhcpOn) {
      topText = topText.replaceFirstMapped(
        RegExp(r'''^[ \t]*dhcp[ \t]*=[ \t]*true''', multiLine: true),
        (_) => 'dhcp = false',
      );
    }
    if (ipMatch != null) {
      topText = topText.replaceFirstMapped(
        ipRe,
        (m) => '${m.group(1)}${m.group(2)}"$derived"',
      );
    } else {
      final needsNewline = topText.isNotEmpty && !topText.endsWith('\n');
      topText = '$topText${needsNewline ? '\n' : ''}ipv4 = "$derived"\n';
    }

    return (toml: '$topText$tail', ipv4: derived, changed: true);
  }

  /// 顶层（第一个 `[table]` 之前）结束位置。
  int _topLevelEnd(String input) {
    final m = RegExp(r'''^[ \t]*\[[^\]]*\]''', multiLine: true).firstMatch(input);
    return m == null ? input.length : m.start;
  }

  bool _usableIpv4(String raw) {
    final ip = raw.split('/').first.trim();
    if (ip.isEmpty || ip == '0.0.0.0') return false;
    return ip.split('.').length == 4;
  }

  /// 取 `a.b.c` 前缀；非法或 0 开头返回 null。
  String? _prefixOf(String raw) {
    final ip = raw.split('/').first.trim();
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    if (parts[0].isEmpty || parts[0] == '0') return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }

  /// 稳定派生主机位（100..239），避开 .1 与常见的 .122。
  String _deriveIpv4(String seed, String prefix) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    var host = 100 + (h % 140);
    if (host == 122) host = 123;
    return '$prefix.$host/24';
  }
}
