import 'package:toml/toml.dart';

/// EasyTier 端口转发项。
class PortForwardEntry {
  PortForwardEntry({
    this.bindAddr = '',
    this.dstAddr = '',
    this.proto = 'tcp',
  });

  String bindAddr;
  String dstAddr;
  String proto;

  PortForwardEntry copy() => PortForwardEntry(
        bindAddr: bindAddr,
        dstAddr: dstAddr,
        proto: proto,
      );
}

/// 实例的来源分类（落在实例 TOML 自己的 `[muv]` 表里，随实例文件一起走）。
///
/// 与 Astral 原生字段并列，不做第二套实例身份：所有实例仍然是
/// `src/*.toml` 里的一个文件，来源只是它上面的附加字段。
abstract final class MuvInstanceSource {
  /// 纯 Astral 原生实例（用户手写 / 新建）。
  static const native = 'native';

  /// 手动填写凭据生成的实例。
  static const manual = 'manual';

  /// TierHub 账户登录后签发凭据生成的实例。
  static const account = 'account';
}

/// 实例的 MUV 附加字段（`[muv]` 表）。
///
/// 只在实例本身记录「这个实例是怎么来的、绑哪个账户、凭据何时过期」，
/// 凭据本体依旧写 Astral 原有的 `[secure_mode] local_private_key`。
class MuvInstanceMeta {
  MuvInstanceMeta({
    this.source = '',
    this.account = '',
    this.accountId = '',
    this.server = '',
    this.apiPrefix = '',
    this.credentialId = '',
    this.credentialLabel = '',
    this.issuedAt = '',
    this.expiresAt = '',
  });

  /// 来源：见 [MuvInstanceSource]，空表示原生实例。
  String source;
  String account;
  String accountId;
  String server;
  String apiPrefix;
  String credentialId;
  String credentialLabel;

  /// ISO8601 时间串，空表示未知。
  String issuedAt;
  String expiresAt;

  bool get isEmpty =>
      source.isEmpty &&
      account.isEmpty &&
      accountId.isEmpty &&
      server.isEmpty &&
      apiPrefix.isEmpty &&
      credentialId.isEmpty &&
      credentialLabel.isEmpty &&
      issuedAt.isEmpty &&
      expiresAt.isEmpty;

  bool get isAccount => source == MuvInstanceSource.account;

  bool get isManual => source == MuvInstanceSource.manual;

  /// 是否由凭据（手填或账户签发）生成，用于卡片徽标显示。
  bool get isCredential => isAccount || isManual;

  /// 实例的来源标签，用于实例卡片的分类徽标。
  String get sourceLabel {
    switch (source) {
      case MuvInstanceSource.account:
        return account.isEmpty ? '账户' : '账户 · $account';
      case MuvInstanceSource.manual:
        return '手动凭据';
      default:
        return '原生';
    }
  }

  DateTime? get expires =>
      expiresAt.isEmpty ? null : DateTime.tryParse(expiresAt)?.toLocal();

  bool get isExpired {
    final at = expires;
    return at != null && at.isBefore(DateTime.now());
  }

  MuvInstanceMeta copy() => MuvInstanceMeta(
        source: source,
        account: account,
        accountId: accountId,
        server: server,
        apiPrefix: apiPrefix,
        credentialId: credentialId,
        credentialLabel: credentialLabel,
        issuedAt: issuedAt,
        expiresAt: expiresAt,
      );

  static MuvInstanceMeta fromMap(Map<String, dynamic> map) => MuvInstanceMeta(
        source: _str(map['source'], ''),
        account: _str(map['account'], ''),
        accountId: _str(map['account_id'], ''),
        server: _str(map['server'], ''),
        apiPrefix: _str(map['api_prefix'], ''),
        credentialId: _str(map['credential_id'], ''),
        credentialLabel: _str(map['credential_label'], ''),
        issuedAt: _str(map['issued_at'], ''),
        expiresAt: _str(map['expires_at'], ''),
      );

