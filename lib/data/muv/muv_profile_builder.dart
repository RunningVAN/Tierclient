import 'package:astral/data/models/instance_toml_config.dart';
import 'package:astral/data/muv/muv_endpoints.dart';
import 'package:astral/data/muv/muv_models.dart';

/// 一份可直接交给内核启动的 MUV 配置（含本次申请到的密钥）。
///
/// 只在内存里存在，不写盘：密钥是「一次性」的，落盘就失去意义。
class MuvProfile {
  MuvProfile({
    required this.instancePath,
    required this.instanceName,
    required this.toml,
  });

  /// 内核里的实例标识（不是真实文件路径）。
  ///
  /// 之所以用 pseudo path：MUV 实例的 TOML 含密钥，不落盘；
  /// 但 Astral 的 InstanceConnectionService 需要一个稳定的 path 作为运行态 key。
  final String instancePath;
  final String instanceName;
  final String toml;
}

/// 把「MUV 端点配置 + 本次密钥」翻译成 EasyTier TOML。
///
/// 关键映射（与 easytier-core 的 credential 语义一致）：
/// ```
/// [network_identity]
/// network_name = "MUV"        # 必须与管理节点一致
///                             # 凭据模式不写 network_secret
/// [secure_mode]
/// enabled = true
/// local_private_key = "<base64(x25519 secret)>"  # 即凭据服务下发的密钥
/// [[peer]]
/// uri = "tcp://node.muv.xxx:11010"
/// ```
/// easytier-core 的 `--credential <secret>` 做的就是「打开 secure_mode 并把
/// secret 填进 local_private_key」，公钥由内核用私钥派生，无需手动填。
class MuvProfileBuilder {
  const MuvProfileBuilder();

  MuvProfile build({
    required MuvEndpoints endpoints,
    required MuvCredential credential,
  }) {
    final peers = credential.peerUris.isNotEmpty
        ? credential.peerUris
        : endpoints.peerUris;
    final networkName = _pickNetworkName(endpoints, credential);

    final config = InstanceTomlConfig(
      instanceName: 'MUV',
      hostname: '',
      dhcp: endpoints.dhcp,
      ipv4: endpoints.dhcp ? '' : endpoints.ipv4.trim(),
      networkName: networkName,
      // 凭据模式：没有共享密钥，身份由密钥对决定。
      networkSecret: '',
      secureModeEnabled: true,
      localPrivateKey: credential.secret,
      localPublicKey: '',
      peerUris: peers,
      devName: endpoints.devName.trim().isEmpty ? 'muv' : endpoints.devName.trim(),
      mtu: endpoints.mtu.trim().isEmpty ? '1380' : endpoints.mtu.trim(),
      noTun: endpoints.noTun,
      enableEncryption: true,
      enableIpv6: true,
      multiThread: true,
      // 让内核尽可能直连：MUV 二代用户大多在 NAT 后面，
      // 保留打洞能力、默认协议走 tcp 保证可用性。
      disableP2p: false,
      p2pOnly: false,
      lazyP2p: false,
    );

    return MuvProfile(
      instancePath: 'muv://$networkName',
      instanceName: 'MUV · $networkName',
      toml: config.toToml(),
    );
  }

  /// 网络名优先级：手动凭据指定的 > 端点配置 > 默认 MUV。
  String _pickNetworkName(MuvEndpoints endpoints, MuvCredential credential) {
    final fromCredential = credential.networkName.trim();
    if (fromCredential.isNotEmpty) return fromCredential;
    final fromEndpoints = endpoints.networkName.trim();
    return fromEndpoints.isEmpty ? 'MUV' : fromEndpoints;
  }
}
