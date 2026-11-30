# GitHub Actions 打包与发布

日常开发以提交和推送代码结束。需要安装包时，在 Actions 的 **Build installers** 页面选择目标分支，点 **Run workflow**，保留默认的打包选项。工作流从同一个 Git 提交构建并验证四个桌面安装包和三个 Android APK，使用同一 Flutter 版本和依赖锁文件。[Build installers](../.github/workflows/packages.yml)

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

收到正式发布请求后，递增 `pubspec.yaml` 的版本和 Android 构建号，推送到 main，手动运行 `gh workflow run packages.yml --ref main`。待验证通过后，记下完整提交 SHA 和运行编号，将与版本相符的 `v主.次.修订` 标签推送到该提交。Android 的四项签名 secrets 全部存在时使用自动签名，全部为空时使用离线签名，只配置了一部分时检查会失败。

### Actions 自动签名

仓库的 **Settings → Secrets and variables → Actions** 已配置全部四项签名资料时，手动运行 `gh workflow run packages.yml --ref <版本标签> -f publish=true`。工作流使用长期发行密钥构建并签名三个 APK，验证通过后发布到 GitHub Releases。

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 包含发行私钥和证书的 keystore 的 Base64 编码 |
| `ANDROID_KEY_ALIAS` | 发行密钥别名 |
| `ANDROID_STORE_PASSWORD` | keystore 口令 |
| `ANDROID_KEY_PASSWORD` | 密钥条目口令 |

#### Windows 首次配置

把 `record-everything-release.p12` 和 `keystore-password.txt` 保存到 `%USERPROFILE%\Downloads`。打开 Windows 命令提示符（CMD），运行 `gh auth login` 登录 GitHub.com。若尚未安装 GitHub CLI，可先运行 `winget install --id GitHub.cli --exact`，然后重新打开命令提示符。登录的账号需要能管理仓库的 Actions secrets，并能向默认分支提交文件删除。

双击 `packaging\set-android-secrets.cmd` 即可按默认路径配置。脚本也可以单独下载，在 Windows 10/11 上使用系统的 .NET Framework 4.x 运行。在仓库根目录执行以下命令可达到相同效果。

```bat
packaging\set-android-secrets.cmd
```

签名资料在其他目录时，加上 `--signing-directory "D:\Private\Android Signing"`。要先离线核验签名证书，在命令末尾加上 `--verify-only`。脚本使用内置的项目公开证书指纹和 PKCS12 别名 `record-everything-release`。

正式执行时，脚本先核验签名证书和 GitHub 访问权限，再生成本地备份，从磁盘读回并核对四项值。随后它写入四项 Secrets，在默认分支提交删除 `packaging/set-android-secrets.cmd` 的变更。收到 GitHub 确认后，脚本才会删除本次运行的本地副本。

若写入 secrets 失败，可以修复权限后用同一脚本重新运行。如果默认分支保护阻止了删除提交，可先查看仓库中的四个 secret 名称，再处理该分支权限。运行中的脚本与远端文件版本不同时，脚本会停止以保留远端新版本。在这些失败情况下，本地脚本保留。

### 所有者离线签名

