import 'package:astral/data/tierhub/tierhub_secure_key.dart';

/// 把 TierHub 客户端凭据写进 EasyTier 实例 TOML。
///
/// TierClient 的「自动凭据」实例使用 X25519 密钥对入网：
/// - `local_private_key` = 服务端下发的凭据明文；
/// - `local_public_key`  = 由私钥推导的公钥（服务端白名单按公钥放行）。
///
/// 连接前自动续期拿到新凭据后，必须同时改写这两行，否则旧公钥仍会被
/// 服务端拒绝或与新私钥不匹配。
String applyCredentialToToml(String toml, String secret) {
  final privateKey = secret.trim();
  if (privateKey.isEmpty) return toml;
  // 配置里没有密钥行时无需改写，避免凭空给别的实例注入凭据。
  if (!toml.contains('local_private_key')) return toml;
  final String publicKey;
  try {
    publicKey = TierhubSecureKey.publicKeyBase64(privateKey);
  } catch (_) {
    // 凭据不是合法 base64 时无法推导公钥；只写私钥会与旧公钥不匹配，
    // 因此保持配置原样，由调用方按失败处理。
    return toml;
  }
  var out = _replaceQuoted(toml, 'local_private_key', privateKey);
  out = _replaceQuoted(out, 'local_public_key', publicKey);
  return out;
}

String _replaceQuoted(String source, String key, String value) {
  final pattern = RegExp(
    '(^[ \\t]*${RegExp.escape(key)}[ \\t]*=[ \\t]*)(?:"[^"]*"|\'[^\']*\')',
    multiLine: true,
  );
  if (!pattern.hasMatch(source)) return source;
  return source.replaceAllMapped(pattern, (Match m) => '${m[1]}"$value"');
}
