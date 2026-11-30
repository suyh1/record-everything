import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../library.dart';
import 'game_store.dart';

class GameDetailPage extends StatefulWidget {
  const GameDetailPage({
    super.key,
    required this.entry,
    required this.store,
    required this.mobile,
    required this.edit,
  });
  final Entry entry;
  final GameStore store;
  final bool mobile;
  final Future<int?> Function(
    BuildContext anchor,
    Entry entry,
    GameRun? run,
    bool find,
  )
  edit;
  @override
  State<GameDetailPage> createState() => _GameDetailPageState();
}

class _GameDetailPageState extends State<GameDetailPage> {
  late Entry entry = widget.entry;
  late GameDetail detail = widget.store.detail(entry.id);
  late List<GameRun> runs = widget.store.runs(entry.id);
  bool editing = false;

  Future<void> _edit(
    BuildContext anchor, {
    GameRun? run,
    bool find = false,
  }) async {
    if (editing) return;
    editing = true;
    try {
      final result = await widget.edit(anchor, entry, run, find);
      if (!mounted || result == null) return;
      final next = widget.store.library.find(entry.id);
      if (next == null || next.medium != Medium.game) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        entry = next;
        detail = widget.store.detail(entry.id);
        runs = widget.store.runs(entry.id);
      });
    } finally {
      editing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final subject = detail.subject;
    final cover = AspectRatio(
      aspectRatio: 2 / 3,
      child: ColoredBox(
        color: Medium.game.tint,
        child: detail.cover == null
            ? const MediaArtwork(medium: Medium.game)
            : Image.memory(
                detail.cover!,
                fit: BoxFit.contain,
                cacheWidth: 540,
                semanticLabel: '游戏封面',
              ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.title,
          style: TextStyle(
            fontSize: widget.mobile ? 30 : 38,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (subject != null) ...[
          if (subject.title != entry.title) Text(subject.title),
          if (subject.original != entry.title &&
              subject.original != subject.title &&
              subject.original.isNotEmpty)
            Text(subject.original),
          const SizedBox(height: 10),
          Text(
            [
              if (subject.date.isNotEmpty) subject.date,
              if (subject.kind.isNotEmpty) subject.kind,
              'Bangumi #${subject.id}',
            ].join(' · '),
            style: const TextStyle(color: archiveMuted),
          ),
          for (final (label, key) in [
            ('支持平台', '平台'),
            ('类型', '游戏类型'),
            ('开发', '开发'),
            ('发行', '发行'),
          ])
            if (subject.field(key).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('$label　${subject.field(key).join('、')}'),
              ),
        ],
        if (entry.note.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('作品备注', style: Theme.of(context).textTheme.titleSmall),
          Text(entry.note),
        ],
        const SizedBox(height: 12),
        Builder(
          builder: (anchor) => OutlinedButton.icon(
            onPressed: () => _edit(anchor, find: true),
            icon: const Icon(Icons.search),
            label: Text(subject == null ? '补全资料' : '更新游戏资料'),
          ),
        ),
      ],
    );
    final play = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(color: archiveInk),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text('游玩记录', style: Theme.of(context).textTheme.titleLarge),
            Builder(
              builder: (anchor) => TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(runs.isEmpty ? '记录游玩' : '新周目'),
                onPressed: () => _edit(
                  anchor,
                  run: const GameRun(status: PlayStatus.playing),
                ),
              ),
            ),
          ],
        ),
        for (final run in runs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('第 ${run.number} 周目'),
            subtitle: Text(
              [
                if (run.status != null) run.status!.label,
                if (run.platform.isNotEmpty) run.platform,
                if (run.minutes != null) '${run.minutes} 分钟',
                if (run.note.isNotEmpty) run.note,
              ].join(' · '),
            ),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: () => _edit(context, run: run),
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('游戏详情'),
        actions: [
          Builder(
            builder: (anchor) => IconButton(
              tooltip: '编辑游戏记录',
              onPressed: () => _edit(anchor),
              icon: const Icon(Icons.edit_outlined),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = !widget.mobile && box.maxWidth >= 700;
            final content = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 22),
                play,
                if (subject != null && subject.summary.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Divider(),
                  Text('游戏简介', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(subject.summary),
                ],
              ],
            );
            return ListView(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 40 : 20,
                vertical: 18,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: box.maxWidth >= 1000 ? 250 : 195,
                                child: cover,
                              ),
                              const SizedBox(width: 32),
                              Expanded(child: content),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(child: SizedBox(width: 165, child: cover)),
                              const SizedBox(height: 20),
                              content,
                            ],
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
