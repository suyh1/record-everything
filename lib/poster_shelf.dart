import 'package:material_ui/material_ui.dart';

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
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: archiveInk),
                    if (entries.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final status in <String?>[
                            null,
                            ...widget.statuses,
                          ])
                            Semantics(
                              selected: status == _filter,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                  foregroundColor: status == _filter
                                      ? widget.medium.identityColor
                                      : archiveMuted,
                                ),
                                onPressed: () =>
                                    setState(() => _filter = status),
                                child: Text(
                                  status ?? '全部',
                                  style: TextStyle(
                                    fontWeight: status == _filter
                                        ? FontWeight.w800
                                        : FontWeight.w400,
                                    decoration: status == _filter
                                        ? TextDecoration.underline
                                        : null,
                                    decorationColor:
                                        widget.medium.identityColor,
                                  ),
                                ),
                              ),
                            ),
                          if (!mobile)
                            ArchiveViewMode(
                              asList: _asList,
                              onChanged: (v) => setState(() => _asList = v),
                            ),
                        ],
                      ),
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
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final entry = visible[index];
                    final caption = widget.caption(entry.id);
                    return Column(
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                          leading: CatalogThumbnail(
                            medium: entry.medium,
                            workId: entry.id,
                          ),
                          title: Text(
                            entry.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: caption.isEmpty && entry.note.isEmpty
                              ? null
                              : Text(
                                  [
                                    if (caption.isNotEmpty) caption,
                                    if (entry.note.isNotEmpty) entry.note,
                                  ].join('\n'),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => widget.onEdit(context, entry),
                        ),
                        const Divider(height: 1),
                      ],
                    );
                  },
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
                    return InkWell(
                      key: ValueKey(entry.id),
                      onTap: () => widget.onEdit(context, entry),
                      child: PosterTile(
                        medium: entry.medium,
                        workId: entry.id,
                        title: entry.title,
                        caption: widget.caption(entry.id),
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
