import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../library.dart';
import 'screen_store.dart';

class ScreenShelf extends StatefulWidget {
  const ScreenShelf({
    super.key,
    required this.entries,
    required this.details,
    required this.mobile,
    required this.onEdit,
  });
  final List<Entry> entries;
  final Map<int, ScreenInfo> details;
  final bool mobile;
  final void Function(BuildContext anchor, [Entry? entry, Medium? medium])
  onEdit;

  @override
  State<ScreenShelf> createState() => _ScreenShelfState();
}

class _ScreenShelfState extends State<ScreenShelf> {
  WatchStatus? _filter;
  bool _asList = false;

  @override
  Widget build(BuildContext context) {
    final mobile = widget.mobile;
    final entries = widget.entries
        .where((entry) => entry.medium == Medium.screen)
        .toList();
    final visible = entries
        .where(
          (entry) =>
              _filter == null || widget.details[entry.id]?.status == _filter,
        )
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
                            '我的片库',
                            style: TextStyle(
                              fontSize: mobile ? 36 : 45,
                              letterSpacing: -1.4,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${entries.length} 部影视',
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
                          for (final status in <WatchStatus?>[
                            null,
                            ...WatchStatus.values,
                          ])
                            Semantics(
                              selected: status == _filter,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                  foregroundColor: status == _filter
                                      ? Medium.screen.identityColor
                                      : archiveMuted,
                                ),
                                onPressed: () =>
                                    setState(() => _filter = status),
                                child: Text(
                                  status?.label ?? '全部',
                                  style: TextStyle(
                                    fontWeight: status == _filter
                                        ? FontWeight.w800
                                        : FontWeight.w400,
                                    decoration: status == _filter
                                        ? TextDecoration.underline
                                        : null,
                                    decorationColor:
                                        Medium.screen.identityColor,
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
                          child: const AspectRatio(
                            aspectRatio: 2.4,
                            child: MediaArtwork(medium: Medium.screen),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Text(
                        entries.isEmpty
                            ? '收藏第一部影视'
                            : '还没有标为「${_filter?.label}」的影视',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (entries.isEmpty)
                        FilledButton.icon(
                          key: const ValueKey('add-screen'),
                          icon: const Icon(Icons.add),
                          label: const Text('添加影视'),
                          onPressed: () =>
                              widget.onEdit(context, null, Medium.screen),
                        )
                      else
                        TextButton(
                          onPressed: () => setState(() => _filter = null),
                          child: const Text('查看全部影视'),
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
                  details: widget.details,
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
                    final caption = widget.details[entry.id]?.caption ?? '';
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
                            widget.details[entry.id]?.caption ?? '',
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
      medium: Medium.screen,
      workId: entry.id,
      cacheWidth: 500,
    ),
  );
}

class _PosterPages extends StatefulWidget {
  const _PosterPages({
    super.key,
    required this.entries,
    required this.details,
    required this.onEdit,
  });
  final List<Entry> entries;
  final Map<int, ScreenInfo> details;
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
    final caption = widget.details[entry.id]?.caption ?? '';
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
                      tooltip: '上一部',
                      onPressed: index == 0 ? null : () => _go(index - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: '下一部',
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
