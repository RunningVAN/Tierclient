# TierClient 客户端 Windows 构建脚本
# 用法: powershell -ExecutionPolicy Bypass -File build_windows.ps1 [-Release]
param(
    [switch]$Release
)

# 保持 Continue：cargo / MSBuild 会把正常进度写到 stderr，Stop 会误判为终止错误；
# 各步骤均通过 $LASTEXITCODE 显式判定成败。
$ErrorActionPreference = 'Continue'

# 本机环境不允许覆盖已存在的 Flutter engine.stamp：flutter.bat 会调用
# bin/internal/update_engine_version.ps1，其中用 Move-Item 覆盖 engine.stamp，
# 第二次调用起必然报 "Cannot create a file when that file already exists"，
# 最终以 "Unable to determine engine version" 失败（pub get 成功、build 立刻挂）。
# 因此这里绕开 flutter.bat，直接用 SDK 自带的 dart + flutter_tools.snapshot 执行命令。
$env:FLUTTER_ROOT = 'D:\tools\flutter\flutter'
$dartExe      = Join-Path $env:FLUTTER_ROOT 'bin\cache\dart-sdk\bin\dart.exe'
$flutterTools = Join-Path $env:FLUTTER_ROOT 'bin\cache\flutter_tools.snapshot'
if (-not (Test-Path $dartExe))      { throw "找不到 $dartExe" }
if (-not (Test-Path $flutterTools)) { throw "找不到 $flutterTools（先跑一次 flutter --version 生成 flutter_tools.snapshot）" }
function Invoke-Flutter { & $dartExe $flutterTools --suppress-analytics @args; if ($LASTEXITCODE -ne 0) { throw "flutter $($args -join ' ') 失败，退出码 $LASTEXITCODE" } }

# protoc 探测：D:\tools\protoc\bin\protoc.exe 在本机会在执行 --version 时访问冲突崩溃，
# 因此候选目录里挑第一个能正常跑 --version 的版本（3.20.3 已验证可用）。
$protocRoot = $null
foreach ($cand in @("D:\tools\protoc320", "D:\tools\protoc")) {
    $exe = Join-Path $cand 'bin\protoc.exe'
    if (Test-Path $exe) {
        $ver = & $exe --version 2>$null
        if ($LASTEXITCODE -eq 0 -and "$ver" -match 'libprotoc') { $protocRoot = $cand; break }
    }
}
if (-not $protocRoot) { throw "未找到可用的 protoc（需要能正常执行 --version 的版本）" }

# 依赖工具路径（本机已装）
$env:PATH            = "D:\7-Zip;$protocRoot\bin;C:\Users\runni\.cargo\bin;D:\tools\flutter\flutter\bin;D:\tools\git\cmd;" + $env:PATH
$env:PUB_CACHE       = "D:\tools\pub-cache"
$env:PROTOC          = Join-Path $protocRoot 'bin\protoc.exe'   # prost-wkt-types / easytier 需要
$env:PROTOC_INCLUDE  = Join-Path $protocRoot 'include'
$env:LIBCLANG_PATH   = "D:\tools\pyclang\clang\native"       # kcp-sys(bindgen) 需要
# rustc 1.99.1 在本工程开启增量编译时会 ICE（rustc_metadata rmeta::encoder::encode_metadata
# "no entry found"），表现为预构建阶段退出码 101。禁用增量 + 单作业可稳定通过。
$env:CARGO_INCREMENTAL = '0'
$env:CARGO_BUILD_JOBS  = '1'

