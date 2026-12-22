import 'package:astral/data/models/instance_toml_config.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_models.dart';
import 'package:astral/data/tierhub/tierhub_secure_key.dart';

/// 一份可直接交给内核启动的 TierClient 配置（含本次凭据）。
///
/// 只在内存存在、不写盘：凭据是「一次性」的，落盘会留下可复制的长期凭据。
class TierhubProfile {
  TierhubProfile({
    required this.instancePath,
    required this.instanceName,
    required this.networkName,
    required this.toml,
  });

  /// 内核里的实例标识（pseudo path，不是真实文件）。
  final String instancePath;
  final String instanceName;
  final String networkName;
  final String toml;
}

/// 把「默认网络配置 + 本次凭据」翻译成 EasyTier TOML。
///
/// 凭据模式与 easytier-core 的 `--credential <secret>` 等价：
/// ```
/// [network_identity]
/// network_name = "tierhub"     # 必须与管理节点一致，凭据模式不写 network_secret
/// [secure_mode]
/// enabled = true
/// local_private_key = "<secret>"
/// [[peer]]
/// uri = "tcp://x.x.x.x:11010"
/// ```
class TierhubProfileBuilder {
  const TierhubProfileBuilder();

  TierhubProfile build({
    required TierhubEndpoints endpoints,
    required TierhubCredential credential,
  }) {
    final peers = credential.peerUris.isNotEmpty
        ? credential.peerUris
        : (credential.isManual
            ? endpoints.effectiveManualPeerUris
            : endpoints.peerUris);
    final networkName = _pickNetworkName(endpoints, credential);

    final config = InstanceTomlConfig(
      instanceName: 'TierClient',
      hostname: '',
      dhcp: endpoints.dhcp,
      ipv4: endpoints.dhcp ? '' : endpoints.ipv4.trim(),
      networkName: networkName,
      // 凭据模式没有共享密钥，网络身份由密钥对决定。
      networkSecret: '',
      secureModeEnabled: true,
      localPrivateKey: credential.secret,
      // TOML 路径下 easytier-core 不会由私钥补全公钥，必须成对写入，
      // 否则内核报 “local public key is not set”，握手直接失败。
      localPublicKey: TierhubSecureKey.publicKeyBase64(credential.secret),
      // 不绑定具体网卡：dev_name 对应的设备不存在时内核会报 10049 无法连接，
      // TierClient 走系统默认路由即可，不需要绑卡。
      bindDevice: false,
      peerUris: peers,
      devName:
          endpoints.devName.trim().isEmpty ? 'tierclient' : endpoints.devName.trim(),
      mtu: endpoints.mtu.trim().isEmpty ? '1380' : endpoints.mtu.trim(),
      noTun: endpoints.noTun,
      enableEncryption: true,
      enableIpv6: true,
      multiThread: true,
      disableP2p: false,
      p2pOnly: false,
      lazyP2p: false,
    );

    return TierhubProfile(
      instancePath: 'tierhub://$networkName',
      instanceName: 'TierClient · $networkName',
      networkName: networkName,
      toml: config.toToml(),
    );
  }

  /// 网络名优先级：凭据自带的 > 手动配置 > 默认网络配置。
  String _pickNetworkName(
    TierhubEndpoints endpoints,
    TierhubCredential credential,
  ) {
    final fromCredential = credential.networkName.trim();
    if (fromCredential.isNotEmpty) return fromCredential;
    final name = credential.isManual
        ? endpoints.effectiveManualNetworkName
        : endpoints.networkName.trim();
    return name.isEmpty ? TierhubEndpoints.defaultNetworkName : name;
  }

  /// 生成实例 pseudo path（断开时要与 [build] 一致）。
  String instancePathFor(
    TierhubEndpoints endpoints,
    TierhubCredential credential,
  ) {
    return 'tierhub://${_pickNetworkName(endpoints, credential)}';
  }
}
