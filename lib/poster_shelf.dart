import 'dart:math' as math;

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
        final width = math.max(1.0, box.maxWidth - gutter * 2);
        final scale = MediaQuery.textScalerOf(context);
        final columns = ((width + 20) / (scale.scale(180) + 20)).floor().clamp(
          1,
          7,
        );
        final cellWidth = (width - (columns - 1) * 20) / columns;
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
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: AspectRatio(
                            aspectRatio: 2.4,
                            child: MediaArtwork(medium: widget.medium),
                          ),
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
            else if (mobile)
              SliverToBoxAdapter(
                child: _PosterPages(
                  key: ValueKey(_filter),
                  entries: visible,
                  caption: widget.caption,
                  onEdit: widget.onEdit,
                ),
              )
            else if (_asList)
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
                          leading: SizedBox(
                            width: 40,
                            height: 60,
                            child: _Poster(entry),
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
                sliver: SliverGrid.builder(
                  itemCount: visible.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 20,
                    mainAxisSpacing: 15,
                    mainAxisExtent: cellWidth * 1.5 + scale.scale(70) + 12,
                  ),
                  itemBuilder: (context, index) {
                    final entry = visible[index];
                    return InkWell(
                      key: ValueKey(entry.id),
                      onTap: () => widget.onEdit(context, entry),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AspectRatio(
                            aspectRatio: 2 / 3,
                            child: _Poster(entry),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 19,
                              height: 1.22,
                            ),
                          ),
                          Text(
                            widget.caption(entry.id),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: archiveMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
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

class _Poster extends StatelessWidget {
  const _Poster(this.entry);
  final Entry entry;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: archiveLine,
    child: MediaArtwork(
      medium: entry.medium,
      workId: entry.id,
      cacheWidth: 500,
    ),
  );
}

class _PosterPages extends StatefulWidget {
  const _PosterPages({
    super.key,
    required this.entries,
    required this.caption,
    required this.onEdit,
  });
  final List<Entry> entries;
  final String Function(int id) caption;
  final void Function(BuildContext anchor, Entry entry) onEdit;
  @override
  State<_PosterPages> createState() => _PosterPagesState();
}

class _PosterPagesState extends State<_PosterPages> {
  final _pages = PageController(viewportFraction: .74, keepPage: false);
  int _page = 0;
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = _page.clamp(0, widget.entries.length - 1);
    final entry = widget.entries[index];
    final caption = widget.caption(entry.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final height = math.min(
              (box.maxWidth * .74 - 14) * 1.5,
              MediaQuery.sizeOf(context).height * .49,
            );
            return SizedBox(
              height: height,
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.entries.length,
                allowImplicitScrolling: true,
                onPageChanged: (value) => setState(() => _page = value),
                itemBuilder: (context, i) {
                  final item = widget.entries[i];
                  return Center(
                    child: AspectRatio(
                      aspectRatio: 2 / 3,
                      child: Semantics(
                        button: true,
                        label: '查看${item.title}详情',
                        child: InkWell(
                          onTap: () => widget.onEdit(context, item),
                          child: _Poster(item),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.entries.length > 1)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${index + 1} / ${widget.entries.length}',
                        style: const TextStyle(color: archiveMuted),
                      ),
                    ),
                    IconButton(
                      tooltip: entry.medium == Medium.game ? '上一款' : '上一部',
                      onPressed: index == 0 ? null : () => _go(index - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: entry.medium == Medium.game ? '下一款' : '下一部',
                      onPressed: index + 1 == widget.entries.length
                          ? null
                          : () => _go(index + 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              InkWell(
                onTap: () => widget.onEdit(context, entry),
                child: Text(
                  entry.title,
                  style: const TextStyle(
                    fontSize: 28,
                    height: 1.28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    caption,
                    style: const TextStyle(color: archiveMuted),
                  ),
                ),
              if (entry.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(entry.note),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
