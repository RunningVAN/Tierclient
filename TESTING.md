---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 4a51877c63f78dcbd7bc8ccffcc1ce58_b1d64643f69c11f181d1525400cd780f
    ReservedCode1: ey0bPx/jrlspe53itWYXHUg3mVVCf15XMzTFaT7JEp4QpXIuu35tdWD5m2ybA4dhFG8fnMdWrpQopjWCPyw3Q9sATSOvkz4kP5toJjBAYrNg7Ez9ItRtL5ogm3RjH50d+5wq2BT2TWoScDnih0VsbN1vxzDP5tmlyD1QfhjLGlrQCmYk/AiOCgpBfqg=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 4a51877c63f78dcbd7bc8ccffcc1ce58_b1d64643f69c11f181d1525400cd780f
    ReservedCode2: ey0bPx/jrlspe53itWYXHUg3mVVCf15XMzTFaT7JEp4QpXIuu35tdWD5m2ybA4dhFG8fnMdWrpQopjWCPyw3Q9sATSOvkz4kP5toJjBAYrNg7Ez9ItRtL5ogm3RjH50d+5wq2BT2TWoScDnih0VsbN1vxzDP5tmlyD1QfhjLGlrQCmYk/AiOCgpBfqg=
---

# TierClient 测试说明

面向「改完怎么验证」：本文件说明测试分层、本机运行方式、以及必须人工过一遍的 GUI 验收清单。

## 一、本机运行方式

本机 `flutter.bat` 会被 engine.stamp 卡住，直接调 `flutter_tools.snapshot`：

```powershell
$env:FLUTTER_ROOT='D:\tools\flutter\flutter'
$env:PUB_CACHE='D:\tools\pub-cache'
$dart='D:\tools\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe'
$tools='D:\tools\flutter\flutter\bin\cache\flutter_tools.snapshot'

cd D:\runni\StudioProjects\Tier-client
& $dart $tools --suppress-analytics --no-version-check test --no-pub            # 全量
& $dart $tools --suppress-analytics --no-version-check test --no-pub test\tierhub_state_test.dart
```

前置条件：`tierhub_live_interop_test.dart` 会打真实后端，需本机
`127.0.0.1:8000` 的 TierHub 在跑（`GET /healthz` 返回 healthy）。后端没起时该文件报
`Connection refused`，属环境问题而非代码回归。

## 二、测试分层

| 文件 | 层 | 覆盖内容 |
| --- | --- | --- |
| `tierhub_state_test.dart` | 状态机 | 启动恢复、登录/注册、会话失效、退登撤销、续期轮换、周期过期 |
| `tierhub_account_panel_gui_test.dart` | GUI（widget） | 面板文案、按钮可见/可点、登录取证对话框、服务地址对话框、错误提示回落 |
| `tierhub_live_interop_test.dart` | 契约（真实后端） | 注册→登录→/me→join-params→签发凭据，以及无 CSRF 的写请求被拒 |
| `instance_toml_muv_test.dart` | 配置 | `[muv]` 段写入与 Astral 原实例隔离 |
| `dashboard_layout_and_secret_test.dart` | 布局/脱敏 | 看板布局规则、secret 展示脱敏 |
| `instance_connection_logic_test.dart` | 连接逻辑 | 实例连接状态推导 |
| `instance_peers_helpers_test.dart` | 展示辅助 | peer 列表文案与排序 |
| `instance_toml_config_test.dart` | 配置 | TOML 解析/序列化 |
| `core_host_parse_test.dart` / `core_service_health_test.dart` | 内核 | host 解析、内核健康判定 |
| `app_settings_service_test.dart` / `app_version_test.dart` / `windows_startup_launch_test.dart` | 应用层 | 设置读写、版本号、开机自启 |

`tool/probe_toml_dump.dart` 是一次性排错工具（依赖硬编码账号），**不**参与 `flutter test`，
留在 `test/` 会被全量跑挂。

## 三、必须盯住的三条回归线

1. **签发成功后必须退出 issuing 态**
   `_issueCredential()` 成功分支要复位 `phase = idle`。漏了会让 `isBusy` 常真：
   界面上「续期」「退出登录」永久置灰，`renewNow()` / `signOut()` 直接 return 不执行。
   （已由 `tierhub_state_test.dart` 的续期用例断言，勿删。）

2. **先签发后撤销**
   续期必须新凭据生效再撤销旧凭据，签发失败时旧凭据保留、不得撤销，否则出现无凭据空窗。

3. **401 必须回落成未登录**
   `/me` 返回 401 时清 cookie、清本地会话、提示重新登录，界面同步回到登录入口。

## 四、GUI 手工验收清单

自动化只能覆盖 widget 层；真实窗口（Debug/Release `tierclient.exe`）请至少过一遍下表。
当前工具链不允许对 `tierclient.exe` 做自动化点击，这一节必须人工执行。

| # | 操作 | 预期 |
| --- | --- | --- |
| 1 | 冷启动，未登录 | 账户卡显示登录说明与「登录」「注册新账号」；凭据卡显示「未登录，没有凭据。」 |
| 2 | 点「登录」，空提交 | 弹窗内提示「账号与密码不能为空」，不发请求 |
| 3 | 正确账号密码登录 | 弹窗关闭，提示「登录成功」，出现「退出登录」，显示用户名与角色 |
| 4 | 登录后签发一份凭据 | 凭据卡出现凭据 ID/类型/到期/剩余；**「续期」「退出登录」保持可点**（本轮修复点） |
| 5 | 连点「续期」 | 新凭据替换旧凭据，事件里出现「已撤销旧凭据」；按钮不会卡在灰态 |
| 6 | 配额打满后再续期 | 提示含 403 与「配额」字样，旧凭据仍在、仍可用 |
| 7 | 点「服务地址」改地址后保存 | 提示「服务地址已保存」，重开对话框值是新的；点「取消」不改配置 |
| 8 | 服务端停掉后点刷新 | 提示网络错误，界面不白屏、按钮恢复可点 |
| 9 | 退出登录（开启 revokeOnExit） | 服务端凭据被撤销，本地会话清空，界面回到未登录 |
| 10 | 关掉客户端再开 | 若已保存会话则自动恢复登录并后台刷新资料；不自动入网 |

## 五、已知限制

- 真实窗口的自动点击不可用（工具侧限制），GUI 只做到 widget 级断言 + 人工清单。
- `tierhub_live_interop_test.dart` 依赖本机后端；CI 环境需先起后端或跳过该文件。
- 探测用的临时脚本不要放回 `test/`。
*（内容由AI生成，仅供参考）*