  /// 渲染 `[muv]` 表；全空时返回空串（保持老实例文件字节不变）。
  String toTomlBlock() {
    if (isEmpty) return '';
    final buf = StringBuffer();
    buf.writeln('[muv]');
    void write(String key, String value) {
      final v = value.trim();
      if (v.isEmpty) return;
      buf.writeln('$key = ${InstanceTomlConfig._q(v)}');
    }

    write('source', source);
    write('account', account);
    write('account_id', accountId);
    write('server', server);
    write('api_prefix', apiPrefix);
    write('credential_id', credentialId);
    write('credential_label', credentialLabel);
    write('issued_at', issuedAt);
    write('expires_at', expiresAt);
    buf.writeln();
    return buf.toString();
  }

  static String _str(Object? v, String fallback) {
    if (v == null) return fallback;
    final s = '$v'.trim();
    return s.isEmpty ? fallback : s;
  }
}

/// EasyTier 实例 TOML 表单模型（对齐引擎 `Config` + `FlagsInConfig`）。
class InstanceTomlConfig {
  InstanceTomlConfig({
    this.instanceName = 'default',
    this.hostname = '',
    this.dhcp = false,
    this.ipv4 = '10.126.126.1/24',
    this.ipv6 = '',
    List<String>? listeners,
    List<String>? mappedListeners,
    List<String>? exitNodes,
    List<String>? routes,
    this.socks5Proxy = '',
    List<String>? tcpWhitelist,
    List<String>? udpWhitelist,
    List<String>? stunServers,
    List<String>? stunServersV6,
    this.networkName = 'astral',
    this.networkSecret = 'astral',
    this.secureModeEnabled = false,
    this.localPrivateKey = '',
    this.localPublicKey = '',
    List<String>? peerUris,
    List<String>? proxyCidrs,
    List<PortForwardEntry>? portForwards,
    this.vpnClientCidr = '',
    this.vpnWireguardListen = '',
    // flags
    this.defaultProtocol = 'tcp',
    this.devName = 'astral',
    this.enableEncryption = true,
    this.enableIpv6 = true,
    this.mtu = '1380',
    this.latencyFirst = false,
    this.enableExitNode = false,
    this.proxyForwardBySystem = false,
    this.noTun = false,
    this.useSmoltcp = false,
    this.relayNetworkWhitelist = '*',
    this.disableP2p = false,
    this.p2pOnly = false,
    this.lazyP2p = false,
    this.needP2p = false,
    this.relayAllPeerRpc = false,
    this.disableTcpHolePunching = false,
    this.disableUdpHolePunching = false,
    this.disableSymHolePunching = false,
    this.multiThread = true,
    this.multiThreadCount = '2',
    this.dataCompressAlgo = 1, // 1=None, 2=Zstd
    this.bindDevice = true,
    this.enableKcpProxy = false,
    this.disableKcpInput = false,
    this.disableRelayKcp = false,
    this.enableRelayForeignNetworkKcp = false,
    this.enableQuicProxy = false,
    this.disableQuicInput = false,
    this.disableRelayQuic = false,
    this.enableRelayForeignNetworkQuic = false,
    this.acceptDns = false,
    this.tldDnsZone = 'et.net.',
    this.privateMode = false,
    this.foreignRelayBpsLimit = '',
    this.instanceRecvBpsLimit = '',
    this.encryptionAlgorithm = '',
    this.disableUpnp = false,
    this.disableRelayData = false,
    this.enableUdpBroadcastRelay = false,
  })  : listeners = List<String>.from(
          listeners ?? const ['tcp://0.0.0.0:0', 'udp://0.0.0.0:0'],
        ),
        mappedListeners = List<String>.from(mappedListeners ?? const []),
        exitNodes = List<String>.from(exitNodes ?? const []),
        routes = List<String>.from(routes ?? const []),
        tcpWhitelist = List<String>.from(tcpWhitelist ?? const []),
        udpWhitelist = List<String>.from(udpWhitelist ?? const []),
        stunServers = List<String>.from(stunServers ?? const []),
        stunServersV6 = List<String>.from(stunServersV6 ?? const []),
        peerUris = List<String>.from(peerUris ?? const []),
        proxyCidrs = List<String>.from(proxyCidrs ?? const []),
        portForwards = [
          for (final e in portForwards ?? const <PortForwardEntry>[]) e.copy(),
        ];

