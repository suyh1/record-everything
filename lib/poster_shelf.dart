import 'package:material_ui/material_ui.dart';

import 'archive_motion.dart';
import 'archive_style.dart';
import 'library.dart';

class PosterShelf extends StatefulWidget {
  const PosterShelf({
    super.key,
    required this.entries,
    required this.caption,
    required this.mobile,
    required this.medium,
    required this.statuses,
    required this.status,
    required this.onEdit,
  });
  final List<Entry> entries;
  final String Function(int id) caption;
  final bool mobile;
  final Medium medium;
  final List<String> statuses;
  final String? Function(int id) status;
  final void Function(BuildContext anchor, [Entry? entry, Medium? medium])
  onEdit;

  @override
  State<PosterShelf> createState() => _PosterShelfState();
}

class _PosterShelfState extends State<PosterShelf> {
  String? _filter;
  bool _asList = false;
  final _seen = <int>{};

  @override
  Widget build(BuildContext context) {
    final mobile = widget.mobile;
    final games = widget.medium == Medium.game;
    final label = widget.medium.label;
    final entries = widget.entries
        .where((entry) => entry.medium == widget.medium)
        .toList();
    final visible = entries
        .where((entry) => _filter == null || widget.status(entry.id) == _filter)
        .toList();
    return LayoutBuilder(
      builder: (context, box) {
        final gutter = mobile || box.maxWidth < 480
            ? 18.0
            : box.maxWidth < 840
            ? 28.0
            : 48.0;
        final inset = EdgeInsets.symmetric(horizontal: gutter);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                mobile ? 22 : 32,
                gutter,
                12,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 14,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            games ? '我的游戏库' : '我的片库',
                            style: TextStyle(
                              fontSize: mobile ? 36 : 45,
                              letterSpacing: -1.4,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          games
                              ? '${entries.length} 款游戏'
                              : '${entries.length} 部影视',
                          style: const TextStyle(
                            fontSize: 15,
                            color: archiveMuted,
                            fontFeatures: archiveTabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: archiveInk),
                    if (entries.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: mobile ? double.infinity : 520,
                                ),
                                child: ArchiveSegmented<String?>(
                                  selected: _filter,
                                  accentColor: widget.medium.identityColor,
                                  compact: !mobile,
                                  onSelected: (status) =>
                                      setState(() => _filter = status),
                                  items: [
                                    (value: null, label: '全部'),
                                    for (final status in widget.statuses)
                                      (value: status, label: status),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!mobile) ...[
                            const SizedBox(width: 12),
                            ArchiveViewMode(
                              asList: _asList,
                              onChanged: (v) => setState(() => _asList = v),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (visible.isEmpty)
              SliverPadding(
                padding: inset,
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entries.isEmpty) ...[
                        SizedBox(
                          width: mobile ? 140 : 168,
                          child: PortraitPoster(medium: widget.medium),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Text(
                        entries.isEmpty
                            ? (games ? '收藏第一款游戏' : '收藏第一部影视')
                            : '还没有标为「$_filter」的$label',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (entries.isEmpty)
                        FilledButton.icon(
                          key: ValueKey('add-${widget.medium.name}'),
                          icon: const Icon(Icons.add),
                          label: Text('添加$label'),
                          onPressed: () =>
                              widget.onEdit(context, null, widget.medium),
                        )
                      else
                        TextButton(
                          onPressed: () => setState(() => _filter = null),
                          child: Text('查看全部$label'),
                        ),
                    ],
                  ),
                ),
              )
            else if (!mobile && _asList)
              SliverPadding(
                padding: inset,
                sliver: SliverMainAxisGroup(
                  slivers: [
                    if (box.maxWidth - gutter * 2 >= 590)
                      SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          color: archiveTrack,
                          child: DefaultTextStyle(
                            style: DefaultTextStyle.of(context).style.copyWith(
                              color: archiveMuted,
                              fontSize: 14,
                            ),
                            child: const Row(
                              children: [
                                Expanded(flex: 5, child: Text('作品名称')),
                                Expanded(flex: 3, child: Text('状态与信息')),
                                Expanded(flex: 4, child: Text('备注')),
                                SizedBox(width: 20),
                              ],
                            ),
                          ),
                        ),
                      ),
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final entry = visible[index];
                        final caption = widget.caption(entry.id);
                        final wideTable = box.maxWidth - gutter * 2 >= 590;
                        return Semantics(
                          key: ValueKey(entry.id),
                          button: true,
                          label: '打开${entry.medium.label}，${entry.title}',
                          child: Material(
                            type: MaterialType.transparency,
                            child: Builder(
                              builder: (anchor) => InkWell(
                                onTap: () => widget.onEdit(anchor, entry),
                                child: ExcludeSemantics(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 12,
                                    ),
                                    decoration: const BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(color: archiveLine),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: Row(
                                            children: [
                                              CatalogThumbnail(
                                                medium: entry.medium,
                                                workId: entry.id,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 8,
                                                      ),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        entry.title,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 17,
                                                          color: archiveInk,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                      if (!wideTable &&
                                                          (caption.isNotEmpty ||
                                                              entry
                                                                  .note
                                                                  .isNotEmpty))
                                                        Text(
                                                          [
                                                            if (caption
                                                                .isNotEmpty)
                                                              caption,
                                                            if (entry
                                                                .note
                                                                .isNotEmpty)
                                                              entry.note,
                                                          ].join(' · '),
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 14,
                                                                color:
                                                                    archiveMuted,
                                                                fontFeatures:
                                                                    archiveTabularFigures,
                                                              ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (wideTable) ...[
                                          Expanded(
                                            flex: 3,
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                right: 8,
                                              ),
                                              child: Text(
                                                caption.isEmpty ? '—' : caption,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  color: archiveMuted,
                                                  fontFeatures:
                                                      archiveTabularFigures,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 4,
                                            child: Text(
                                              entry.note.isEmpty
                                                  ? '—'
                                                  : entry.note,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                color: archiveMuted,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const Icon(
                                          Icons.north_east_rounded,
                                          color: archiveMuted,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              )
            else
              SliverPadding(
                padding: inset,
                sliver: SliverPosterWall(
                  mobile: mobile,
                  count: visible.length,
                  itemBuilder: (context, index) {
                    final entry = visible[index];
                    return ArchiveListEntrance(
                      key: ValueKey(entry.id),
                      id: entry.id,
                      seen: _seen,
                      index: index,
                      child: Builder(
                        builder: (anchor) => ArchiveTiltPlate(
                          enableTilt: !mobile,
                          focusColor: entry.medium.tint,
                          onTap: () => widget.onEdit(anchor, entry),
                          child: PosterTile(
                            medium: entry.medium,
                            workId: entry.id,
                            heroTag: 'work-cover-${entry.id}',
                            title: entry.title,
                            caption: widget.caption(entry.id),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: mobile
                    ? 112 + MediaQuery.viewPaddingOf(context).bottom
                    : 32,
              ),
            ),
          ],
        );
      },
    );
  }
}
