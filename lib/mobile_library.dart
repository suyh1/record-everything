import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'archive_motion.dart';
import 'archive_style.dart';
import 'library.dart';
import 'library_bento.dart';

typedef _OpenEditor = void Function(
  BuildContext anchor, [
  Entry? entry,
  Medium? initialMedium,
]);

class MobileLibrary extends StatefulWidget {
  const MobileLibrary({
    super.key,
    this.shelf,
    this.spotlights = const [],
    required this.entries,
    required this.filter,
    required this.onFilter,
    required this.onEdit,
    required this.onSettings,
  });

  final Widget? shelf;
  final List<ActiveSpotlight> spotlights;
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
                        allEntries: widget.entries,
                        spotlights: filter == null ? widget.spotlights : const [],
                        filter: filter,
                        canShowAll:
                            widget.entries.isNotEmpty && visible.isEmpty,
                        onShowAll: () => widget.onFilter(null),
                        onFilter: widget.onFilter,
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
              style: TextButton.styleFrom(
                foregroundColor: archiveMuted,
                minimumSize: const Size(48, 48),
              ),
            ),
            const SizedBox(width: 4),
            Builder(
              builder: (anchor) => IconButton.filled(
                key: const ValueKey('add-work'),
                tooltip: '添加作品',
                onPressed: () => onEdit(anchor),
                icon: const Icon(Icons.add_rounded, size: 24),
                style: IconButton.styleFrom(
                  backgroundColor: archiveAccent,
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

class _Collection extends StatelessWidget {
  const _Collection({
    super.key,
    required this.entries,
    required this.allEntries,
    required this.spotlights,
    required this.filter,
    required this.canShowAll,
    required this.onShowAll,
    required this.onFilter,
    required this.onEdit,
    required this.seen,
  });
  final List<Entry> entries;
  final List<Entry> allEntries;
  final List<ActiveSpotlight> spotlights;
  final Medium? filter;
  final bool canShowAll;
  final VoidCallback onShowAll;
  final ValueChanged<Medium?> onFilter;
  final _OpenEditor onEdit;
  final Set<int> seen;

  @override
  Widget build(BuildContext context) {
    final empty = entries.isEmpty;
    final categories = filter == null ? Medium.values : [filter!];
    return CustomScrollView(
      key: PageStorageKey('mobile-${filter?.name ?? 'all'}'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entries.length} 部作品',
                  style: const TextStyle(
                    color: archiveAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: archiveTabularFigures,
                  ),
                ),
                Semantics(
                  header: true,
                  child: Text(
                    filter == null ? '我的馆藏' : '${filter!.label}馆藏',
                    style: const TextStyle(
                      fontSize: 40,
                      height: 1.23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.6,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: archiveInk),
                if (spotlights.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  LibraryBento(
                    items: spotlights,
                    entries: allEntries,
                    mobile: true,
                    onOpen: (anchor, entry) => onEdit(anchor, entry),
                    onFilter: onFilter,
                  ),
                ],
                if (empty)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('收藏第一部作品'),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverPosterWall(
            mobile: true,
            count: empty ? categories.length : entries.length,
            itemBuilder: (context, index) {
              final entry = empty ? null : entries[index];
              final medium = entry?.medium ?? categories[index];
              final tile = ArchiveTiltPlate(
                key: ValueKey(
                  entry == null
                      ? 'add-${medium.name}'
                      : 'open-work-${entry.id}',
                ),
                enableTilt: false,
                onTap: () => onEdit(context, entry, medium),
                child: PosterTile(
                  medium: medium,
                  workId: entry?.id,
                  heroTag: entry == null ? null : 'work-cover-${entry.id}',
                  title: entry?.title ?? '添加${medium.label}',
                  caption: entry == null
                      ? ''
                      : [
                          medium.label,
                          if (entry.note.isNotEmpty) entry.note,
                        ].join(' · '),
                ),
              );
              return entry == null
                  ? tile
                  : ArchiveListEntrance(
                      key: ValueKey(entry.id),
                      id: entry.id,
                      index: index,
                      seen: seen,
                      child: tile,
                    );
            },
          ),
        ),
        if (canShowAll)
          SliverToBoxAdapter(
            child: TextButton(
              onPressed: onShowAll,
              child: const Text('查看全部作品'),
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: MediaQuery.viewPaddingOf(context).bottom + 96,
          ),
        ),
      ],
    );
  }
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