  String instanceName;
  String hostname;
  bool dhcp;
  String ipv4;
  String ipv6;
  List<String> listeners;
  List<String> mappedListeners;
  List<String> exitNodes;
  List<String> routes;
  String socks5Proxy;
  List<String> tcpWhitelist;
  List<String> udpWhitelist;
  List<String> stunServers;
  List<String> stunServersV6;
  String networkName;
  String networkSecret;

  /// 安全模式（凭据模式）：`[secure_mode] enabled = true`。
  ///
  /// EasyTier 的 credential 模式等价于「secure_mode + local_private_key」，
  /// 密钥由凭据服务下发，网络里没有共享的 network_secret。
  bool secureModeEnabled;
  String localPrivateKey;
  String localPublicKey;

  List<String> peerUris;
  List<String> proxyCidrs;
  List<PortForwardEntry> portForwards;
  String vpnClientCidr;
  String vpnWireguardListen;

  /// 实例的 MUV 附加字段（`[muv]` 表），跟着实例文件一起落盘，
  /// 不是第二个实例身份——实例仍然是 `src/*.toml` 里的一个文件。
  MuvInstanceMeta muv = MuvInstanceMeta();

  /// 文件里不属于 Astral/MUV 已知结构的段落原文，保存时原样回写，
  /// 避免「打开配置编辑器保存一次就把未知字段吃掉」。
  String preservedToml = '';

  String defaultProtocol;
  String devName;
  bool enableEncryption;
  bool enableIpv6;
  String mtu;
  bool latencyFirst;
  bool enableExitNode;
  bool proxyForwardBySystem;
  bool noTun;
  bool useSmoltcp;
  String relayNetworkWhitelist;
  bool disableP2p;
  bool p2pOnly;
  bool lazyP2p;
  bool needP2p;
  bool relayAllPeerRpc;
  bool disableTcpHolePunching;
  bool disableUdpHolePunching;
  bool disableSymHolePunching;
  bool multiThread;
  String multiThreadCount;
  int dataCompressAlgo;
  bool bindDevice;
  bool enableKcpProxy;
  bool disableKcpInput;
  bool disableRelayKcp;
  bool enableRelayForeignNetworkKcp;
  bool enableQuicProxy;
  bool disableQuicInput;
  bool disableRelayQuic;
  bool enableRelayForeignNetworkQuic;
  bool acceptDns;
  String tldDnsZone;
  bool privateMode;
  String foreignRelayBpsLimit;
  String instanceRecvBpsLimit;
  String encryptionAlgorithm;
  bool disableUpnp;
  bool disableRelayData;
  bool enableUdpBroadcastRelay;

  factory InstanceTomlConfig.defaults() => InstanceTomlConfig();

