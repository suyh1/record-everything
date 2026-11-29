# Record Everything

在同一个离线资料库里记录读过的书、看过的影视和玩过的游戏。当前为工程原型，可添加作品、按三种媒体筛选、点击已有作品编辑标题和备注。内容保存在本机 SQLite，重启后可继续使用。

| 设计与交付 | 文档 |
| --- | --- |
| 三类媒体的记录流程、竞品参考、M0–M2 验收 | [功能设计](docs/product.md) |
| 桌面与移动端布局、组件、九条动效准则与验收 | [UI 设计](docs/ui.md) |
| Flutter、SQLite、运行时依赖和数据模型 | [技术方案](docs/architecture.md) |
| 五种安装包、自包含范围、签名、离线启动验证与 Release | [打包和发布](docs/release.md) · [GitHub Actions](.github/workflows/packages.yml) |

## 运行工程原型

开发机使用 [.flutter-version](.flutter-version) 中的 SDK 及对应平台构建工具。

Windows 快速预览可直接双击仓库根目录的 [preview.cmd](preview.cmd)，也可在 PowerShell 中运行 `.\preview.cmd`。首次使用需配置 Flutter SDK（加入 PATH 或设置 `FLUTTER_ROOT`），并安装 Visual Studio 的“使用 C++ 的桌面开发”工作负载。若 Flutter 提示插件需要符号链接，在 Windows 设置中开启开发人员模式。脚本会按锁文件恢复依赖，从当前源码启动 Windows 调试窗口。在终端按 `r` 热重载，按 `q` 退出。

```sh
flutter pub get --enforce-lockfile
flutter test
flutter run
```

最终用户从 GitHub 下载适合系统的 EXE、DEB、DMG 或 APK 安装即可。试包在 [Actions](https://github.com/suyh1/record-everything/actions/workflows/packages.yml) 中，正式版本发布到 [Releases](https://github.com/suyh1/record-everything/releases)。

项目代码使用 [MIT License](LICENSE)，内置 Noto Sans SC 字体使用 [SIL Open Font License](assets/fonts/OFL.txt)。
