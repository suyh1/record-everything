import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../artwork_detail_page.dart';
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
    final sourceArt = detail.cover == null ? subject?.cover : null;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: Colors.white.withValues(alpha: .42),
                  width: 2,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '作品备注',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 4),
                Text(entry.note, style: const TextStyle(height: 1.55)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Builder(
          builder: (anchor) => OutlinedButton.icon(
            onPressed: () => _edit(anchor, find: true),
            icon: const Icon(Icons.search),
            label: Text(subject == null ? '补全资料' : '更新游戏资料'),
          ),
        ),
      ],
    );
    Widget playSection({required bool showDivider}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDivider) ...[const Divider(), const SizedBox(height: 10)],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            const Text(
              '游玩记录',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -.3,
              ),
            ),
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
        for (var i = 0; i < runs.length; i++) ...[
          if (i > 0)
            Divider(height: 1, color: Colors.white.withValues(alpha: .14)),
          Builder(
            builder: (anchor) {
              final run = runs[i];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                title: Row(
                  children: [
                    Text(
                      '第 ${run.number} 周目',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: archiveTabularFigures,
                      ),
                    ),
                    if (run.status != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .36),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .22),
                          ),
                        ),
                        child: Text(
                          run.status!.label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text(
                  [
                    if (run.platform.isNotEmpty) run.platform,
                    if (run.minutes != null) '${run.minutes} 分钟',
                    if (run.note.isNotEmpty) run.note,
                  ].join(' · '),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontFeatures: archiveTabularFigures,
                  ),
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _edit(anchor, run: run),
              );
            },
          ),
        ],
      ],
    );
    return ArtworkDetailPage(
      medium: Medium.game,
      title: entry.title,
      pageTitle: '游戏详情',
      cover: detail.cover,
      heroTag: 'work-cover-${entry.id}',
      mobile: widget.mobile,
      maxWidth: 1080,
      backdrop: sourceArt == null ? null : NetworkImage(sourceArt.toString()),
      actions: [
        Builder(
          builder: (anchor) => IconButton(
            tooltip: '编辑游戏记录',
            onPressed: () => _edit(anchor),
            icon: const Icon(Icons.edit_outlined),
          ),
        ),
      ],
      content: (width) {
        final wide =
            !widget.mobile &&
            width >= 640 &&
            MediaQuery.textScalerOf(context).scale(16) < 26;
        return [
          SliverList.list(
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: 30),
                    Expanded(child: playSection(showDivider: false)),
                  ],
                )
              else ...[
                info,
                const SizedBox(height: 22),
                playSection(showDivider: true),
              ],
              if (subject != null && subject.summary.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Divider(),
                const Text(
                  '游戏简介',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(subject.summary),
              ],
            ],
          ),
        ];
      },
    );
  }
}