  factory InstanceTomlConfig.fromToml(String source) {
    final map = TomlDocument.parse(source).toMap();
    final identity = _asMap(map['network_identity']);
    final secureMode = _asMap(map['secure_mode']);
    final flags = _asMap(map['flags']);
    final peers = _asList(map['peer']);
    final proxies = _asList(map['proxy_network']);
    final forwards = _asList(map['port_forward']);
    final vpn = _asMap(map['vpn_portal_config']);
    final muvMap = _asMap(map['muv']);

    final config = InstanceTomlConfig(
      instanceName: _str(map['instance_name'], 'default'),
      hostname: _str(map['hostname'], ''),
      dhcp: _bool(map['dhcp'], false),
      ipv4: _str(map['ipv4'], '10.126.126.1/24'),
      ipv6: _str(map['ipv6'], ''),
      listeners: _stringList(map['listeners'], const [
        'tcp://0.0.0.0:0',
        'udp://0.0.0.0:0',
      ]),
      mappedListeners: _stringList(map['mapped_listeners'], const []),
      exitNodes: _stringList(map['exit_nodes'], const []),
      routes: _stringList(map['routes'], const []),
      socks5Proxy: _str(map['socks5_proxy'], ''),
      tcpWhitelist: _stringList(map['tcp_whitelist'], const []),
      udpWhitelist: _stringList(map['udp_whitelist'], const []),
      stunServers: _stringList(map['stun_servers'], const []),
      stunServersV6: _stringList(map['stun_servers_v6'], const []),
      networkName: _str(identity['network_name'], 'astral'),
      // 凭据模式下 TOML 不含 network_secret，这里必须保留「空」而不是补成默认值，
      // 否则保存一次就会把 astral 写进 TierClient 网络配置里。
      networkSecret: identity.containsKey('network_secret')
          ? _str(identity['network_secret'], '')
          : 'astral',
      // 只要带了密钥就视为启用安全模式：手写/旧版配置可能没有 enabled 字段，
      // 若按 false 处理，保存一次就会把 private_key 丢掉。
      secureModeEnabled: _bool(secureMode['enabled'], false) ||
          _str(secureMode['local_private_key'], '').trim().isNotEmpty ||
          _str(secureMode['local_public_key'], '').trim().isNotEmpty,
      localPrivateKey: _str(secureMode['local_private_key'], ''),
      localPublicKey: _str(secureMode['local_public_key'], ''),
      peerUris: [
        for (final p in peers) _str(_asMap(p)['uri'], ''),
      ].where((u) => u.isNotEmpty).toList(),
      proxyCidrs: [
        for (final p in proxies) _str(_asMap(p)['cidr'], ''),
      ].where((c) => c.isNotEmpty).toList(),
      portForwards: [
        for (final f in forwards)
          PortForwardEntry(
            bindAddr: _str(_asMap(f)['bind_addr'], ''),
            dstAddr: _str(_asMap(f)['dst_addr'], ''),
            proto: _str(_asMap(f)['proto'], 'tcp'),
          ),
      ].where((e) => e.bindAddr.isNotEmpty && e.dstAddr.isNotEmpty).toList(),
      vpnClientCidr: _str(vpn['client_cidr'], ''),
      vpnWireguardListen: _str(vpn['wireguard_listen'], ''),
      defaultProtocol: _str(flags['default_protocol'], 'tcp'),
      devName: _str(flags['dev_name'], 'astral'),
      enableEncryption: _bool(flags['enable_encryption'], true),
      enableIpv6: _bool(flags['enable_ipv6'], true),
      mtu: flags['mtu'] == null ? '1380' : '${flags['mtu']}',
      latencyFirst: _bool(flags['latency_first'], false),
      enableExitNode: _bool(flags['enable_exit_node'], false),
      proxyForwardBySystem: _bool(flags['proxy_forward_by_system'], false),
      noTun: _bool(flags['no_tun'], false),
      useSmoltcp: _bool(flags['use_smoltcp'], false),
      relayNetworkWhitelist: _str(flags['relay_network_whitelist'], '*'),
      disableP2p: _bool(flags['disable_p2p'], false),
      p2pOnly: _bool(flags['p2p_only'], false),
      lazyP2p: _bool(flags['lazy_p2p'], false),
      needP2p: _bool(flags['need_p2p'], false),
      relayAllPeerRpc: _bool(flags['relay_all_peer_rpc'], false),
      disableTcpHolePunching: _bool(flags['disable_tcp_hole_punching'], false),
      disableUdpHolePunching: _bool(flags['disable_udp_hole_punching'], false),
      disableSymHolePunching: _bool(flags['disable_sym_hole_punching'], false),
      multiThread: _bool(flags['multi_thread'], true),
      multiThreadCount:
          flags['multi_thread_count'] == null ? '2' : '${flags['multi_thread_count']}',
      dataCompressAlgo: _int(flags['data_compress_algo'], 1),
      bindDevice: _bool(flags['bind_device'], true),
      enableKcpProxy: _bool(flags['enable_kcp_proxy'], false),
      disableKcpInput: _bool(flags['disable_kcp_input'], false),
      disableRelayKcp: _bool(flags['disable_relay_kcp'], false),
      enableRelayForeignNetworkKcp:
          _bool(flags['enable_relay_foreign_network_kcp'], false),
      enableQuicProxy: _bool(flags['enable_quic_proxy'], false),
      disableQuicInput: _bool(flags['disable_quic_input'], false),
      disableRelayQuic: _bool(flags['disable_relay_quic'], false),
      enableRelayForeignNetworkQuic:
          _bool(flags['enable_relay_foreign_network_quic'], false),
      acceptDns: _bool(flags['accept_dns'], false),
      tldDnsZone: _str(flags['tld_dns_zone'], 'et.net.'),
      privateMode: _bool(flags['private_mode'], false),
      foreignRelayBpsLimit: _bpsFromToml(flags['foreign_relay_bps_limit']),
      instanceRecvBpsLimit: _bpsFromToml(flags['instance_recv_bps_limit']),
      encryptionAlgorithm: _str(flags['encryption_algorithm'], ''),
      disableUpnp: _bool(flags['disable_upnp'], false),
      disableRelayData: _bool(flags['disable_relay_data'], false),
      enableUdpBroadcastRelay: _bool(flags['enable_udp_broadcast_relay'], false),
    );
    config.muv = MuvInstanceMeta.fromMap(muvMap);
    config.preservedToml = _preserveUnknown(source);
    return config;
  }

