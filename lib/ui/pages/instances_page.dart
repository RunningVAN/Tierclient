import 'dart:async';

import 'package:astral/config/app_dimensions.dart';
import 'package:astral/config/theme.dart';
import 'package:astral/data/models/instance_toml_config.dart';
import 'package:astral/data/services/instance_catalog_service.dart';
import 'package:astral/data/services/instance_connection_service.dart';
import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_instance_service.dart';
import 'package:astral/data/state/tierhub_client_state.dart';
import 'package:astral/data/state/tierhub_state.dart';
import 'package:astral/di.dart';
import 'package:astral/data/state/instance_runtime_store.dart';
import 'package:astral/ui/pages/configs_dialogs.dart';
import 'package:astral/ui/pages/instance_logs_page.dart';
import 'package:astral/ui/pages/instance_peers_page.dart';
import 'package:astral/ui/pages/instances_add_dialogs.dart';
import 'package:astral/ui/pages/tierhub_account_panel.dart';
import 'package:astral/ui/shell/shell_content_controller.dart';
import 'package:astral/ui/widgets/astral_confirm_dialog.dart';
import 'package:astral/ui/widgets/astral_snack.dart';
import 'package:astral/ui/widgets/open_config_editor.dart';
import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';

part 'instances_widgets.dart';

/// 本机实例管理。
class InstancesPage extends StatefulWidget {
  const InstancesPage({super.key});

  @override
  State<InstancesPage> createState() => _InstancesPageState();
}

class _InstancesPageState extends State<InstancesPage> {
  late final InstanceCatalogService _catalogService;
  late final InstanceConnectionService _connectionService;
  late final InstanceRuntimeStore _runtimeStore;
  late final TierhubInstanceService _tierhubInstanceService;
  Future<InstanceCatalogSnapshot>? _snapshotFuture;
  InstanceCatalogSnapshot? _cachedSnapshot;

  @override
  void initState() {
    super.initState();
    _catalogService = getIt<InstanceCatalogService>();
    _connectionService = getIt<InstanceConnectionService>();
    _runtimeStore = getIt<InstanceRuntimeStore>();
    _tierhubInstanceService =
        TierhubInstanceService(_catalogService, getIt<LogService>());
    _reload();
  }

  void _reload() {
    setState(() {
      _snapshotFuture = _catalogService.loadSnapshot();
    });
  }

  Future<void> _refresh() async {
    final future = _catalogService.loadSnapshot();
    setState(() {
      _snapshotFuture = future;
    });
    await future;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAstralSnack(context, message);
  }

  Future<void> _createInstance() async {
    final name = await promptConfigsName(
      context,
      title: '新建实例',
      hintText: '例如 home',
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      final path = await _catalogService.createInstanceFile(name.trim());
      _showMessage('已创建');
      _reload();
      if (!mounted) return;
      openConfigEditorOverlay(
        context: context,
        path: path,
        title: name.trim(),
        onClose: () {
          if (mounted) _reload();
        },
      );
    } catch (e) {
      _showMessage('创建失败：$e');
    }
  }

  /// 唯一的凭据入口：无论是手填凭据还是账户签发，都落到同一个实例体系，
  /// 只是实例文件里的 `[muv].source` 不同，列表不因此拆分类。
  Future<void> _addCredentialInstanceEntry() async {
    final source = await showCredentialInstanceSourceDialog(context);
    if (source == null) return;
    switch (source) {
      case CredentialInstanceSource.manual:
        await _addCredentialInstance();
      case CredentialInstanceSource.tierhubAccount:
        await _addTierhubAccountInstance();
    }
  }

  /// 手动填写凭据，直接生成一个实例。
  Future<void> _addCredentialInstance() async {
    final input = await showCredentialInstanceDialog(context);
    if (input == null) return;
    try {
      final result = await _tierhubInstanceService
          .createManualCredentialInstance(
            name: input.name,
            networkName: input.networkName,
            secret: input.secret,
            devName: input.devName,
            peerUris: input.peerUris,
            dhcp: input.dhcp,
          );
      _showMessage(
        '已添加实例「${result.instanceName}」（${result.networkName}）',
      );
      _reload();
    } catch (e) {
      _showMessage('添加失败：$e');
    }
  }

