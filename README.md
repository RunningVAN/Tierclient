# TierClient 通用组网客户端

基于 [AstralNext/Astral](https://github.com/AstralNext/Astral) 二次开发的跨平台组网客户端，
在保留上游实例管理 / 内核托管 / 多平台能力的基础上，接入 MUA Union OAuth → 凭据服务签发
EasyTier 密钥 → 凭密钥加入 TierClient 网络的完整链路，并统一为 TierHub 账户登录方式。

- 上游客户端：[AstralNext/Astral](https://github.com/AstralNext/Astral)
- 上游内核：[AstralNext/astral-core](https://github.com/AstralNext/astral-core)
- 架构与凭据链路：[README_TIERCLIENT.md](README_TIERCLIENT.md)
- 本机构建笔记：[BUILD_NOTES.md](BUILD_NOTES.md)
- 测试与验收清单：[TESTING.md](TESTING.md)

## 版本号规则

版本格式：**`<上游 Astral 版本>-tc<TierClient 修订号>`**，例如 `1.0.12-tc1.0`。

| 组成 | 来源 | 更新方式 |
| --- | --- | --- |
| `1.0.12` | 上游 [AstralNext/Astral](https://github.com/AstralNext/Astral) 最新 release | 自动跟随：`.github/workflows/sync-version.yml` 每天检查上游版本，变化时同步到 `pubspec.yaml` 并提交（`[skip ci]`）；`build.yml` 编译时也会实时解析一次，避免等待定时任务 |
| `tc1.0` | `pubspec.yaml` 中的 `-tc<N.M>` 后缀 | 仅当 TierClient 自身在**同一上游版本**上再发版时手工递增，如 `1.0.12-tc1.1`；上游版本变化时沿用当前 tc 修订号 |

所有版本计算统一走 `.github/scripts/resolve_version.sh`。`-tc<N.M>` 是 fork 修订号而非
预发布标记，因此 `v1.0.12-tc1.0` 会作为正式 Release 发布，应用内更新检查也能正常识别。

## 构建

### 本机（Windows）

需要 Flutter 3.41.0、Rust（`stable-x86_64-pc-windows-msvc`）、protoc、libclang、7-Zip、Inno Setup 6。
仓库提供一键脚本，已内置本机工具路径与 cargokit 预构建：

```powershell
powershell -ExecutionPolicy Bypass -File build_windows.ps1          # Debug
powershell -ExecutionPolicy Bypass -File build_windows.ps1 -Release # Release
```

或直接用 Flutter：

```bash
flutter pub get
flutter run -d windows
```

Windows 安装包（需先 `flutter build windows --release`）：

```bash
ISCC installer/astral.iss /DMyAppVersion=1.0.12-tc1.0
```

### CI

`.github/workflows/build.yml`：Actions →「Build TierClient」→ Run workflow，可单选平台
（`windows-x64` / `android-arm64` / `linux-x64` / `macos-arm64` / `ios-arm64` / `all`）。
推送 `main` 或 `v*` 标签会触发全平台构建。产物以 `tierclient-<platform>` 命名，上传为
Actions Artifacts（保留 14 天），不会自动创建 Release。

### Android 签名

CI 从 GitHub Secrets 读取 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、
`ANDROID_KEY_PASSWORD`、`ANDROID_KEY_ALIAS` 写出 `android/key.properties` 与
`upload-keystore.jks`。**缺少密钥时签名步骤告警并回退 debug 签名**，便于直接
安装验证构建链路；正式发布请配齐上述 Secrets。

本地可复制 `android/key.properties.example` → `android/key.properties`（勿提交密钥）。

## 发布

Actions →「发布 TierClient」→ Run workflow，`tag_name` **留空**即自动按
`v<上游 Astral 版本>-tc<tc 修订号>` 生成标签（如 `v1.0.12-tc1.0`），从 `build.yml`
最新成功的 artifacts 拉取已有平台的包并重命名为 `tierclient-<版本>-<平台>` 挂载到 Release。
缺失平台的产物只会告警跳过，不会阻断发布。

发布后请将新 Release 的下载地址与文件大小回填到 `update.json`，供应用内更新检查使用。
