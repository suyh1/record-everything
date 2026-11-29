# GitHub Actions 打包与发布

工作流为 [Build installers](../.github/workflows/packages.yml)。推送到 main 或在 Actions 页面选择 main 后点 **Run workflow**，会得到一次可下载的五端试包。只有推送与 `pubspec.yaml` 版本相符的 `v主.次.修订` 标签才进入 GitHub Releases 发布作业。五端共享同一个 Git 提交、Flutter 版本和依赖锁文件。

| 目标与产物 | 构建环境 | 安装包内的内容与运行基线 |
| --- | --- | --- |
| Windows x64 安装程序 `.exe` | windows-2022，Flutter Windows + Inno Setup | 完整 Release 目录、引擎、资源、SQLite、应用本地的 MSVC CRT。用户级安装，适配 Windows 10/11 x64 |
| Linux amd64 `.deb` | ubuntu-22.04，原生 x64 编译 | Flutter bundle、SQLite、GTK 等动态库及其依赖、GSettings schema、桌面入口。基线为 glibc ≥ 2.35、EGL/OpenGL 和可用图形会话 |
| Linux arm64 `.deb` | ubuntu-22.04-arm，原生 AArch64 编译 | 相同的目录布局和依赖收集逻辑，Debian 包内 Architecture 为 arm64。两种 DEB 均在 Ubuntu 22.04 与 Debian 12 的图形测试环境验收 |
| Apple Silicon `.dmg` | macos-15，arm64 模式 | 内含可拖入 Applications 的 .app、Flutter frameworks、SQLite 和字体。最低目标 macOS 12，试包采用本机签名，正式包使用 Developer ID 和公证票据 |
| Android 通用 `.apk` | ubuntu-24.04，JDK 17 + Android SDK | 单个 APK 内含 armeabi-v7a、arm64-v8a、x86_64 原生代码与资源，面向 Android 7.0（API 24）及以上 |

终端设备只需具备对应架构的图形操作系统及驱动。Windows 的应用级 DLL 放在 EXE 旁边。Linux 引擎和 SQLite 放入应用的 `lib` 目录，GTK 等后备库放入 `runtime`。启动器优先使用系统图形驱动所匹配的库，桌面缺少的应用库从包内加载。安装流程可离线进行，用户无需另装 Flutter、Dart、Java、数据库、VC++ 运行库或 GTK。其他发行版与其它系统版本的兼容范围由实机测试逐步确认。

## 每次试包

Linux 启动器在有可读 GPU 设备时启用 OpenGL，在无 GPU 的远程桌面和虚拟机中选择 Flutter 软件渲染。打包测试在两个发行版上覆盖默认启动路径，并在 Ubuntu 额外用 Mesa 验证 OpenGL 路径。

1. 从 `.flutter-version` 安装对应 SDK，使用 `flutter pub get --enforce-lockfile`。先运行静态分析和 SQLite、交互测试。
2. 并行编译五种包。Windows 静默安装最终 EXE，检查运行库后启动；Linux 两种架构分别在只有虚拟显示和软件 GPU 的新容器中以 `--network none` 安装 DEB 并启动；macOS 挂载最终 DMG，从挂载目录启动并检查 arm64 切片。桌面烟测等待首帧并查询 SQLite。
3. Android 检查实际 APK 的签名与三种 ABI，在 x86_64 模拟器中关闭网络、安装并启动，读取“我的资料库”界面。真机 ARM 的 GPU、输入法与大字体在正式发版前另做体验验收。
4. 每个成功的目标上传独立的 `installer-*` artifact。在本次运行的 Summary → Artifacts 下载。Windows、macOS 的托管构建机包含工具链，因此正式发版还需在干净的目标桌面离线复验；Windows 核对安装包自带 DLL 的加载位置，macOS 从带下载隔离标记的 DMG 首次打开。

## 正式发版

1. 递增 `pubspec.yaml` 的版本和 Android 构建号，例如 `0.2.0+2`。先让该提交的 main 试包通过。
2. 在仓库 Settings → Secrets and variables → Actions 配置签名资料。Android 使用长期密钥的 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEY_ALIAS`、`ANDROID_STORE_PASSWORD`、`ANDROID_KEY_PASSWORD`。备份密钥以便未来覆盖升级。试包使用 runner 的临时调试证书，不能覆盖由不同证书签名的安装。
3. macOS 使用含私钥的 Developer ID Application 证书 `APPLE_CERT_P12`（Base64）、`APPLE_CERT_PASSWORD`、`APPLE_IDENTITY`（证书完整名称），以及公证所用 `APPLE_ID`、`APPLE_TEAM_ID`、`APPLE_APP_PASSWORD`。Windows 当前生成未签名安装器，系统可能显示发布者提示。Windows 代码签名可在后续接入。
4. 给通过验证的提交推送对应标签，例如 `v0.2.0`。Actions 校验版本，重新打包，使用发行证书签名 APK、为 macOS 签名并公证。签名或平台验证失败时发布作业不会执行。
5. 发布作业仅接收本次运行的 artifacts，核对五个精确文件名和非零大小，生成 `SHA256SUMS`。先把安装包和校验文件传入草稿，再公开同标签 Release。重试可续传草稿，已公开版本保持原样。

可用 `sha256sum -c SHA256SUMS` 对下载到同一目录的五个文件核验。Windows 单文件可用 `Get-FileHash -Algorithm SHA256 文件名` 比对。

构建和签名参考：[Flutter Windows 分发](https://docs.flutter.dev/deployment/windows)、[Android 签名](https://docs.flutter.dev/deployment/android)、[Apple 公证流程](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)、[GitHub Actions artifacts](https://docs.github.com/en/actions/tutorials/store-and-share-data)。
