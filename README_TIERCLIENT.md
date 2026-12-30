---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 4a51877c63f78dcbd7bc8ccffcc1ce58_ae30949eda1311f19280525400393706
    ReservedCode1: syqh+3MsuLRl0o7RMhl4iOMNZLdjHe+uqo5mgjJHJKPFo0xTzwn2+3ni9xdaVpqP5IvbelgDkbols6L/nMSCrVdJaFZHZnSp3Sjl/Ywm/Io3eSZ/jD92czWKe2A9alHYZDewKOxAkHtWG/w1ZZFnTv134B7lQeWuSan9JQBZbsMWshcWBP7/tdUe35s=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 4a51877c63f78dcbd7bc8ccffcc1ce58_ae30949eda1311f19280525400393706
    ReservedCode2: syqh+3MsuLRl0o7RMhl4iOMNZLdjHe+uqo5mgjJHJKPFo0xTzwn2+3ni9xdaVpqP5IvbelgDkbols6L/nMSCrVdJaFZHZnSp3Sjl/Ywm/Io3eSZ/jD92czWKe2A9alHYZDewKOxAkHtWG/w1ZZFnTv134B7lQeWuSan9JQBZbsMWshcWBP7/tdUe35s=
---

# TierClient 通用组网客户端

以 [AstralNext/Astral](https://github.com/AstralNext/Astral) 为基底改造的 TierClient 通用组网客户端。
在保留 Astral 原有实例管理 / 内核托管 / 跨平台能力的前提下，新增「MUA Union OAuth 登录 → 换取 EasyTier 组网密钥 → 凭密钥加入 TierClient 网络」的完整链路。

参考实现：[Dainsleif233/easytier-cred-manager](https://github.com/Dainsleif233/easytier-cred-manager)（凭据签发方的服务端语义）。

---

## 1. 一句话原理

EasyTier 的凭据（secure mode）机制是：客户端用 `--credential <x25519 私钥>` 启动实例，
其中**私钥本身就是本机身份**，由服务端（凭据管理器）签发并绑定到某个网络。
因此客户端不需要持有 `network_secret`，只需要：

1. 用 MUA Union 账号拿到 OAuth access token；
2. 拿 access token 去凭据管理服务器换一把 **x25519 私钥 + 有效期**；
3. 把私钥写进实例 TOML 的 `[secure_mode] local_private_key`，带上 `network_name` 和入口节点启动 EasyTier。

每次启动客户端都重新换一把新密钥 → 有效期从"这次启动"重新计算（重置有效期），
旧密钥到期自然失效，不会因为长期不登录而累积出一堆过期凭据。

---

## 2. 新增代码清单

| 文件 | 职责 |
| --- | --- |
| `lib/data/muv/muv_endpoints.dart` | **全部可改参数集中于此**：OAuth 端点 / client_id / scope / 凭据服务地址与路径 / 网络名 / 入口节点 / IP 分配 / MTU / 启动自动连接 / 自动续期 / 退出撤销 / 请求 TTL。带 `toJson` / `fromJson` / `copyWith` |
| `lib/data/muv/muv_models.dart` | `MuvAccount`（Union 账号 + 令牌）、`MuvCredential`（密钥 / 到期 / 掩码展示）、`MuvPhase`（连接阶段）、`MuvEvent`（事件流）、`MuvApiException` |
| `lib/data/muv/muv_oauth_service.dart` | MUA Union OAuth2：本机 loopback 回调 + PKCE(S256)，`login` / `refresh` / `revoke` / `fetchProfile` |
| `lib/data/muv/muv_credential_service.dart` | 凭据服务客户端：`issue`（申请密钥）/ `revoke`（撤销）。响应字段做了多候选兼容（`credential_secret` / `secret` / `key` / `private_key` …） |
| `lib/data/muv/muv_profile_builder.dart` | 把「端点配置 + 本次密钥」翻译成 EasyTier TOML（`[network_identity]` 无 `network_secret`、`[secure_mode]` 开启并写入私钥、`peer_uris`、`ipv4`、`mtu`、`dev_name` 等） |
| `lib/data/muv/muv_session_store.dart` | 会话持久化：`<配置目录>/muv/session.json` 保存端点参数与 Union 账号令牌。**密钥不落盘** |
| `lib/data/state/muv_state.dart` | 业务编排：登录、启动时取密钥、连接、到期自动续签、换密钥重连、退出撤销、事件流 |
| `lib/ui/pages/muv_page.dart` | TierClient 主界面：连接卡片（一键连接 / 断开 / 换密钥重连）、账号登录登出、本次密钥详情（掩码 / 有效期 / 入口节点）、事件流 |
| `lib/ui/pages/muv_endpoints_dialog.dart` | 端点参数编辑对话框（可改所有 §2 表格中的字段） |

改动到的既有文件：

| 文件 | 改动 |
| --- | --- |
| `lib/di.dart` | 注册 `MuvSessionStore` / `MuvOAuthService` / `MuvCredentialService` / `MuvState` |
| `lib/ui/shell/shell.dart` | 新增「TierClient」导航页；`initState` 里 `unawaited(getIt<MuvState>().bootstrap())`，实现**每次启动都重新申请密钥** |
| `lib/main.dart` | 窗口标题改为「TierClient 客户端」，默认窗口 1040×680 |
| `pubspec.yaml` | description 改为 TierClient 通用组网客户端 |
| `windows/runner/Runner.rc` | 显示名 `TierClient Client`（`astral.exe` 文件名故意保留，避免破坏 CMake 产物与自更新逻辑） |

---

## 3. 运行时序

```
启动
 └─ Shell.initState → MuvState.bootstrap()
      ├─ 读 session.json（端点参数 + Union 令牌）
      ├─ 有令牌且未过期？否 → refresh_token 刷新
      ├─ 向凭据服务申请一把新密钥（重置有效期）→ 内存
      └─ autoConnectOnLaunch == true → 直接连接

点击「连接」
 └─ MuvState.connect()
      ├─ 再次申请密钥（保证每台设备每次连接都是新鲜凭据）
      ├─ MuvProfileBuilder 生成 TOML
      ├─ InstanceConnectionService.start(path: 'muv://<network>', configToml: ...)
      ├─ phase = connected，记录密钥到期时间
      └─ 到期前 5 分钟（或剩余 10%）自动续签 → 若在连接中就换密钥重连

退出登录 / 关闭
 └─ 断开实例；revokeOnExit == true 时还会向凭据服务撤销本次密钥
```

连接实例在 Astral 内核里以一个伪路径 `muv://<networkName>` 注册，复用 Astral 的
`InstanceConnectionService`（含 Windows 服务模式、Android VpnService 挂载、进程退出清理）。

---

## 4. 需要对外对接确认的参数（都在 `MuvEndpoints`，界面里可直接改）

| 参数 | 当前默认 | 说明 |
| --- | --- | --- |
| `oauthAuthorizeUrl` | 空 | MUA Union 授权端点，例如 `https://union.example.com/oauth2/authorize` |
| `oauthTokenUrl` | 空 | 令牌端点 |
| `oauthUserinfoUrl` | 空 | 用户信息端点（用于显示昵称 / 头像） |
| `oauthRevokeUrl` | 空 | 可选；空则只清本地状态 |
| `oauthClientId` | 空 | 需在 MUA Union 注册桌面端 client（public + PKCE） |
| `oauthClientSecret` | 空 | public client 留空 |
| `oauthScopes` | 空 | 例如 `openid profile muv.credential` |
| `callbackPort` | 0 | 0 = 系统分配端口（推荐，免端口冲突） |
| `credentialApiBase` | 空 | 凭据管理服务根地址，例如 `https://cred.example.com` |
| `credentialIssuePath` | `/api/muv/v2/credential` | 申请密钥 |
| `credentialRevokePath` | `/api/muv/v2/credential/revoke` | 撤销密钥 |
| `credentialUserinfoPath` | `/api/me` | 可选，校验登录态 |
| `credentialAuthScheme` | `Bearer` | `Authorization: <scheme> <access_token>` |
| `networkName` | `TierClient` | 必须与服务端签发时绑定的网络名一致 |
| `peerUris` | 空 | 入口节点，`tcp://…` / `udp://…` / `wg://…`；凭据响应里的 `peer_uris` 会覆盖它 |
| `dhcp` / `ipv4` | true / 空 | 静态 IP 时关闭 dhcp 并填 `ipv4` |
| `mtu` / `devName` | 1380 / `muv` | 网卡参数 |
| `requestedTtlSeconds` | 2592000（30 天） | 请求的有效期；最终以服务端返回为准 |

凭据签发请求体（POST，JSON，`Authorization: Bearer <access_token>`）：

```json
{
  "label": "muv2-<hostname>",
  "name": "muv2-<hostname>",
  "ttl_seconds": 2592000,
  "network": "TierClient",
  "network_name": "TierClient",
  "client": "muv-desktop",
  "client_version": "2.0.0",
  "platform": "windows",
  "hostname": "<hostname>"
}
```

可接受的响应字段（任一命中即可，按顺序取第一个非空）：

- 密钥：`credential_secret` / `credentialSecret` / `secret` / `credential` / `key` / `private_key` / `privateKey` / `password` / `psk` / `token`
- 凭据 ID：`credential_id` / `credentialId` / `id` / `cred_id` / `name`
- 有效期：ISO 时间字段（`expires_at` / `expire_at` / `expired_at` …）或剩余秒数；缺失时回退 `requestedTtlSeconds`
- 入口节点：`peer_uris` / `peers` / `peer_uri` / `servers` / `entry_nodes`

---

## 5. 构建、版本与运行

本工程已具备完整 CI（`.github/workflows/build.yml`），Windows / Android / Linux 可正常构建，
macOS / iOS 构建链路也已打通；版本号遵循 `<上游 Astral 版本>-tc<TierClient 修订号>`
（如 `1.0.12-tc1.0`），自动跟随上游 Astral 发版，详见 [README.md](README.md)。

本机开发（Windows，Flutter 3.41.0 + Dart ≥ 3.8）：

```bash
flutter pub get
flutter analyze
flutter run -d windows          # 或 macos / linux / android
```

一键 Release 构建（内置本机工具链与 cargokit 预构建）：

```powershell
powershell -ExecutionPolicy Bypass -File build_windows.ps1 -Release
```

注意：Astral 的 EasyTier 内核以 `astral-core`（Windows 服务 / 内嵌库）形式提供，
CI 与 `build_windows.ps1` 会自动下载 `AstralNext/astral-core` 最新 release 内嵌到产物；
首次运行走 `CoreServiceController.ensureProvisioned()` 安装服务，这部分沿用上游实现。

---

## 6. 实例模型：只有一条入网路径（2026-12-06 重构）

早期实现把 TierHub 账户当成与实例并列的一等分类（独立 tab、独立 state、独立虚拟路径
`tierhub://`），能在 Astral 之外另起一套连接流程。这是错误的，已拆除：

**唯一事实来源是实例目录里的 TOML 文件**（`<配置目录>/src/<实例名>.toml`）。
账户不是一类实例，只是「谁签发了这份凭据」这一条信息，它写在实例文件自己的 `[muv]` 段里：

```toml
[secure_mode]
local_private_key = "…"      # 凭据本体，仍是 EasyTier 原生字段

[muv]                         # 附加段，EasyTier 解析时忽略
source = "account"            # native / manual / account
account = "alice"
account_id = "u_1"
server = "https://hub.example"
credential_id = "c_42"
credential_label = "账户 alice"
issued_at = "2026-12-06T03:00:00Z"
expires_at = "2026-12-13T03:00:00Z"
```

设计约束（改代码时不要破坏）：

1. **不允许新增入网入口**。启停一律走实例页 → `InstanceConnectionService`，
   `TierhubState` 只负责账户与凭据，不再持有 `InstanceConnectionService`，
   不再有 `connect()/disconnect()/reconnect()`、`instancePath`、`autoConnectOnLaunch`。
2. **未知字段必须原样保留**。`InstanceTomlConfig.fromToml()` 只解析已知字段，
   因此 `preservedToml` / `_preserveUnknown()` 负责把不认识的顶层键与 section
   原样写回，配置编辑器保存一次不会吃掉 `[muv]` 或用户手写的其他段。
3. **账户面板是实例页内的 overlay**，不是独立 tab（`TierhubAccountPanel`）。
   它只做登录、看凭据、看事件；产出物是普通实例文件。
4. **来源只做徽标，不做分组**。`InstanceCatalogItem.meta.sourceLabel`
   在实例卡片上显示「手动凭据 / 账户 abc」，实例列表始终是同一张列表。

---

## 7. 已知限制 / 待决事项

1. **端点参数全为空默认值**：没有编造任何 URL，首次运行需在「TierClient → 参数」里填写，或改 `muv_endpoints.dart` 的 `defaults()`。
2. **签名 Secrets**：仓库未配置 Android 正式签名密钥时，CI 会告警并回退 debug 签名，正式发布需在 GitHub Secrets 配齐 4 项密钥。
3. **品牌未完全替换**：部分面板 / 节点 / 设置页仍沿用 Astral 原貌，窗口标题、安装包与快捷方式已改为 TierClient。
4. **密钥不落盘**：进程重启即丢旧密钥，符合「每次启动重新签发」设计；若需离线续用需另行设计安全存储。
5. **Android**：复用 Astral 的 VpnService 挂载路径。`dhcp = true` 时引擎侧没有顶层静态 `ipv4`，旧逻辑会跳过 VPN 挂载；现已由 `TomlConfigService.ensureVpnIpv4` 在启动引擎前派生并写入静态 `ipv4`、同时关闭 `dhcp`（ff1102b），因此安卓端挂 VPN 不再依赖手改配置。
6. **多账号 / 多网络**：当前只支持一个 Union 账号 + 一个 TierClient 网络；扩展需在 `MuvState` 里把单例改成列表。
7. **账户实例签发凭据**：`/client/credentials/ensure` 在已有有效凭据时返回 `reuse` 且**不下发 secret**；新建账户实例（`force`）必须先让服务端新签。客户端现按「`force` 字段 + 复用无密钥则吊销后重签」处理（2935c7d），吊销会影响同账户其它设备上的那份凭据，那些设备下次连接会自动重新签发。
8. **Android 后台网络**：ColorOS/realme 默认限制后台流量，UID 被 `APP_BACKGROUND` 拦截时 DNS 报 `Operation not permitted`；需 `cmd netpolicy add restrict-background-whitelist <uid>`，否则连上也会解析失败。
9. **账户面板存在两套登录态**：`TierhubState` 对应 Web Cookie 会话（`%ProgramData%\TierClient\tierhub\session.json`），`TierhubClientState` 对应 OAuth 客户端账号 Bearer（`client_session.json`），二者互不相同。账户面板的「账户 / 当前凭据」统一以 OAuth 客户端账号为准：OAuth 已登录但 Web Cookie 未启用时，账户卡片明确提示「Web Cookie 会话未启用」，「当前凭据」展示该客户端账号的凭据状态，不再误报「未登录，没有凭据」；OAuth 已登录时按钮为「同步账户」，「刷新令牌」成功后提示「令牌已刷新：剩余 X」（0d923ae）。
*（内容由AI生成，仅供参考）*
