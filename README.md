# Record Everything

一个本地优先的作品资料库。选择「书籍」可继续计时、补记阅读、写书摘。选择「影视」可翻阅自己的海报，按想看、在看、看过筛选电影和剧集。点开海报可查看剧情、主创和演员角色，剧集可按季选集、查看单集简介并标记已看。游戏支持收藏、浏览与编辑备注。

在「影视 → 添加作品 → 查找海报」输入片名，豆瓣和 TMDB 的结果会陆续出现。点按结果带入片名、年份、影视类型和海报，保存后可离线查看。也可直接录入，或从本地选图。手机点首页右上角「设置」，桌面点左侧栏底部的「设置」。在「TMDB 影视资料」粘贴 TMDB 账号的 API Read Access Token 并点「应用」，即可使用官方 API 搜索海报、读取作品资料与分集。未配置时使用 TMDB 公开资料页。已载入的文字资料和分集目录保存在本机，可离线查看、更新观看进度。默认仅本次使用，勾选「在此设备记住令牌」后以明文保存在本机资料库。清空令牌并点「应用」可移除设置。[TMDB 账号 API 设置](https://www.themoviedb.org/settings/api)

影视详情在片名下并列显示 TMDB 和豆瓣的十分制评分。选择豆瓣海报后使用对应条目，其他作品按片名、年份和类型自动匹配。豆瓣按季评分的剧集会显示季别。评分保存在本机，点「更新资料」可重新获取。

首次打开从空库开始，手动录入、计时、笔记、统计与备份均可离线使用。「添加书籍 → 查找书目」可搜索起点中文网、微信读书、豆瓣读书和 Open Library。输入书名或作者，按来源、封面和简介选书，再点「使用书目封面」保存所选版本的图片。已有馆藏会自动升级。操作示例、进度计算口径和平台范围见[阅读使用指南](docs/reading.md)。

![桌面阅读书架，展示在读作品、上次位置与馆藏书目](docs/media/book-shelf-desktop.png)

| 设计与交付 | 文档 |
| --- | --- |
| 阅读书架、打卡、笔记、回顾和文件交换 | [阅读使用指南](docs/reading.md) |
| 三类媒体的交付范围、参考产品及后续规划 | [功能设计](docs/product.md) |
| 桌面与移动端布局、组件、九条动效准则与验收 | [UI 设计](docs/ui.md) |
| Flutter、SQLite、运行时依赖和数据模型 | [技术方案](docs/architecture.md) |
| 五个构建目标、七个安装文件、签名与离线启动验证 | [打包和发布](docs/release.md) · [GitHub Actions](.github/workflows/packages.yml) |

## 选择安装包

五个构建目标共产出七个安装文件。Windows x64、Linux amd64、Linux arm64 和 Apple Silicon macOS 各有一个桌面安装包。Android 按设备架构提供三个独立 APK，选择其中一个安装即可。

多数现代 Android 手机选择文件名以 `-android-arm64-v8a.apk` 结尾的版本。32 位 ARM 系统选择 `-android-armeabi-v7a.apk`，x86_64 设备或模拟器选择 `-android-x86_64.apk`。如需确认设备支持的 ABI，可按[打包和发布说明](docs/release.md#选择-android-安装包)查询。试包见 [Actions](https://github.com/suyh1/record-everything/actions/workflows/packages.yml)，正式安装文件见 [Releases](https://github.com/suyh1/record-everything/releases)。

## 从源码运行

开发机使用 [.flutter-version](.flutter-version) 中的 SDK 及对应平台构建工具。

Windows 快速预览可直接双击仓库根目录的 [preview.cmd](preview.cmd)，也可在 PowerShell 中运行 `.\preview.cmd`。首次使用需配置 Flutter SDK（加入 PATH 或设置 `FLUTTER_ROOT`），并安装 Visual Studio 的“使用 C++ 的桌面开发”工作负载。若 Flutter 提示插件需要符号链接，在 Windows 设置中开启开发人员模式。脚本会按锁文件恢复依赖，从当前源码启动 Windows 调试窗口。在终端按 `r` 热重载，按 `q` 退出。

```sh
flutter pub get --enforce-lockfile
flutter test
flutter run
```

iOS 样式通过 Flutter 平台配置验证，iOS 原生工程与安装包待接入。

项目代码使用 [MIT License](LICENSE)，内置 Noto Sans SC 字体使用 [SIL Open Font License](assets/fonts/OFL.txt)。
