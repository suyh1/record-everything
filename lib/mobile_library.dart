import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'library.dart';

typedef _OpenEditor = void Function(
  BuildContext anchor, [
  Entry? entry,
  Medium? initialMedium,
]);

class MobileLibrary extends StatefulWidget {
  const MobileLibrary({
    super.key,
    this.shelf,
    required this.entries,
    required this.filter,
    required this.onFilter,
    required this.onEdit,
    required this.onSettings,
  });

  final Widget? shelf;
  final VoidCallback onSettings;
  final List<Entry> entries;
  final Medium? filter;
  final ValueChanged<Medium?> onFilter;
  final void Function(
    BuildContext anchor, [
    Entry? entry,
    Medium? initialMedium,
  ])
  onEdit;

  @override
  State<MobileLibrary> createState() => _MobileLibraryState();
}

class _MobileLibraryState extends State<MobileLibrary> {
  final _seen = <int>{};

  @override
  Widget build(BuildContext context) {
    final filter = widget.filter;
    final visible = filter == null
        ? widget.entries
        : widget.entries.where((entry) => entry.medium == filter).toList();
    return Scaffold(
      backgroundColor: archivePaper,
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                _Masthead(onEdit: widget.onEdit, onSettings: widget.onSettings),
                Expanded(
                  child:
                      widget.shelf ??
                      _Collection(
                        key: ValueKey(filter),
                        entries: visible,
                        filter: filter,
                        canShowAll:
                            widget.entries.isNotEmpty && visible.isEmpty,
                        onShowAll: () => widget.onFilter(null),
                        onEdit: widget.onEdit,
                        seen: _seen,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _FilterBar(
        selected: filter,
        onSelect: widget.onFilter,
      ),
    );
  }
}

class _Masthead extends StatelessWidget {
  const _Masthead({required this.onEdit, required this.onSettings});
  final VoidCallback onSettings;
  final _OpenEditor onEdit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: archiveLine)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            const ArchiveBrandMark(size: 27),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Record Everything',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.12,
                  letterSpacing: -.5,
                  color: archiveInk,
                ),
              ),
            ),
            const ArchiveMotionButton(),
            TextButton.icon(
              key: const ValueKey('open-settings'),
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined, size: 20),
              label: const Text('设置'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            ),
            Builder(
              builder: (anchor) => IconButton.filled(
                key: const ValueKey('add-work'),
                tooltip: '添加作品',
                onPressed: () => onEdit(anchor),
                icon: const Icon(Icons.add, size: 24),
                style: IconButton.styleFrom(
                  backgroundColor: archiveInk,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.square(48),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Collection extends StatefulWidget {
  const _Collection({
    super.key,
    required this.entries,
    required this.filter,
    required this.canShowAll,
    required this.onShowAll,
    required this.onEdit,
    required this.seen,
  });
  final List<Entry> entries;
  final Medium? filter;
  final bool canShowAll;
  final VoidCallback onShowAll;
  final _OpenEditor onEdit;
  final Set<int> seen;

  @override
  State<_Collection> createState() => _CollectionState();
}

class _CollectionState extends State<_Collection> {
  static const _shelfLimit = 5;
  final _pages = PageController(viewportFraction: .86, keepPage: false);
  int _index = 0;

  @override
  void didUpdateWidget(_Collection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entries.isEmpty || widget.entries.isEmpty) {
      if (oldWidget.entries.isEmpty != widget.entries.isEmpty) _goTo(0);
      return;
    }
    final oldActive =
        oldWidget.entries[_index.clamp(0, oldWidget.entries.length - 1)].id;
    final position = widget.entries.indexWhere(
      (entry) => entry.id == oldActive,
    );
    if (position != _index) {
      _goTo(position >= 0 && position < _shelfLimit ? position : 0);
    }
  }

  void _goTo(int index) {
    _index = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients) _pages.jumpToPage(index);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final empty = entries.isEmpty;
    final filter = widget.filter;
    final categories = filter == null ? Medium.values : [filter];
    final count = empty
        ? categories.length
        : math.min(entries.length, _shelfLimit);
    final active = _index.clamp(0, count - 1);
    final selected = empty ? null : entries[active];
    final title = filter == null ? '我的馆藏' : '${filter.label}馆藏';

    Widget card(int index) {
      final entry = empty ? null : entries[index];
      final medium = entry?.medium ?? categories[index];
      return _Cover(
        key: ValueKey(
          entry == null ? 'add-${medium.name}' : 'open-work-${entry.id}',
        ),
        medium: medium,
        entry: entry,
        active: index == active,
        onEdit: widget.onEdit,
      );
    }

    return CustomScrollView(
      key: PageStorageKey('mobile-${filter?.name ?? 'all'}'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 23, 20, 18),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entries.length} 部作品',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: archiveAccent,
                  ),
                ),
                const SizedBox(height: 3),
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.6,
                      height: 1.23,
                      color: archiveInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          sliver: SliverToBoxAdapter(
            child: _SectionTitle(
              text: empty
                  ? (filter == null ? '收藏第一部作品' : '添加${filter.label}作品')
                  : '最近入库',
              position: active + 1,
              count: count,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, size) {
              final short = MediaQuery.sizeOf(context).height < 500;
              final height = math.max(
                (size.maxWidth * (empty ? .76 : .62)).clamp(
                  170.0,
                  short ? 195.0 : 340.0,
                ),
                MediaQuery.textScalerOf(context).scale(26) * 2.8 + 48,
              );
              if (count == 1) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SizedBox(height: height, child: card(0)),
                );
              }
              final reduced = MediaQuery.disableAnimationsOf(context);
              return Padding(
                padding: const EdgeInsets.only(left: 16),
                child: SizedBox(
                  height: height,
                  child: PageView.builder(
                    key: const ValueKey('catalog-shelf'),
                    controller: _pages,
                    padEnds: false,
                    allowImplicitScrolling: true,
                    itemCount: count,
                    onPageChanged: (index) => setState(() => _index = index),
                    itemBuilder: (context, index) => AnimatedBuilder(
                      animation: _pages,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4, right: 6),
                        child: card(index),
                      ),
                      builder: (context, child) {
                        final page =
                            _pages.hasClients &&
                                _pages.position.hasContentDimensions
                            ? _pages.page ?? active.toDouble()
                            : active.toDouble();
                        final distance = reduced
                            ? 0.0
                            : (index - page).clamp(-1.0, 1.0);
                        return Transform(
                          alignment: distance >= 0
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          transform: Matrix4.identity()
                            ..setEntry(3, 2, .0013)
                            ..rotateY(-distance * .18)
                            ..scaleByDouble(1, 1 - .045 * distance.abs(), 1, 1),
                          child: child,
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (selected == null || selected.note.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 11, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Text(
                selected == null
                    ? (count > 1 ? '左右滑动，轻点封面添加书籍、影视或游戏。' : '轻点封面添加作品。')
                    : selected.note,
                maxLines: empty ? null : 3,
                overflow: empty ? null : TextOverflow.ellipsis,
                style: const TextStyle(
                  color: archiveMuted,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
            ),
          ),
        if (widget.canShowAll)
          SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: TextButton(
                  onPressed: widget.onShowAll,
                  child: const Text('查看全部作品'),
                ),
              ),
            ),
          ),
        if (entries.length > 1) ...[
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            sliver: SliverToBoxAdapter(child: _SectionTitle(text: '其他馆藏')),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.builder(
              itemCount: entries.length - 1,
              itemBuilder: (context, index) {
                final entry = entries[index >= active ? index + 1 : index];
                return ArchiveListEntrance(
                  key: ValueKey(entry.id),
                  id: entry.id,
                  index: index,
                  seen: widget.seen,
                  child: _CatalogLine(entry: entry, onEdit: widget.onEdit),
                );
              },
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text, this.position = 1, this.count = 1});
  final String text;
  final int position;
  final int count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 1.3,
              letterSpacing: -.45,
              color: archiveInk,
            ),
          ),
        ),
      ),
      if (count > 1)
        Semantics(
          label: '第 $position 张，共 $count 张',
          excludeSemantics: true,
          child: Text(
            '$position / $count',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: archiveMuted,
            ),
          ),
        ),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.medium,
    required this.entry,
    required this.active,
    required this.onEdit,
  });
  final Medium medium;
  final Entry? entry;
  final bool active;
  final _OpenEditor onEdit;

  @override
  Widget build(BuildContext context) {
    final work = entry;
    final title = work?.title ?? '添加${medium.label}';
    final corner = BorderRadius.circular(8);
    return Semantics(
      button: true,
      label: work == null
          ? '添加${medium.label}'
          : '编辑${medium.label}作品，${work.title}',
      excludeSemantics: true,
      onTap: () => onEdit(context, work, medium),
      child: ClipRRect(
        borderRadius: corner,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaArtwork(medium: medium, workId: work?.id),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, .42, 1],
                  colors: [
                    Color(0x0d000000),
                    Color(0x20000000),
                    Color(0xdd000000),
                  ],
                ),
              ),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onEdit(context, work, medium),
                child: active
                    ? Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(15, 0, 15, 16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (work != null)
                                      Text(
                                        medium.label,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          height: 1.3,
                                          color: Colors.white,
                                        ),
                                      ),
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w700,
                                        height: 1.22,
                                        letterSpacing: -.75,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                work == null
                                    ? Icons.add_rounded
                                    : Icons.arrow_outward_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogLine extends StatelessWidget {
  const _CatalogLine({required this.entry, required this.onEdit});
  final Entry entry;
  final _OpenEditor onEdit;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    hint: '编辑${entry.medium.label}作品',
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: archiveLine)),
      ),
      child: Material(
        color: Colors.transparent,
        child: Builder(
          builder: (anchor) => InkWell(
            onTap: () => onEdit(anchor, entry),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  MediaMark(medium: entry.medium, size: 42),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            color: archiveInk,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          entry.note.isEmpty ? entry.medium.label : entry.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: archiveMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: archiveMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelect});
  final Medium? selected;
  final ValueChanged<Medium?> onSelect;

  @override
  Widget build(BuildContext context) {
    final choices = <Medium?>[null, ...Medium.values];
    final radius = BorderRadius.circular(20);
    final highContrast = MediaQuery.highContrastOf(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x23242320),
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                enabled: !highContrast,
                filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: highContrast
                        ? archiveSurface
                        : const Color(0xedfaf8f4),
                    borderRadius: radius,
                    border: Border.all(color: archiveLine),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ArchiveSelectionTrack(
                            count: choices.length,
                            index: choices.indexOf(selected),
                            color: const Color(0xfff4e3db),
                            radius: 12,
                          ),
                        ),
                        Row(
                          children: [
                            for (final choice in choices)
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: choice == selected,
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      key: ValueKey(
                                        "filter-${choice?.name ?? 'all'}",
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => onSelect(choice),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 4,
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                choice?.icon ??
                                                    Icons.grid_view_rounded,
                                                size: 20,
                                                color: choice == selected
                                                    ? archiveAccent
                                                    : archiveMuted,
                                              ),
                                              Text(
                                                choice?.label ?? '全部',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  height: 1.4,
                                                  fontWeight: choice == selected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: choice == selected
                                                      ? archiveAccent
                                                      : archiveMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
