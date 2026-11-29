# 技术选型与数据设计

| 层 | 选择 | 原因及取舍 |
| --- | --- | --- |
| 客户端 | Flutter 3.50.1、Dart 3.14、Material 基础控件 | 四个平台共用交互、排版和绘制代码。Hero、CustomPainter、手势竞技场和 SpringSimulation 对应共享转场、统计图和抽屉。安装包承担渲染引擎体积。[平台支持表](https://docs.flutter.dev/reference/supported-platforms) |
| 数据 | SQLite、Dart sqlite3 3.x、参数化 SQL | 本地事务适合记录与统计，支持离线编辑和跨平台迁移。原生 SQLite 由构建钩子放入应用包。[sqlite3 发布说明与架构列表](https://pub.dev/packages/sqlite3) |
| 存储路径 | path_provider 的应用支持目录 | 更新程序、移动安装包和修改工作目录时保留用户资料。封面附件计划存入同目录的独立文件夹。[path_provider](https://pub.dev/packages/path_provider) |
| 状态与交互 | M0 使用 Flutter 自带状态；功能扩展时按资料库、记录、统计划分 repository 与 view model | 界面读取领域查询，SQLite 写入完成后刷新；统计和导入迁入后台 isolate。一次保存可同时提交事件、周目和进度 |
| 字体 | 随包附带 Noto Sans SC，可离线显示中文 | 字体与 SIL OFL 授权一同分发。界面采用系统式无衬线排版，实装时优先使用随包字体保证字形一致。[字体来源](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/notosanssc) |
| 分发 | GitHub Actions，各目标架构原生编译 | 安装程序封装引擎、AOT 代码、SQLite、资源与应用级运行库。图形驱动及操作系统 ABI 作为平台基线。[GitHub 托管运行器](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) |

## 当前代码与目标模型

M0 的 `lib/library.dart` 管理 `work(id, medium, title, note)`，`lib/main.dart` 负责应用目录、数据库打开、资料库和录入。用户数据从第一版起使用磁盘 SQLite。下一阶段用有序的 `PRAGMA user_version` 迁移升级现有表，将已有备注原样保留。

```text
Work 作品 ──┬── BookEdition / Film / Series / Game 媒体资料
           ├── Attempt 阅读轮次、观看轮次或游戏周目
           │     └── Activity 一次阅读、观影或游玩
           │           └── Note 书摘、定位、当时的想法
           ├── Episode 季集（供观看活动引用）
           └── 标签、清单、附件、外部来源标识
```

- **身份。** 新增稳定的跨设备 UUID，保留本地行号。外部 ID 以来源与 ID 组成唯一键。同名游戏与电影可共存。一本书的不同版本拥有独立总页数。
- **记录。** 会话包含轮次、起止时间、当时的时区或偏移、活动类型和可选时长。位置带单位，分别表示页、百分比、集或游戏里程碑。分集关系约束到所属剧集。
- **一致性。** 一次保存使用同一事务写入记录并计算当前进度；回退页码、重读、重看各自保留原始活动。计时开始和暂停即时落盘，崩溃后让用户确认截止时间。统计以历史活动为准。
- **备份。** M1 将带版本的 JSON 清单、活动、笔记和按内容哈希标识的附件打为 ZIP。导入先验证结构、大小与引用，再按 UUID 给出新增、重复及冲突预览，事务提交。迁移前制作一致性备份，失败回滚。恢复验收覆盖跨平台、重复导入与中断。
