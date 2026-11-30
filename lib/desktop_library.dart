import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'library.dart';

class DesktopLibrary extends StatefulWidget {
  const DesktopLibrary({
    super.key,
    this.bookShelf,
    this.onFindBook,
    required this.entries,
    required this.filter,
    required this.onFilter,
    required this.onEdit,
    required this.expanded,
  });

  final Widget? bookShelf;
  final VoidCallback? onFindBook;
  final List<Entry> entries;
  final Medium? filter;
  final ValueChanged<Medium?> onFilter;
  final void Function(
    BuildContext anchor, [
    Entry? entry,
    Medium? initialMedium,
  ])
  onEdit;
  final bool expanded;

  @override
  State<DesktopLibrary> createState() => _DesktopLibraryState();
}

class _DesktopLibraryState extends State<DesktopLibrary> {
  final _addAnchor = GlobalKey();
  final _scroll = ScrollController();
  final _seen = <int>{};
  bool _asList = false;

  @override
  void didUpdateWidget(DesktopLibrary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filter != widget.filter && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _add() {
    final anchor = _addAnchor.currentContext;
    if (anchor != null) widget.onEdit(anchor);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        if (widget.onFindBook != null) ...{
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              widget.onFindBook!,
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              widget.onFindBook!,
        },
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _add,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _add,
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: LayoutBuilder(
          builder: (context, box) {
            final iconsOnly =
                box.maxWidth < 600 ||
                (!widget.expanded &&
                    MediaQuery.textScalerOf(context).scale(14) > 21);
            return Row(
              children: [
                _Sidebar(
                  full: widget.expanded,
                  iconsOnly: iconsOnly,
                  entries: widget.entries,
                  selected: widget.filter,
                  onFilter: widget.onFilter,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Toolbar(addAnchor: _addAnchor, onAdd: _add),
                      Expanded(
                        child:
                            widget.bookShelf ??
                            LayoutBuilder(builder: _buildCatalog),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCatalog(BuildContext context, BoxConstraints box) {
    final category = widget.filter;
    final entries = category == null
        ? widget.entries
        : widget.entries.where((entry) => entry.medium == category).toList();
    final gutter = box.maxWidth >= 840
        ? 48.0
        : box.maxWidth >= 420
        ? 28.0
        : 16.0;
    final width = (box.maxWidth - gutter * 2).clamp(1.0, 1320.0);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    const gap = 20.0;
    final columns = ((width + gap) / (198 * textScale.clamp(1.0, 2.0) + gap))
        .floor()
        .clamp(1, width >= 1100 ? 4 : 3);
    final emptyCategories = category == null ? Medium.values : [category];
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 1320 + gutter * 2),
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                box.maxWidth >= 720 ? 40 : 24,
                gutter,
                20,
              ),
              sliver: SliverToBoxAdapter(
                child: _CatalogIntro(
                  category: category,
                  count: entries.length,
                  asList: _asList,
                  onListChanged: (value) => setState(() => _asList = value),
                  onClear: category == null
                      ? null
                      : () => widget.onFilter(null),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
              sliver: entries.isNotEmpty && _asList
                  ? _CompactList(
                      entries: entries,
                      wide: width >= 590 * textScale,
                      onEdit: (context, entry) => widget.onEdit(context, entry),
                    )
                  : _CoverGrid(
                      count: entries.isEmpty
                          ? emptyCategories.length
                          : entries.length,
                      columns: columns,
                      gap: gap,
                      itemBuilder: (context, index) {
                        if (entries.isEmpty) {
                          final medium = emptyCategories[index];
                          return _Cover(
                            key: ValueKey('add-${medium.name}'),
                            medium: medium,
                            onOpen: (anchor) =>
                                widget.onEdit(anchor, null, medium),
                          );
                        }
                        final entry = entries[index];
                        return ArchiveListEntrance(
                          key: ValueKey(entry.id),
                          id: entry.id,
                          seen: _seen,
                          index: index,
                          child: _Cover(
                            medium: entry.medium,
                            entry: entry,
                            onOpen: (anchor) => widget.onEdit(anchor, entry),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.full,
    required this.iconsOnly,
    required this.entries,
    required this.selected,
    required this.onFilter,
  });

  final bool full;
  final bool iconsOnly;
  final List<Entry> entries;
  final Medium? selected;
  final ValueChanged<Medium?> onFilter;

  @override
  Widget build(BuildContext context) {
    final padding = full ? 16.0 : 6.0;
    return Container(
      width: full
          ? 196
          : iconsOnly
          ? 64
          : 84,
      decoration: const BoxDecoration(
        color: Color(0xfff1f0ec),
        border: Border(right: BorderSide(color: archiveLine)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              primary: false,
              padding: EdgeInsets.fromLTRB(padding, 20, padding, 12),
              children: [
                if (full)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        ArchiveBrandMark(size: 40),
                        SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            'Record\nEverything',
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              color: archiveInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Center(
                    child: Tooltip(
                      message: 'Record Everything',
                      child: ArchiveBrandMark(size: 38),
                    ),
                  ),
                SizedBox(height: full ? 44 : 32),
                if (full)
                  const Padding(
                    padding: EdgeInsets.only(left: 12, bottom: 8),
                    child: Text(
                      '馆藏分类',
                      style: TextStyle(
                        fontSize: 14,
                        color: archiveMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                for (final medium in <Medium?>[null, ...Medium.values])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _CategoryButton(
                      key: ValueKey('filter-${medium?.name ?? 'all'}'),
                      medium: medium,
                      count: medium == null
                          ? entries.length
                          : entries.where((e) => e.medium == medium).length,
                      selected: medium == selected,
                      full: full,
                      iconsOnly: iconsOnly,
                      onPressed: () => onFilter(medium),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(color: archiveLine, height: 1),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 8, horizontal: padding),
            child: Align(
              alignment: full ? Alignment.centerLeft : Alignment.center,
              child: const ArchiveMotionButton(),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryButton extends StatelessWidget {
  const _CategoryButton({
    super.key,
    required this.medium,
    required this.count,
    required this.selected,
    required this.full,
    required this.iconsOnly,
    required this.onPressed,
  });

  final Medium? medium;
  final int count;
  final bool selected;
  final bool full;
  final bool iconsOnly;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = medium?.label ?? (full ? '全部作品' : '全部');
    final description = '${medium?.label ?? '全部作品'}，$count 部作品';
    final icon = Icon(
      medium?.icon ?? Icons.grid_view_rounded,
      color: selected ? archiveInk : archiveMuted,
      size: full ? 20 : 21,
    );
    final text = Text(
      label,
      style: TextStyle(
        fontSize: full ? 15 : 13,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? archiveInk : archiveMuted,
      ),
    );
    const radius = BorderRadius.all(Radius.circular(6));
    return Semantics(
      button: true,
      selected: selected,
      label: description,
      child: Tooltip(
        excludeFromSemantics: true,
        message: description,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: selected ? const Color(0xffe4e2dd) : Colors.transparent,
            borderRadius: radius,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onPressed,
              borderRadius: radius,
              child: ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: full ? 12 : 4,
                      vertical: 6,
                    ),
                    child: full
                        ? Row(
                            children: [
                              icon,
                              const SizedBox(width: 10),
                              Expanded(child: text),
                              Text('$count', style: _numberStyle),
                            ],
                          )
                        : iconsOnly
                        ? Center(child: icon)
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [icon, const SizedBox(height: 2), text],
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

const _numberStyle = TextStyle(
  fontSize: 14,
  color: archiveMuted,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.addAnchor, required this.onAdd});
  final GlobalKey addAnchor;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: archivePaper,
        border: Border(bottom: BorderSide(color: archiveLine)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: LayoutBuilder(
        builder: (context, box) {
          final showAddLabel =
              box.maxWidth >=
              284 * MediaQuery.textScalerOf(context).scale(14) / 14;
          return Row(
            children: [
              const Icon(Icons.folder_outlined, size: 19, color: archiveMuted),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '本机资料库',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: archiveInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                key: addAnchor,
                child: showAddLabel
                    ? FilledButton.icon(
                        key: const ValueKey('add-work'),
                        style: FilledButton.styleFrom(
                          backgroundColor: archiveAccent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          minimumSize: const Size(48, 36),
                          visualDensity: VisualDensity.standard,
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: onAdd,
                        label: const Text('添加作品'),
                        icon: const Icon(Icons.add_rounded, size: 19),
                      )
                    : IconButton.filled(
                        key: const ValueKey('add-work'),
                        style: IconButton.styleFrom(
                          backgroundColor: archiveAccent,
                          foregroundColor: Colors.white,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: onAdd,
                        tooltip: '添加作品',
                        icon: const Icon(Icons.add_rounded),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CatalogIntro extends StatelessWidget {
  const _CatalogIntro({
    required this.category,
    required this.count,
    required this.asList,
    required this.onListChanged,
    required this.onClear,
  });

  final Medium? category;
  final int count;
  final bool asList;
  final ValueChanged<bool> onListChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final title = category == null ? '我的馆藏' : '${category!.label}馆藏';
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                color: archiveInk,
                fontSize: box.maxWidth < 400 ? 36 : 48,
                height: 1.18,
                letterSpacing: -1.6,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: archiveInk),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 4,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '$count 部作品',
                  style: _numberStyle.copyWith(color: archiveInk),
                ),
              ),
              if (count > 0)
                _ViewMode(asList: asList, onChanged: onListChanged)
              else if (onClear != null)
                TextButton(onPressed: onClear, child: const Text('查看全部作品')),
            ],
          ),
          if (count == 0)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                category == null ? '选择类别，添加第一部作品。' : '这个分类还没有作品。',
                style: const TextStyle(fontSize: 16, color: archiveMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _ViewMode extends StatelessWidget {
  const _ViewMode({required this.asList, required this.onChanged});
  final bool asList;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: archiveLine),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ArchiveSelectionTrack(
              count: 2,
              index: asList ? 1 : 0,
              color: const Color(0xffeae8e2),
              radius: 7,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final list in [false, true])
                Semantics(
                  selected: list == asList,
                  child: IconButton(
                    key: ValueKey(list ? 'view-list' : 'view-grid'),
                    tooltip: list ? '列表视图' : '封面视图',
                    onPressed: () => onChanged(list),
                    iconSize: 20,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      backgroundColor: Colors.transparent,
                      foregroundColor: list == asList
                          ? archiveInk
                          : archiveMuted,
                    ),
                    icon: Icon(
                      list ? Icons.view_list_outlined : Icons.grid_view_rounded,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CoverGrid extends StatelessWidget {
  const _CoverGrid({
    required this.count,
    required this.columns,
    required this.gap,
    required this.itemBuilder,
  });
  final int count;
  final int columns;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    // Lazy rows let enlarged text and wrapped titles determine their own height.
    return SliverList.builder(
      itemCount: (count / columns).ceil(),
      itemBuilder: (context, row) => Padding(
        padding: const EdgeInsets.only(bottom: 28),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var col = 0; col < columns; col++) ...[
              if (col != 0) SizedBox(width: gap),
              Expanded(
                child: row * columns + col < count
                    ? itemBuilder(context, row * columns + col)
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatefulWidget {
  const _Cover({
    super.key,
    required this.medium,
    required this.onOpen,
    this.entry,
  });
  final Medium medium;
  final Entry? entry;
  final ValueChanged<BuildContext> onOpen;

  @override
  State<_Cover> createState() => _CoverState();
}

class _CoverState extends State<_Cover> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final active = _hovered || _focused;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final title = entry?.title ?? '添加${widget.medium.label}';
    final action = entry == null ? title : '编辑${entry.medium.label}，$title';
    return Semantics(
      button: true,
      label: action,
      value: entry?.note,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => widget.onOpen(context),
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: active && !reduced ? 1.0 : 0.0),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) {
                    final transform = Matrix4.identity()
                      ..setEntry(3, 2, .001)
                      ..translateByDouble(0, -4 * t, 0, 1)
                      ..rotateY(-.045 * t)
                      ..scaleByDouble(1 + .014 * t, 1 + .014 * t, 1, 1);
                    return Transform(
                      alignment: Alignment.centerLeft,
                      transform: transform,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            if (t > 0)
                              BoxShadow(
                                color: archiveInk.withValues(alpha: .14 * t),
                                blurRadius: 14 * t,
                                offset: Offset(0, 5 * t),
                              ),
                          ],
                        ),
                        child: child,
                      ),
                    );
                  },
                  child: AspectRatio(
                    aspectRatio: 1.14,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: MediaArtwork(
                            medium: widget.medium,
                            workId: entry?.id,
                          ),
                        ),
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _focused
                                    ? archiveInk
                                    : archiveInk.withValues(alpha: .10),
                                width: _focused ? 2 : 1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: archiveInk,
                          fontSize: 20,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (entry == null)
                      Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: active ? archiveAccent : archiveInk,
                      )
                    else
                      Text(
                        entry.medium.label,
                        style: const TextStyle(
                          fontSize: 13,
                          color: archiveMuted,
                        ),
                      ),
                  ],
                ),
                if (entry != null && entry.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    entry.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: archiveMuted,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Divider(color: archiveLine, height: 1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactList extends StatelessWidget {
  const _CompactList({
    required this.entries,
    required this.wide,
    required this.onEdit,
  });
  final List<Entry> entries;
  final bool wide;
  final void Function(BuildContext anchor, Entry entry) onEdit;

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        if (wide)
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              color: const Color(0xfff0efea),
              child: DefaultTextStyle(
                style: DefaultTextStyle.of(context).style
                    .copyWith(color: archiveMuted, fontSize: 14),
                child: const Row(
                  children: [
                    Expanded(flex: 5, child: Text('作品名称')),
                    Expanded(flex: 2, child: Text('类别')),
                    Expanded(flex: 5, child: Text('备注')),
                    SizedBox(width: 20),
                  ],
                ),
              ),
            ),
          ),
        SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final entry = entries[i];
            return Semantics(
              key: ValueKey(entry.id),
              button: true,
              label: '编辑${entry.medium.label}，${entry.title}',
              value: entry.note,
              child: Material(
                type: MaterialType.transparency,
                child: Builder(
                  builder: (anchor) => InkWell(
                    onTap: () => onEdit(anchor, entry),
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
                                  MediaMark(medium: entry.medium, size: 38),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            entry.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 17,
                                              color: archiveInk,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (!wide)
                                            Text(
                                              entry.note.isEmpty
                                                  ? entry.medium.label
                                                  : entry.note,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: _numberStyle,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (wide) ...[
                              Expanded(
                                flex: 2,
                                child: Text(
                                  entry.medium.label,
                                  style: _numberStyle,
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: Text(
                                  entry.note.isEmpty ? '—' : entry.note,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: _numberStyle,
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
    );
  }
}