1. 下载同一提交成功的 main 工作流中的 `installer-android-armeabi-v7a`、`installer-android-arm64-v8a`、`installer-android-x86_64` 三个 artifacts。把解压得到的三个 APK 放到仓库外工作目录的 `main-apks/`，保留发布文件名。它们是离线签名和后续载荷比对的输入。
2. 在离线签名机上，设置 `VERSION` 为本次版本号（不带 `v` 和构建号），`ANDROID_KEYSTORE_PATH` 为原发行 keystore 的外部路径，`ANDROID_KEY_ALIAS` 为原别名。使用 Android SDK Build Tools 的 `apksigner` 执行下列命令，在提示时输入口令。输出的证书 SHA-256 摘要应与仓库的 `.github/android-release-cert.sha256` 一致。[Android apksigner](https://developer.android.com/tools/apksigner)

```sh
mkdir -p signed-apks
for abi in armeabi-v7a arm64-v8a x86_64; do
  apk="record-everything-${VERSION}-android-${abi}.apk"
  apksigner sign --ks "$ANDROID_KEYSTORE_PATH" --ks-key-alias "$ANDROID_KEY_ALIAS" \
    --out "signed-apks/$apk" "main-apks/$apk" || exit 1
  apksigner verify --verbose --print-certs "signed-apks/$apk" || exit 1
done
```

3. 在 GitHub Releases 中为本次版本准备草稿，选择已推送的版本标签，把 `signed-apks/` 中三个同名 APK 作为草稿资产上传，保存草稿。手动运行 `gh workflow run packages.yml --ref <版本标签> -f publish=true`。若本次运行因缺少草稿或 APK 失败，补齐草稿后在该次 Actions 运行中选择 **Re-run all jobs**。
4. 工作流按提交 SHA 查找成功的 main 工作流，逐个 ABI 比对 main 产物与草稿 APK 的非签名载荷，包括应用代码、资源和原生库。签名本身会改变 APK 的文件哈希，因此载荷比对与发行身份核对分别进行。Actions 用 `apksigner` 验证正式签名，并比对仓库登记的发行证书 SHA-256 指纹。
5. 校验通过的正式 APK 再进入原生包检查。工作流逐个 ABI 检查原生库、应用标识、版本与对齐，并在 x86_64 模拟器离线安装、启动正式的 x86_64 APK。若证书或载荷不匹配，检查草稿标签、main 运行的 SHA、对应架构及签名所用的原密钥，修正草稿后选择 **Re-run all jobs**，让工作流重新下载草稿资产。

### 公开与核验

五个构建目标通过后，发布作业核对七个安装文件的名称与大小，为最终文件生成 `SHA256SUMS`，上传至同标签草稿并核对资产清单后公开。macOS 使用 ad-hoc 签名的 Apple Silicon DMG，Windows 提供未签名的安装器。将七个安装文件和清单放到同一目录，运行 `sha256sum -c SHA256SUMS` 可逐一核验。Windows 用户也可用 `Get-FileHash -Algorithm SHA256 文件名` 比对单个文件。

### 备份与恢复 Android 发行密钥

默认备份目录为 `%USERPROFILE%\.record-everything-signing-backups`。要指定其他位置，可以加上 `--backup-root "D:\Private\AndroidSigningBackups"`。选择仓库和原签名目录之外的专用目录。终端会显示此次备份的两个文件路径，文件通过同一个标识配对。

| 相对备份根目录的位置 | 用途 |
| --- | --- |
| `archives/<标识>/android-signing-backup.zip` | 保存受口令保护的原始 PKCS12、密钥别名、公开证书指纹和离线恢复脚本 `restore-android-signing.cmd` |
| `recovery-keys/<标识>.key` | 保存用于打开 PKCS12 的口令及用于核对完整 ZIP 的 SHA-256 摘要 |

请将 ZIP 和对应的 `.key` 分开保管。换机恢复时，从 ZIP 中提取 `restore-android-signing.cmd`，在其所在目录打开命令提示符，依次传入原始 ZIP、配套的恢复密钥和一个尚不存在的输出目录。恢复过程可离线运行。

```bat
restore-android-signing.cmd --restore "D:\Backups\android-signing-backup.zip" "E:\Keys\backup.key" "D:\Private\restored-signing"
```

恢复脚本会输出 `ANDROID_KEYSTORE_BASE64.txt`、`ANDROID_KEY_ALIAS.txt`、`ANDROID_STORE_PASSWORD.txt`、`ANDROID_KEY_PASSWORD.txt`，可用于重新配置同名 GitHub secrets。它还会还原用于签名的 `record-everything-release.p12` 与 `keystore-password.txt`。核对原发行身份时，运行 `keytool -list -v -keystore record-everything-release.p12 -alias record-everything-release`，按提示输入还原的口令，对照仓库的 `.github/android-release-cert.sha256` 核验证书 SHA-256。请将含私钥和明文口令的恢复目录放在仓库外并由所有者保管。

构建和签名参考见 [Flutter Windows 分发](https://docs.flutter.dev/deployment/windows)、[Android 签名](https://docs.flutter.dev/deployment/android) 和 [GitHub Actions artifacts](https://docs.github.com/en/actions/tutorials/store-and-share-data)。
