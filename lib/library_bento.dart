import 'package:material_ui/material_ui.dart';

import 'archive_motion.dart';
import 'archive_style.dart';
import 'library.dart';

class ActiveSpotlight {
  const ActiveSpotlight({
    required this.entry,
    required this.badge,
    required this.subtitle,
    this.progress,
    this.highlighted = false,
  });

  final Entry entry;
  final String badge;
  final String subtitle;
  final double? progress;
  final bool highlighted;
}

/// Editorial Bento Grid for「全部馆藏」surfacing works actively in progress
/// across books, films/shows, and games.
class LibraryBento extends StatelessWidget {
  const LibraryBento({
    super.key,
    required this.items,
    required this.entries,
    required this.mobile,
    required this.onOpen,
    required this.onFilter,
  });

  final List<ActiveSpotlight> items;
  final List<Entry> entries;
  final bool mobile;
  final void Function(BuildContext anchor, Entry entry) onOpen;
  final ValueChanged<Medium?> onFilter;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scale = (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(
      1.0,
      2.0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '正在进行',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: archiveInk,
                ),
              ),
            ),
            Text(
              '${items.length} 部进行中',
              style: const TextStyle(
                fontSize: 13,
                color: archiveMuted,
                fontFeatures: archiveTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (mobile)
          SizedBox(
            height: 132 * scale,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) => SizedBox(
                width: 272,
                child: _BentoCard(
                  item: items[index],
                  primary: index == 0,
                  mobile: true,
                  onOpen: onOpen,
                ),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, box) {
              final primary = items.first;
              final secondary = items.skip(1).take(2).toList();
              final summaryTile = _SummaryTile(
                entries: entries,
                onFilter: onFilter,
              );
              if (box.maxWidth < 720) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BentoCard(
                      item: primary,
                      primary: true,
                      mobile: false,
                      onOpen: onOpen,
                    ),
                    for (final item in secondary) ...[
                      const SizedBox(height: 12),
                      _BentoCard(
                        item: item,
                        primary: false,
                        mobile: false,
                        onOpen: onOpen,
                      ),
                    ],
                  ],
                );
              }
              return SizedBox(
                height: (secondary.length > 1 ? 256 : 236) * scale,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 6,
                      child: _BentoCard(
                        item: primary,
                        primary: true,
                        mobile: false,
                        onOpen: onOpen,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (secondary.isNotEmpty) ...[
                            Expanded(
                              child: _BentoCard(
                                item: secondary.first,
                                primary: false,
                                mobile: false,
                                onOpen: onOpen,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Expanded(
                            child: secondary.length > 1
                                ? _BentoCard(
                                    item: secondary[1],
                                    primary: false,
                                    mobile: false,
                                    onOpen: onOpen,
                                  )
                                : summaryTile,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _BentoCard extends StatelessWidget {
  const _BentoCard({
    required this.item,
    required this.primary,
    required this.mobile,
    required this.onOpen,
  });

  final ActiveSpotlight item;
  final bool primary;
  final bool mobile;
  final void Function(BuildContext anchor, Entry entry) onOpen;

  @override
  Widget build(BuildContext context) {
    final dark = primary;
    final radius = BorderRadius.circular(14);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? archiveInk : archiveSurface,
        borderRadius: radius,
        border: dark ? null : Border.all(color: archiveLine),
      ),
      child: Builder(
        builder: (anchor) => ArchiveTiltPlate(
          enableTilt: !mobile,
          borderRadius: radius,
          focusColor: item.entry.medium.tint,
          onTap: () => onOpen(anchor, item.entry),
          child: Padding(
            padding: mobile
                ? const EdgeInsets.all(12)
                : (primary
                      ? const EdgeInsets.all(18)
                      : const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        )),
            child: Row(
              children: [
                SizedBox(
                  width: mobile ? 56 : (primary ? 82 : 52),
                  child: PortraitPoster(
                    medium: item.entry.medium,
                    workId: item.entry.id,
                  ),
                ),
                SizedBox(width: mobile ? 12 : 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: dark
                                  ? Colors.white.withValues(alpha: .14)
                                  : item.entry.medium.tint,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.badge,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.2,
                                fontWeight: FontWeight.w700,
                                color: dark
                                    ? const Color(0xffe9c8b4)
                                    : item.entry.medium.identityColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: primary && !mobile ? 19 : 16,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: dark ? Colors.white : archiveInk,
                        ),
                      ),
                      if (item.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.25,
                            color: dark ? Colors.white70 : archiveMuted,
                            fontFeatures: archiveTabularFigures,
                          ),
                        ),
                      ],
                      if (item.progress != null) ...[
                        const SizedBox(height: 7),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: item.progress!.clamp(0, 1),
                            minHeight: 4,
                            color: dark
                                ? const Color(0xffeca889)
                                : item.entry.medium.identityColor,
                            backgroundColor: dark
                                ? const Color(0xff494a4e)
                                : archiveLine,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(
                  Icons.north_east_rounded,
                  size: 18,
                  color: dark ? Colors.white60 : archiveMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (dark && item.highlighted) {
      return ArchiveGlowFrame(active: true, borderRadius: radius, child: surface);
    }
    return surface;
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({required this.entries, required this.onFilter});
  final List<Entry> entries;
  final ValueChanged<Medium?> onFilter;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: archiveTrack,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: archiveLine),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            for (final medium in Medium.values)
              Expanded(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onFilter(medium),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 4,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${entries.where((e) => e.medium == medium).length}',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: medium.identityColor,
                              fontFeatures: archiveTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            medium.label,
                            style: const TextStyle(
                              fontSize: 12,
                              color: archiveMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