# bindgen(pyclang 自带 clang) 找不到 MSVC/SDK 头文件（stddef.h）时 kcp-sys 会挂，
# 显式把 VC 与 Windows SDK 的 include 目录喂给它。
$msvcInc = (Get-ChildItem "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Tools\MSVC" -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1).FullName
$sdkInc = (Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\Include" -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1).FullName
if ($msvcInc -and $sdkInc) {
    $msvcInc = Join-Path $msvcInc 'include'
    $env:INCLUDE = "$msvcInc;$sdkInc\ucrt;$sdkInc\um;$sdkInc\shared"
    $env:BINDGEN_EXTRA_CLANG_ARGS = "-I`"$msvcInc`" -I`"$sdkInc\ucrt`" -I`"$sdkInc\um`" -I`"$sdkInc\shared`""
}

# Rust 必须是 msvc toolchain（cargokit 使用 rustup 的 "stable" 别名）
$default = (& cargo --version) 2>$null
$tc = & rustup show active-toolchain
if ($tc -notmatch 'msvc') {
    Write-Host "当前 Rust 默认 toolchain 为 $tc，切换为 stable-x86_64-pc-windows-msvc" -ForegroundColor Yellow
    rustup default stable-x86_64-pc-windows-msvc
}

# 工程必须位于短英文路径下（路径过长会导致 MSBuild FileTracker FTK1011）
Set-Location -Path $PSScriptRoot

Invoke-Flutter pub get

# 内核（astral-core.exe）：CMake 只认 ASTRAL_CORE_EXE 或同级 astral-core/target 产物，
# 本仓库没有内核源码，默认用本机已装的原生内核二进制随包分发。
if (-not $env:ASTRAL_CORE_EXE) {
    foreach ($coreCand in @(
        (Join-Path $PSScriptRoot 'astral-core\target\release\astral-core.exe'),
        (Join-Path $PSScriptRoot 'astral-core\target\debug\astral-core.exe'),
        (Join-Path $env:ProgramFiles 'nextAstral\astral-core.exe')
    )) {
        if ($coreCand -and (Test-Path $coreCand)) { $env:ASTRAL_CORE_EXE = $coreCand; break }
    }
}
if ($env:ASTRAL_CORE_EXE) {
    Write-Host "内核: $env:ASTRAL_CORE_EXE" -ForegroundColor Green
} else {
    Write-Host "警告: 未找到 astral-core.exe，产物不会带内核（运行时会报找不到内核）" -ForegroundColor Yellow
}

# cargokit 在 MSBuild 阶段可能两次并发触发 cargo 写同一个 target-dir，
# kcp-sys 的 cc-rs 会在复制静态库时报
# "Could not copy or create a hard-link to the generated lib file"，
# 导致整次 flutter build 失败（本机已复现，单独跑 cargo 则必然成功）。
# 先单进程把 Rust 插件预构建一次，让 flutter build 命中增量缓存规避该竞态。
$pkgConfigPath = Join-Path $PSScriptRoot '.dart_tool\package_config.json'
if (Test-Path $pkgConfigPath) {
    $cfg = Get-Content $pkgConfigPath -Raw | ConvertFrom-Json
    $pkg = $cfg.packages | Where-Object { $_.name -eq 'astral_rust_core' } | Select-Object -First 1
    if ($pkg -and $pkg.rootUri) {
        $rootUri = $pkg.rootUri
        if ($rootUri -match '^file://') { $rootPath = ([uri]$rootUri).LocalPath } else { $rootPath = Join-Path $PSScriptRoot $rootUri }
        $rustManifest = Join-Path $rootPath 'rust\Cargo.toml'
        # cargokit 的 CARGOKIT_TEMP_DIR 就是 .../astral_rust_core/cargokit_build，
        # target-dir 必须与之完全一致并显式传 --release，MSBuild 才会命中预构建缓存。
        $rustTargetDir = Join-Path $PSScriptRoot "build\windows\x64\plugins\astral_rust_core\cargokit_build"
        if (Test-Path $rustManifest) {
            Write-Host "预构建 Rust 插件: $rustManifest" -ForegroundColor Cyan
            $cargoArgs = @('run', 'stable', 'cargo', 'build',
                           '--manifest-path', $rustManifest, '-p', 'astral_rust_core',
                           '--target', 'x86_64-pc-windows-msvc', '--target-dir', $rustTargetDir)
            if ($Release) { $cargoArgs += '--release' }
            & rustup @cargoArgs
            if ($LASTEXITCODE -ne 0) { throw "Rust 插件预构建失败，退出码 $LASTEXITCODE" }
        }
    }
}

if ($Release) {
    Invoke-Flutter build windows --release
    Write-Host "产物: $PSScriptRoot\build\windows\x64\runner\Release\tierclient.exe"
} else {
    Invoke-Flutter build windows --debug
    Write-Host "产物: $PSScriptRoot\build\windows\x64\runner\Debug\tierclient.exe"
}
