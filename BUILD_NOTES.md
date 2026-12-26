# TierClient 客户端 — 构建与运行说明

## 当前状态

GitHub Actions 的 Windows / Android Release 构建已通过（`build.yml`），产物在 Actions Artifacts；
本机 Debug 构建可正常启动，窗口标题为“TierClient 客户端”，首屏为 TierClient 面板。
版本号与发布流程见 [README.md](README.md)（`<上游 Astral 版本>-tc<TierClient 修订号>`）。

- 本机源码工程：`D:\runni\StudioProjects\Tier-client`
- 本机 Release 产物：`build\windows\x64\runner\Release\tierclient.exe`（同目录需保留全部 dll 与 data 文件夹）

## 一键构建

```powershell
powershell -ExecutionPolicy Bypass -File build_windows.ps1
# Release: 追加 -Release
```

脚本已内置全部环境变量，无需手动配置。

## 本机构建依赖（均已安装）

| 依赖 | 路径 / 值 | 用途 |
|---|---|---|
| Flutter SDK | `D:\tools\flutter\flutter` | 构建主机 |
| VS 2022 BuildTools | MSVC 14.44 + Win10 SDK 10.0.26100 | C++ 编译 / 链接 |
| Rust 默认 toolchain | `stable-x86_64-pc-windows-msvc` | cargokit 编译 Rust 核心 |
| protoc | `D:\tools\protoc320\bin\protoc.exe` | prost-wkt-types、easytier 构建脚本 |
| libclang | `D:\tools\pyclang\clang\native\libclang.dll`（pip 包 libclang 18.1.1） | kcp-sys 的 bindgen |
| 7-Zip | `D:\7-Zip\7z.exe` | thunk-rs 解压 EasyTier 预编译库 |
| PUB_CACHE | `D:\tools\pub-cache` | Dart 依赖缓存 |

## 构建踩坑记录（按出错顺序）

1. **FTK1011（FileTracker 写入 tlog 失败）**：工程放在 `C:\Users\...\AppData\Roaming\Tencent\Marvis\User\<openid>\workspace\conv_xxx\output\tierclient` 这种超长中文软链路径下，MSBuild 的中间路径逼近 260 字符上限。迁移到 `D:\work\tierclient` 后消失。**这是最重要的一条：工程必须放短英文路径。**
2. **`can't find crate for core/std`**：本机 Rust 默认 toolchain 原为 `stable-x86_64-pc-windows-gnu`，只有 gnu target。已 `rustup default stable-x86_64-pc-windows-msvc`（原值可随时改回 gnu）。
3. **prost-wkt-types 编译失败**：缺 protoc，装 `protoc 36.2` 到 `D:\tools\protoc` 并设 `PROTOC`。
4. **kcp-sys 失败：`Unable to find libclang`**：bindgen 需要 libclang.dll。用 `pip install --target D:\tools\pyclang libclang` 取得 dll，设 `LIBCLANG_PATH`。
5. **easytier 失败：`7z is needed to unpack libraries`**：thunk-rs 下载 17.8MB 预编译库后要解压，需 PATH 里有 `7z.exe`（`D:\7-Zip`）。
6. **改 `project()` / `BINARY_NAME` 后 CMake 报 `No target "astral"`**：旧缓存残留。清掉 `build\windows\x64\CMakeCache.txt`、`build\windows\x64\runner`、`build\windows\x64\CMakeFiles` 再构建（本次旧目录已移到会话 temp 下的 `stash_build_*` 目录，未删除）。
7. **Git 依赖拉不到**：`github.com` 的 git 端口曾不通，一度把 `pubspec.yaml` 的 `astral_rust_core`、`vpn_service_plugin` 改为 `path: deps/...`；现已恢复为 `AstralNext` 的 git 依赖，缓存在 `D:\tools\pub-cache\git`。
8. **cargokit target-dir 不匹配**：`build_windows.ps1` 原先把预构建产物放在 `cargokit_build\<conf>\x86_64-pc-windows-msvc\...`，而 MSBuild/cargokit 实际使用 `cargokit_build\x86_64-pc-windows-msvc\<conf>\`，缓存未命中导致 MSBuild 并发编译 Rust 时失败（`could not compile icu_properties_data`）。现已修正为 `cargokit_build` 并显式传 `--release`；偶发 `rustc` 报 `STATUS_ACCESS_VIOLATION` 时重跑即可（增量缓存会保留已完成部分）。

## 品牌改动清单

- 应用名 / 窗口标题：`TierClient`、`TierClient 客户端`（`windows/runner/main.cpp`、`Runner.rc`：CompanyName / FileDescription / ProductName / InternalName / OriginalFilename 全部为 TierClient / muv）
- 可执行文件：`tierclient.exe`（`windows/CMakeLists.txt` 的 `project(muv)` 与 `BINARY_NAME "muv"`）
- 图标：三角节点 + 中心核，源图 `assets/muv_logo_1024.png`，已生成 Android web macos windows 各尺寸
- 首屏：`ShellTab` 常量重排，`muv=0` 为首屏，`initial=muv`
- 启动即显示 TierClient 面板，需要配置的端点 / Union 令牌 / OAuth 地址在设置页填写（默认留空，未编造任何地址）；密钥仅内存持有，`session.json` 只存端点与令牌