  /// TierHub 账户登录后自动签发凭据，落地为一个实例。
  /// 每添加一个账户即多一个实例，可同时入网。
  Future<void> _addTierhubAccountInstance() async {
    // 账户面板里已登录的账号直接预填，避免重复输入。
    final account = getIt<TierhubState>();
    final client = getIt<TierhubClientState>();
    final ep = account.ep;
    // OAuth 客户端会话已登录时不需要密码（服务端也可能已关闭密码登录）。
    final oauthUser = client.isSignedIn ? client.user : null;
    final input = await showTierhubAccountInstanceDialog(
      context,
      initialServerBaseUrl: ep.serverBaseUrl,
      initialApiPrefix: ep.apiPrefix,
      initialUsername: oauthUser?.username ?? account.user.value?.username ?? '',
      allowEmptyPassword: oauthUser != null,
    );
    if (input == null) return;
    final useSession = oauthUser != null && input.password.isEmpty;
    _showMessage(useSession ? '正在用已登录账号签发凭据…' : '正在登录并签发凭据…');
    try {
      late TierhubInstanceResult result;
      if (useSession) {
        final target = TierhubEndpoints(
          serverBaseUrl: input.serverBaseUrl,
          apiPrefix: input.apiPrefix,
          networkName: input.networkName,
        );
        final join = await client.fetchJoinParams(target);
        final ensured = await client.ensureCredentialBeforeConnect(
          target,
          force: true,
        );
        if (ensured == null) {
          throw const TierhubInstanceException('凭据签发失败，请重新登录后再试');
        }
        result = await _tierhubInstanceService.createAccountInstanceFromEnsured(
          name: input.name,
          ep: target,
          ensured: ensured,
          accountName: oauthUser.username,
          accountId: oauthUser.id,
          networkName: join?.networkName ?? input.networkName,
          peerUris: join?.peerUris ?? const <String>[],
        );
      } else {
        result = await _tierhubInstanceService.createAccountInstance(
          name: input.name,
          serverBaseUrl: input.serverBaseUrl,
          apiPrefix: input.apiPrefix,
          username: input.username,
          password: input.password,
          networkName: input.networkName,
        );
      }
      final expiry = result.expiresAt == null
          ? ''
          : '，凭据有效期至 ${_formatTime(result.expiresAt!)}';
      _showMessage(
        '已添加实例「${result.instanceName}」'
        '（${result.networkName}，${result.credentialLabel}$expiry）',
      );
      _reload();
    } catch (e) {
      _showMessage('添加失败：$e');
    }
  }

