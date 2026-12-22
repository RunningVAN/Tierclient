import 'dart:convert';
import 'dart:typed_data';

/// X25519（RFC 7748）公钥派生。
///
/// EasyTier 的 secure-mode 在 TOML 配置路径下**不会**由 `local_private_key`
/// 自动补全 `local_public_key`（只有 `--credential` 命令行路径会派生），
/// 因此 TierClient 必须自己算：私钥 32 字节 → clamp → Montgomery ladder → 公钥。
///
/// 算法与服务端 `backend/app/easytier/secure_key.py` 保持一致（同一套
/// RFC 7748 实现），保证签发的凭据能被管理节点白名单认可。
class TierhubSecureKey {
  TierhubSecureKey._();

  static final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
  static final BigInt _a24 = BigInt.from(121665);

  /// 由 base64 私钥推导 base64 公钥；输入非法时抛 [FormatException]。
  static String publicKeyBase64(String privateKeyB64) {
    final privateKey = _decodePrivate(privateKeyB64);
    final pub = _publicFromPrivate(privateKey);
    return base64.encode(pub);
  }

  static Uint8List _decodePrivate(String privateKeyB64) {
    final raw = privateKeyB64.trim();
    if (raw.isEmpty) {
      throw const FormatException('凭据为空');
    }
    late final Uint8List bytes;
    try {
      bytes = base64.decode(raw);
    } on FormatException {
      throw const FormatException('凭据不是合法 base64');
    }
    if (bytes.length != 32) {
      throw FormatException('凭据必须是 32 字节私钥，实际 ${bytes.length} 字节');
    }
    return bytes;
  }

  static Uint8List _publicFromPrivate(Uint8List privateKey) {
    final scalar = _clamp(privateKey);
    final pub = _x25519(scalar, BigInt.from(9));
    final out = Uint8List(32);
    var v = pub;
    final mask = BigInt.from(0xff);
    for (var i = 0; i < 32; i++) {
      out[i] = (v & mask).toInt();
      v = v >> 8;
    }
    return out;
  }

  static BigInt _clamp(Uint8List raw) {
    final k = Uint8List.fromList(raw);
    k[0] &= 248;
    k[31] &= 127;
    k[31] |= 64;
    var acc = BigInt.zero;
    for (var i = 31; i >= 0; i--) {
      acc = (acc << 8) | BigInt.from(k[i]);
    }
    return acc;
  }

  static BigInt _x25519(BigInt scalar, BigInt u) {
    final p = _p;
    final x1 = u;
    var x2 = BigInt.one, z2 = BigInt.zero;
    var x3 = u, z3 = BigInt.one;
    var swap = 0;

    for (var t = 254; t >= 0; t--) {
      final bit = ((scalar >> t) & BigInt.one).toInt();
      swap ^= bit;
      if (swap != 0) {
        final tx = x2;
        x2 = x3;
        x3 = tx;
        final tz = z2;
        z2 = z3;
        z3 = tz;
      }
      swap = bit;

      final a = (x2 + z2) % p;
      final aa = (a * a) % p;
      final b = (x2 - z2) % p;
      final bb = (b * b) % p;
      final e = (aa - bb) % p;
      final c = (x3 + z3) % p;
      final d = (x3 - z3) % p;
      final da = (d * a) % p;
      final cb = (c * b) % p;
      x3 = ((da + cb) % p).modPow(BigInt.two, p);
      z3 = (x1 * ((da - cb) % p).modPow(BigInt.two, p)) % p;
      x2 = (aa * bb) % p;
      z2 = (e * ((aa + _a24 * e) % p)) % p;
    }
    if (swap != 0) {
      final tx = x2;
      x2 = x3;
      x3 = tx;
      final tz = z2;
      z2 = z3;
      z3 = tz;
    }
    return (x2 * z2.modPow(p - BigInt.two, p)) % p;
  }
}