  /// 与 [muv] 配套：链式设置来源元数据。
  InstanceTomlConfig withMuv(MuvInstanceMeta meta) {
    muv = meta;
    return this;
  }

  /// Astral 原生结构已知的顶层标量键。
  static const _knownTopLevel = <String>{
    'instance_name',
    'hostname',
    'dhcp',
    'ipv4',
    'ipv6',
    'listeners',
    'mapped_listeners',
    'exit_nodes',
    'routes',
    'socks5_proxy',
    'tcp_whitelist',
    'udp_whitelist',
    'stun_servers',
    'stun_servers_v6',
  };

  /// Astral 原生结构 + MUV 附加表的已知段名。
  static const _knownSections = <String>{
    'network_identity',
    'secure_mode',
    'peer',
    'proxy_network',
    'port_forward',
    'vpn_portal_config',
    'flags',
    'muv',
  };

  /// 抽取未知段落和未知顶层键的原文，保证保存时不被丢弃。
  static String _preserveUnknown(String source) {
    final headerRe = RegExp(r'^\[\[?\s*([A-Za-z0-9_.\-]+)\s*\]\]?$');
    final out = <String>[];
    String? section;
    var keeping = false;
    for (final raw in source.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      final trimmed = line.trim();
      final header = headerRe.firstMatch(trimmed);
      if (header != null) {
        section = header.group(1)!.split('.').first;
        keeping = !_knownSections.contains(section);
        if (keeping) out.add(line);
        continue;
      }
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      if (section == null) {
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        final key = trimmed.substring(0, eq).trim();
        if (!_knownTopLevel.contains(key)) out.add(line);
        continue;
      }
      if (keeping) out.add(line);
    }
    return out.join('\n').trim();
  }