  String _formatTime(DateTime time) {
    final t = time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _deleteInstance(InstanceCatalogItem item) async {
    final ok = await showAstralConfirm(
      context,
      title: '删除实例？',
      message: '将删除「${item.name}」。运行中的实例会一并停止。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      // 始终走 stop（串行队列会排在进行中的启动之后）。
      final stopped = await _connectionService.stop(
        path: item.path,
        name: item.name,
      );
      if (!stopped) {
        _showMessage('无法停止「${item.name}」，删除已取消');
        return;
      }
      await _catalogService.deleteEntry(item.path);
      _showMessage('已删除');
      _reload();
    } catch (e) {
      _showMessage('删除失败：$e');
    }
  }

  Future<void> _toggleRun(InstanceCatalogItem item) async {
    final wasRunning = _runtimeStore.isRunning(item.path);
    if (wasRunning) {
      final ok = await showAstralConfirm(
        context,
        title: '停止实例？',
        message: '确定停止 ${item.name}？停止后将断开网络连接。',
        confirmLabel: '停止',
        destructive: true,
      );
      if (!ok || !mounted) return;
      final stopped = await _connectionService.stop(
        path: item.path,
        name: item.name,
      );
      if (!mounted) return;
      _showMessage(stopped ? '已停止: ${item.name}' : '停止失败: ${item.name}');
      return;
    }

    final started = await _connectionService.startFromFile(
      path: item.path,
      name: item.name,
    );
    if (!mounted) return;
    if (!started) {
      _showMessage('启动失败: ${item.name}');
      return;
    }
    final note = _connectionService.consumeLastStartNote();
    _showMessage(note ?? '已启动: ${item.name}');
  }

  /// 账户不是独立分类：它是实例体系的附属面板，只负责签发凭据。
  void _openAccountPanel() {
    getIt<ShellContentController>().showOverlay(
      content: const TierhubAccountPanel(),
      title: 'TierHub 账户',
    );
  }

  void _openConfig(InstanceCatalogItem item) {
    openConfigEditorOverlay(
      context: context,
      path: item.path,
      title: item.name,
      onClose: () {
        if (mounted) _reload();
      },
    );
  }

  void _openLogs(InstanceCatalogItem item) {
    getIt<ShellContentController>().showOverlay(
      content: InstanceLogsPage(
        instancePath: item.path,
        instanceName: item.name,
      ),
      title: '${item.name} - 运行日志',
    );
  }

  int _resolveColumns(double width) {
    if (width >= 1400) return 4;
    if (width >= 1000) return 3;
    if (width >= 680) return 2;
    return 1;
  }

  Widget _buildCard(BuildContext context, InstanceCatalogItem item) {
    return _ReactiveInstanceCard(
      key: ValueKey(item.path),
      item: item,
      runtimeStore: _runtimeStore,
      onToggleRun: () => _toggleRun(item),
      onOpenConfig: () => _openConfig(item),
      onOpenLogs: () => _openLogs(item),
      onOpenPeers: () {
        getIt<ShellContentController>().showOverlay(
          content: InstancePeersPage(
            instancePath: item.path,
            instanceName: item.name,
          ),
          title: '${item.name} - 节点信息',
        );
      },
      onDelete: () => _deleteInstance(item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return FutureBuilder<InstanceCatalogSnapshot>(
      future: _snapshotFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            _cachedSnapshot == null) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError && _cachedSnapshot == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '加载失败: ${snapshot.error}',
                  style: TextStyle(color: palette.error),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _reload, child: const Text('重试')),
              ],
            ),
          );
        }

        if (snapshot.hasData) {
          _cachedSnapshot = snapshot.data;
        }
        final data = snapshot.data ?? _cachedSnapshot;
        if (data == null) {
          return const SizedBox.shrink();
        }

        final headerActionStyle = IconButton.styleFrom(
          backgroundColor: palette.background.computeLuminance() < 0.45
              ? palette.accent
              : Color.lerp(palette.accent, palette.textPrimary, 0.36),
          foregroundColor: palette.onAccent,
        );

        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.pagePaddingH,
            AppDimensions.pagePaddingV,
            AppDimensions.pagePaddingH,
            20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '实例',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${data.items.length} 个实例',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    tooltip: '新建实例',
                    onPressed: _createInstance,
                    style: headerActionStyle,
                    icon: const Icon(Icons.add),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '添加凭据实例',
                    onPressed: _addCredentialInstanceEntry,
                    style: headerActionStyle,
                    icon: const Icon(Icons.vpn_key_outlined),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'TierHub 账户',
                    onPressed: _openAccountPanel,
                    style: headerActionStyle,
                    icon: const Icon(Icons.person_outline_rounded),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '刷新',
                    onPressed: _refresh,
                    style: headerActionStyle,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: data.items.isEmpty
                      ? ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            const SizedBox(height: 120),
                            Icon(
                              Icons.inventory_2_outlined,
                              size: 36,
                              color: palette.textSecondary,
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: Text(
                                '还没有实例。',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Center(
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _createInstance,
                                    icon: const Icon(Icons.add),
                                    label: const Text('新建实例'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: _addCredentialInstanceEntry,
                                    icon: const Icon(Icons.vpn_key_outlined),
                                    label: const Text('添加凭据实例'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            const spacing = 10.0;
                            const tileHeight = 168.0;
                            final columns = _resolveColumns(
                              constraints.maxWidth,
                            );

                            return GridView.builder(
                              padding: EdgeInsets.zero,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisSpacing: spacing,
                                crossAxisSpacing: spacing,
                                mainAxisExtent: tileHeight,
                              ),
                              itemCount: data.items.length,
                              itemBuilder: (context, index) {
                                return _buildCard(
                                  context,
                                  data.items[index],
                                );
                              },
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
