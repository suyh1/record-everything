# GitHub Actions 打包与发布

推送到 main 或在 Actions 页面选择 main 后点 **Run workflow**，会构建四个桌面安装包和三个 Android APK，共七个安装文件。五个构建目标共享同一个 Git 提交、Flutter 版本和依赖锁文件。推送与 `pubspec.yaml` 版本相符的 `v主.次.修订` 标签后，进入 GitHub Releases 发布作业。[Build installers](../.github/workflows/packages.yml)

| 目标与产物 | 构建环境 | 安装包内的内容与运行基线 |
| --- | --- | --- |
| Windows x64 安装程序 `.exe` | windows-2022，Flutter Windows + Inno Setup | 完整 Release 目录、引擎、资源、SQLite、应用本地的 MSVC CRT。用户级安装，适配 Windows 10/11 x64 |
| Linux amd64 `.deb` | ubuntu-22.04，原生 x64 编译 | Flutter bundle、SQLite、GTK 等动态库及其依赖、GSettings schema、桌面入口。基线为 glibc ≥ 2.35、EGL/OpenGL 和可用图形会话 |
| Linux arm64 `.deb` | ubuntu-22.04-arm，原生 AArch64 编译 | 相同的目录布局和依赖收集逻辑，Debian 包内 Architecture 为 arm64。两种 DEB 均在 Ubuntu 22.04 与 Debian 12 的图形测试环境验收 |
| Apple Silicon `.dmg` | macos-15，arm64 模式 | 内含可拖入 Applications 的 .app、Flutter frameworks、SQLite 和字体。最低目标 macOS 12。试包与正式包均使用 Xcode 的 ad-hoc 签名，DMG 直接在 GitHub 分发 |
| Android 按 ABI 分包，三个 `.apk` | ubuntu-24.04，JDK 17 + Android SDK | 每个 APK 含对应架构的原生代码和应用资源，可独立安装，面向 Android 7.0（API 24）及以上 |

终端设备只需具备对应架构的图形操作系统及驱动。Windows 的应用级 DLL 放在 EXE 旁边。Linux 引擎和 SQLite 放入应用的 `lib` 目录，GTK 等后备库放入 `runtime`。启动器优先使用系统图形驱动所匹配的库，桌面缺少的应用库从包内加载。Linux 导入书单、选择书封与保存文件使用桌面会话的 XDG 文件选择门户，DEB 在推荐依赖中列出了门户及其桌面后端。安装流程可离线进行，用户无需另装 Flutter、Dart、Java、数据库、VC++ 运行库或 GTK。其他发行版与其它系统版本的兼容范围由实机测试逐步确认。

## 选择 Android 安装包

| 设备支持的 ABI | 应下载的文件 |
| --- | --- |
| `arm64-v8a`，多数现代 Android 手机和平板 | `record-everything-<版本>-android-arm64-v8a.apk` |
| `armeabi-v7a`，运行 32 位 ARM 系统的设备 | `record-everything-<版本>-android-armeabi-v7a.apk` |
| `x86_64`，使用 64 位 x86 系统的设备或模拟器 | `record-everything-<版本>-android-x86_64.apk` |

设备已连接 ADB 时，运行 `adb shell getprop ro.product.cpu.abilist`。按输出顺序，选择第一个与上表匹配的 ABI。例如输出 `arm64-v8a,armeabi-v7a,armeabi` 时，下载 `arm64-v8a` 包。下载同一版本中匹配的一个 APK 即可安装。

## 每次试包

Linux 启动器在有可读 GPU 设备时启用 OpenGL，在无 GPU 的远程桌面和虚拟机中选择 Flutter 软件渲染。打包测试在两个发行版上覆盖默认启动路径，并在 Ubuntu 额外用 Mesa 验证 OpenGL 路径。

1. 从 `.flutter-version` 安装对应 SDK，使用 `flutter pub get --enforce-lockfile`。先运行静态分析和 SQLite、交互测试。
2. 并行构建五个目标。Windows 静默安装最终 EXE，检查运行库后启动。Linux 两种架构分别在只有虚拟显示和软件 GPU 的新容器中以 `--network none` 安装 DEB 并启动。macOS 挂载最终 DMG，从挂载目录启动并检查 arm64 切片。桌面烟测等待首帧并查询 SQLite。
3. Android 分别检查三个 APK 的签名及包内原生库与文件名中的 ABI 是否匹配。在 x86_64 模拟器中关闭网络，安装 x86_64 包并启动，通过无障碍树读取“我的馆藏”首页标题。真机 ARM 的 GPU、输入法与大字体在正式发版前另做体验验收。
4. 每个成功的目标将独立的 `installer-*` artifact 上传至 GitHub。试包交付 Actions 运行链接，正式版本交付 Release 链接，由使用者自行下载。正式发版前可在干净的桌面离线复验，Windows 核对安装包自带 DLL 的加载位置，macOS 从下载的 DMG 首次打开。

## 正式发版

1. 递增 `pubspec.yaml` 的版本和 Android 构建号，例如 `0.2.0+2`。先让该提交的 main 试包通过。
2. 在仓库 Settings → Secrets and variables → Actions 配置签名资料。Android 使用长期密钥的 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEY_ALIAS`、`ANDROID_STORE_PASSWORD`、`ANDROID_KEY_PASSWORD`。备份密钥以便未来覆盖升级。试包使用 runner 的临时调试证书，不能覆盖由不同证书签名的安装。
3. macOS 采用个人自用分发，构建时由 Xcode 做 ad-hoc 签名，打包脚本校验签名并挂载 DMG 启动应用。首次从 GitHub 下载后，系统可能提示无法验证开发者。Windows 当前生成未签名安装器，系统可能显示发布者提示。
4. 给通过验证的提交推送对应标签，例如 `v0.2.0`。Actions 校验版本，重新打包，以发行密钥签名三个 APK。五个构建目标的检查全部通过后进入发布作业。
5. 发布作业仅接收本次运行的 artifacts，核对七个安装文件的精确文件名和非零大小，为这七个文件生成 `SHA256SUMS`。先把安装包和校验文件传入草稿，再公开同标签 Release。重试可续传草稿，已公开版本保持原样。

将七个安装文件和校验清单放到同一目录，运行 `sha256sum -c SHA256SUMS` 即可逐一核验。Windows 单文件可用 `Get-FileHash -Algorithm SHA256 文件名` 比对。

构建和签名参考见 [Flutter Windows 分发](https://docs.flutter.dev/deployment/windows)、[Android 签名](https://docs.flutter.dev/deployment/android) 和 [GitHub Actions artifacts](https://docs.github.com/en/actions/tutorials/store-and-share-data)。