  /// 生成稳定、可读的 TOML（保存时覆盖整文件）。
  String toToml() {
    final buf = StringBuffer();
    buf.writeln(
      'instance_name = ${_q(instanceName.trim().isEmpty ? 'default' : instanceName.trim())}',
    );
    final host = hostname.trim();
    if (host.isNotEmpty) {
      buf.writeln('hostname = ${_q(host)}');
    }
    buf.writeln('dhcp = $dhcp');
    final ip = ipv4.trim();
    if (!dhcp && ip.isNotEmpty) {
      buf.writeln('ipv4 = ${_q(ip)}');
    }
    final v6 = ipv6.trim();
    if (v6.isNotEmpty) {
      buf.writeln('ipv6 = ${_q(v6)}');
    }
    _writeStringArray(buf, 'listeners', listeners);
    _writeStringArray(buf, 'mapped_listeners', mappedListeners);
    _writeStringArray(buf, 'exit_nodes', exitNodes);
    _writeStringArray(buf, 'routes', routes);
    final socks = socks5Proxy.trim();
    if (socks.isNotEmpty) {
      buf.writeln('socks5_proxy = ${_q(socks)}');
    }
    _writeStringArray(buf, 'tcp_whitelist', tcpWhitelist);
    _writeStringArray(buf, 'udp_whitelist', udpWhitelist);
    _writeStringArray(buf, 'stun_servers', stunServers);
    _writeStringArray(buf, 'stun_servers_v6', stunServersV6);
    buf.writeln();
    buf.writeln('[network_identity]');
    buf.writeln('network_name = ${_q(networkName.trim())}');
    if (networkSecret.trim().isNotEmpty) {
      buf.writeln('network_secret = ${_q(networkSecret.trim())}');
    }
    buf.writeln();

    if (secureModeEnabled) {
      buf.writeln('[secure_mode]');
      buf.writeln('enabled = true');
      final priv = localPrivateKey.trim();
      if (priv.isNotEmpty) {
        buf.writeln('local_private_key = ${_q(priv)}');
      }
      final pub = localPublicKey.trim();
      if (pub.isNotEmpty) {
        buf.writeln('local_public_key = ${_q(pub)}');
      }
      buf.writeln();
    }

    for (final uri in peerUris.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      buf.writeln('[[peer]]');
      buf.writeln('uri = ${_q(uri)}');
      buf.writeln();
    }

    for (final cidr
        in proxyCidrs.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      buf.writeln('[[proxy_network]]');
      buf.writeln('cidr = ${_q(cidr)}');
      buf.writeln();
    }

    for (final pf in portForwards) {
      final bind = pf.bindAddr.trim();
      final dst = pf.dstAddr.trim();
      if (bind.isEmpty || dst.isEmpty) continue;
      buf.writeln('[[port_forward]]');
      buf.writeln('bind_addr = ${_q(bind)}');
      buf.writeln('dst_addr = ${_q(dst)}');
      buf.writeln(
        'proto = ${_q(pf.proto.trim().isEmpty ? 'tcp' : pf.proto.trim())}',
      );
      buf.writeln();
    }

    final vpnCidr = vpnClientCidr.trim();
    final vpnListen = vpnWireguardListen.trim();
    if (vpnCidr.isNotEmpty && vpnListen.isNotEmpty) {
      buf.writeln('[vpn_portal_config]');
      buf.writeln('client_cidr = ${_q(vpnCidr)}');
      buf.writeln('wireguard_listen = ${_q(vpnListen)}');
      buf.writeln();
    }

    buf.writeln('[flags]');
    buf.writeln(
      'default_protocol = ${_q(defaultProtocol.trim().isEmpty ? 'tcp' : defaultProtocol.trim())}',
    );
    buf.writeln('dev_name = ${_q(devName.trim())}');
    buf.writeln('enable_encryption = $enableEncryption');
    buf.writeln('enable_ipv6 = $enableIpv6');
    final mtuVal = int.tryParse(mtu.trim());
    if (mtuVal != null && mtuVal > 0) {
      buf.writeln('mtu = $mtuVal');
    }
    buf.writeln('latency_first = $latencyFirst');
    buf.writeln('enable_exit_node = $enableExitNode');
    buf.writeln('proxy_forward_by_system = $proxyForwardBySystem');
    buf.writeln('no_tun = $noTun');
    buf.writeln('use_smoltcp = $useSmoltcp');
    buf.writeln(
      'relay_network_whitelist = ${_q(relayNetworkWhitelist.trim())}',
    );
    buf.writeln('disable_p2p = $disableP2p');
    buf.writeln('p2p_only = $p2pOnly');
    buf.writeln('lazy_p2p = $lazyP2p');
    buf.writeln('need_p2p = $needP2p');
    buf.writeln('relay_all_peer_rpc = $relayAllPeerRpc');
    buf.writeln('disable_tcp_hole_punching = $disableTcpHolePunching');
    buf.writeln('disable_udp_hole_punching = $disableUdpHolePunching');
    buf.writeln('disable_sym_hole_punching = $disableSymHolePunching');
    buf.writeln('multi_thread = $multiThread');
    final threads = int.tryParse(multiThreadCount.trim());
    if (threads != null && threads > 0) {
      buf.writeln('multi_thread_count = $threads');
    }
    buf.writeln('data_compress_algo = $dataCompressAlgo');
    buf.writeln('bind_device = $bindDevice');
    buf.writeln('enable_kcp_proxy = $enableKcpProxy');
    buf.writeln('disable_kcp_input = $disableKcpInput');
    buf.writeln('disable_relay_kcp = $disableRelayKcp');
    buf.writeln(
      'enable_relay_foreign_network_kcp = $enableRelayForeignNetworkKcp',
    );
    buf.writeln('enable_quic_proxy = $enableQuicProxy');
    buf.writeln('disable_quic_input = $disableQuicInput');
    buf.writeln('disable_relay_quic = $disableRelayQuic');
    buf.writeln(
      'enable_relay_foreign_network_quic = $enableRelayForeignNetworkQuic',
    );
    buf.writeln('accept_dns = $acceptDns');
    buf.writeln('tld_dns_zone = ${_q(tldDnsZone.trim())}');
    buf.writeln('private_mode = $privateMode');
    _writeBps(buf, 'foreign_relay_bps_limit', foreignRelayBpsLimit);
    _writeBps(buf, 'instance_recv_bps_limit', instanceRecvBpsLimit);
    final enc = encryptionAlgorithm.trim();
    if (enc.isNotEmpty) {
      buf.writeln('encryption_algorithm = ${_q(enc)}');
    }
    buf.writeln('disable_upnp = $disableUpnp');
    buf.writeln('disable_relay_data = $disableRelayData');
    buf.writeln('enable_udp_broadcast_relay = $enableUdpBroadcastRelay');
    // 附加字段写在实例自己的文件里，紧随 Astral 原生字段之后。
    final muvBlock = muv.toTomlBlock();
    if (muvBlock.isNotEmpty) {
      buf.writeln();
      buf.write(muvBlock);
    }
    final preserved = preservedToml.trim();
    if (preserved.isNotEmpty) {
      buf.writeln();
      buf.writeln('# 以下为文件中未被 Astral/MUV 识别的字段，保存时原样保留');
      buf.write(preserved);
      buf.writeln();
    }
    return buf.toString();
  }

