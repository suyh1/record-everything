# 技术选型与数据设计

## 运行路径

应用使用仓库锁定的 Flutter 3.50.1 和 Dart 3.14。启动时由 `path_provider` 取得应用支持目录，打开 `library.sqlite3`。SQLite 原生库、Noto Sans SC 字体和媒体分类图随包分发。书名与作者检索并行查询起点中文网、微信读书、豆瓣读书和 Open Library，ISBN 使用 Open Library 的版本接口。各来源独立返回结果，起点总字数取自用户选中作品的详情页。用户选定的封面以 BLOB 写入 SQLite，重开书目时可离线显示。[SDK 版本](../.flutter-version) · [依赖声明](../pubspec.yaml) · [SQLite 运行库](https://pub.dev/packages/sqlite3) · [字体来源](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/notosanssc)

`LibraryPage` 根据运行平台选择移动端或桌面端外壳，按媒体选择路由。进入「书籍」展示 `BookShelf`，已有书籍打开详情，新建书籍打开书目表单。进入「影视」展示 `ScreenShelf`，作品编辑器可按片名选海报、记录观看状态。书籍领域数据与统计口径由 `lib/books` 共享。[应用入口](../lib/main.dart) · [阅读书架](../lib/books/book_shelf.dart) · [影视片库](../lib/screen/screen_shelf.dart)

片库目录只读作品和海报元数据，显示封面时才加载 SQLite 中的图片。影视详情与作品在同一事务内保存。旧影视沿用原来的 ID、标题和备注，用户可以随时补充海报与观看状态。作品资料以 TMDB 类型和编号关联，公开资料页或官方 API 提供剧情、演职资料与季目录。分集按季载入并缓存，每部作品的已看记录以季号和集号去重，特别篇单独计数。网络搜索并发查询豆瓣与 TMDB，重复查询共用结果和正在进行的请求。公开页面、官方 API 与图片下载均限制等待时间和响应大小。[海报搜索](../lib/screen/poster_lookup.dart) · [影视存储](../lib/screen/screen_store.dart)

游戏库沿用片库的手机横向翻页和桌面网格、清单布局。名称搜索先查 Bangumi v0，服务失败时改用同站的旧版搜索。粘贴条目链接可直接按编号读取详情，支持平台取自条目信息框。确认作品后才下载大图并在本机缩放。旧游戏按原作品编号打开，补全资料与记录游玩均可独立进行。[游戏检索](../lib/games/game_lookup.dart) · [游戏存储](../lib/games/game_store.dart)

## SQLite 表与约束

| 表 | 保存的事实 |
| --- | --- |
| `work`、`preference` | 稳定的本地作品编号、媒体、标题和备注，以及减少动态效果等本机偏好 |
| `game_detail`、`game_run` | 作品关联的 Bangumi 条目快照、选定的封面及其来源，每周目的平台、状态、分钟数和心得。作品、详情和周目在同一事务保存 |
| `book_detail` | 以作品编号为主键保存书目、阅读状态、单位、起止位置、封面字节及组织字段 |
| `book_round` | 每书的遍次编号、单独标记的完读日期和可恢复的完读状态。每遍的开始日期按其最早打卡计算 |
| `book_record` | 遍次、实际阅读日期、区间、秒数、心得、完成标记、区间估算标记及计时产生的活动时段。进行页码与百分比换算时保留原比例 |
| `book_timer` | 单一活动计时器的书、遍次、启动时刻、运行起点及已暂停时段 |
| `book_group` | 可单独命名的书架、标签、套装等归类。书籍的归属同时反映在书目字段中 |
| `book_note`、`book_note_review_state` | 书摘、想法、书评及其页码、章节、评分和收藏状态，以及当天回顾队列和阅读位置 |
| `book_reading_goal` | 每日阅读分钟数和各年份的读完本数目标 |

书目以外键引用作品，遍次和书摘引用书目，打卡引用遍次。SQLite 开启外键检查。删除一本书会级联清理其阅读数据。重命名或移除归类只改变书籍与该名称的关联。[核心表与事务](../lib/books/book_store.dart) · [归类](../lib/books/book_catalog.dart) · [笔记表](../lib/books/book_note_store.dart)

**升级。** 原型的 `work` 和 `preference` 继续使用。首次建立书籍数据层时，在事务内补齐书目与第一遍阅读。版本 1 建立书籍历史，版本 2 为打卡增加区间估算标记。旧书沿用原来的 ID、标题和备注，状态默认为正在读。入库时间保留为未知，阅读历程省略该事件。迁移不会生成历史打卡，已有影视和游戏继续使用原作品表。后续通过基础作品入口新增书籍时，触发器也会补齐书目和第一遍。[迁移回归测试](../test/book_store_test.dart)

**进度与计时。** 最新位置取当前遍按阅读日期排序的最后一条含进度记录。实际覆盖率先合并本遍相交区间，再除以全书长度。纸书和电子位置使用本册末位减起点，百分比使用 0–100。计时保存启动与暂停的时刻，提交打卡与清理计时器处在同一保存点内，失败可重试。统计将真实时段按当地日历和时段切分，再分配记录的总秒数，保留总量。[计算口径](../lib/books/book_stats_data.dart) · [跨日与目标测试](../test/book_stats_test.dart)

**缺失区间的补全。** 估算以本遍原始打卡、时长和已知位置为输入。预览不写库。应用预览时重新检查书籍范围与历史快照，在同一保存点中仅更新缺失的区间，并记录估算来源。撤销以估算标记为条件，手动修正位置的记录保留。[区间估算](../lib/books/book_progress_estimate.dart)

**文件交换。** 书单和笔记分别处理表格或文本，并先预览书目匹配。完整书籍备份是带版本清单的 ZIP，封面按书籍编号打包。恢复预览先在临时内存库演练，再在目标库事务内替换书籍数据。与既有影视或游戏编号发生冲突时重映射书籍及其关联。检索元数据和统计可以只取书目字段，实际显示或导出封面时才需要图片字节。[备份格式与恢复](../lib/books/book_backup.dart) · [导入导出测试](../test/book_transfer_test.dart)

## 平台能力与验证

Android 使用 Kotlin 与 Flutter 的平台通道实现桌面阅读小组件、系统文本分享和跨应用阅读悬浮窗。相机扫码使用条码扫描插件，书目确认和编辑仍经过书籍表单。小组件读取保存的统计快照。悬浮窗的剪贴板路径由用户在前台选择「粘贴并编辑」触发。[Android 宿主](../android/app/src/main/kotlin/io/github/suyh1/record_everything/MainActivity.kt) · [小组件](../lib/books/book_widget.dart) · [悬浮窗](../lib/books/book_overlay.dart)

Windows、两种架构的 Linux、Apple Silicon macOS 和 Android 是构建工作流的分发目标。iOS 作为 Flutter 移动样式测试配置，原生 runner、签名和安装包仍待接入。可运行 `flutter analyze`、`flutter test` 检查当前源码。涉及系统相机、启动器、悬浮窗授权、真实窗口或签名安装的验收须在对应平台完成。[测试目录](../test/) · [打包与发布](release.md)