  InstanceTomlConfig copy() => InstanceTomlConfig.fromToml(toToml());

  bool sameAs(InstanceTomlConfig other) => toToml() == other.toToml();

  static void _writeStringArray(
    StringBuffer buf,
    String key,
    List<String> values,
  ) {
    final items =
        values.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (items.isEmpty) return;
    buf.writeln('$key = [');
    for (final item in items) {
      buf.writeln('    ${_q(item)},');
    }
    buf.writeln(']');
  }

  static void _writeBps(StringBuffer buf, String key, String raw) {
    final v = raw.trim();
    if (v.isEmpty) return;
    final n = int.tryParse(v);
    if (n == null || n < 0) return;
    buf.writeln('$key = $n');
  }

  static String _bpsFromToml(Object? v) {
    if (v == null) return '';
    if (v is int) {
      if (v < 0) return '';
      // ET 默认 u64::MAX 表示不限
      if (v >= 0x7fffffffffffffff) return '';
      return '$v';
    }
    final s = '$v'.trim();
    if (s.isEmpty) return '';
    final n = int.tryParse(s);
    if (n != null && n >= 0x7fffffffffffffff) return '';
    return s;
  }

  static String _q(String s) {
    final escaped = s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '"$escaped"';
  }

  static Map<String, dynamic> _asMap(Object? v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return {};
  }

  static List<dynamic> _asList(Object? v) {
    if (v is List) return v;
    return const [];
  }

  static String _str(Object? v, String fallback) {
    if (v == null) return fallback;
    final s = '$v'.trim();
    return s.isEmpty ? fallback : s;
  }

  static bool _bool(Object? v, bool fallback) {
    if (v is bool) return v;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == 'true') return true;
      if (s == 'false') return false;
    }
    return fallback;
  }

  static int _int(Object? v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? fallback;
  }

  static List<String> _stringList(Object? v, List<String> fallback) {
    if (v is! List) return List<String>.from(fallback);
    if (v.isEmpty) return [];
    return [
      for (final e in v)
        if ('$e'.trim().isNotEmpty) '$e'.trim(),
    ];
  }
}
