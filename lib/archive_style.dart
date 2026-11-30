import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'library.dart';

const archiveInk = Color(0xff202124);
const archivePaper = Color(0xfffaf9f6);
const archiveAccent = Color(0xffb84024);
const archiveMuted = Color(0xff62625f);
const archiveLine = Color(0xffdfded8);
const archiveTrack = Color(0xfff1f0ec);

const archiveSurface = Color(0xffffffff);
const archiveTabularFigures = [FontFeature.tabularFigures()];
const posterThumbnailSize = Size(40, 60);
const posterPreviewSize = Size(76, 114);

Route<T> archiveRoute<T>(
  BuildContext context,
  WidgetBuilder builder, {
  RouteSettings? settings,
  bool fullscreenDialog = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    return PageRouteBuilder<T>(
      settings: settings,
      fullscreenDialog: fullscreenDialog,
      pageBuilder: (context, _, _) => builder(context),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }
  return MaterialPageRoute<T>(
    settings: settings,
    fullscreenDialog: fullscreenDialog,
    builder: builder,
  );
}

extension MediaAppearance on Medium {
  IconData get icon => switch (this) {
    Medium.book => Icons.menu_book_rounded,
    Medium.screen => Icons.movie_outlined,
    Medium.game => Icons.sports_esports_outlined,
  };

  Color get identityColor => switch (this) {
    Medium.book => const Color(0xff263b9e),
    Medium.screen => const Color(0xffa53a20),
    Medium.game => const Color(0xff80446f),
  };

  Color get tint => switch (this) {
    Medium.book => const Color(0xffe5e9fa),
    Medium.screen => const Color(0xfff9e4dc),
    Medium.game => const Color(0xfff3e3ee),
  };
}

class ArchiveMotion extends InheritedWidget {
  const ArchiveMotion({
    super.key,
    required this.reduced,
    required this.systemReduced,
    required this.onChanged,
    required super.child,
  });

  final bool reduced;
  final bool systemReduced;
  final ValueChanged<bool> onChanged;

  @override
  bool updateShouldNotify(ArchiveMotion oldWidget) =>
      reduced != oldWidget.reduced || systemReduced != oldWidget.systemReduced;
}

class ArchiveMotionButton extends StatelessWidget {
  const ArchiveMotionButton({super.key});

  @override
  Widget build(BuildContext context) {
    final motion = context.dependOnInheritedWidgetOfExactType<ArchiveMotion>()!;
    return Semantics(
      toggled: motion.reduced,
      child: IconButton(
        tooltip: motion.systemReduced
            ? '系统已启用减少动态效果'
            : (motion.reduced ? '恢复动态效果' : '减少动态效果'),
        onPressed: motion.systemReduced
            ? null
            : () => motion.onChanged(!motion.reduced),
        iconSize: 21,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        color: motion.reduced ? archiveAccent : archiveMuted,
        icon: Icon(
          motion.reduced
              ? Icons.motion_photos_off_outlined
              : Icons.motion_photos_on_outlined,
        ),
      ),
    );
  }
}

class ArchiveBrandMark extends StatelessWidget {
  const ArchiveBrandMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: const _BrandPainter()),
  );
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    final paint = Paint()..color = archiveInk;
    // A printer's monogram: a cutout R and a vermilion registration dot.
    final letter = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(3, 4)
      ..lineTo(19, 4)
      ..cubicTo(27, 4, 32, 8, 32, 15)
      ..cubicTo(32, 20, 29, 23.5, 24.3, 25.2)
      ..lineTo(33, 36)
      ..lineTo(22.5, 36)
      ..lineTo(14.6, 26)
      ..lineTo(12, 26)
      ..lineTo(12, 36)
      ..lineTo(3, 36)
      ..close()
      ..moveTo(12, 11)
      ..lineTo(18.3, 11)
      ..cubicTo(25.5, 11, 25.5, 19, 18.3, 19)
      ..lineTo(12, 19)
      ..close();
    canvas.drawPath(letter, paint);
    canvas.drawCircle(
      const Offset(35.5, 6.8),
      3.1,
      paint..color = archiveAccent,
    );
  }

  @override
  bool shouldRepaint(_BrandPainter oldDelegate) => false;
}

class MediaMark extends StatelessWidget {
  const MediaMark({super.key, required this.medium, this.size = 48});

  final Medium medium;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: medium.tint,
        borderRadius: BorderRadius.circular(size * .17),
      ),
      alignment: Alignment.center,
      child: Icon(medium.icon, size: size * .51, color: medium.identityColor),
    ),
  );
}

class ArchiveCovers extends InheritedWidget {
  const ArchiveCovers({
    super.key,
    required this.lookup,
    required this.revision,
    required super.child,
  });
  final Uint8List? Function(int id) lookup;
  final int revision;
  @override
  bool updateShouldNotify(ArchiveCovers oldWidget) =>
      revision != oldWidget.revision;
}

class CatalogThumbnail extends StatelessWidget {
  const CatalogThumbnail({super.key, required this.medium, this.workId});
  final Medium medium;
  final int? workId;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: posterThumbnailSize,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        border: Border.all(
          color: archiveInk.withValues(alpha: .10),
          width: .75,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: ColoredBox(
          color: medium.tint,
          child: MediaArtwork(
            medium: medium,
            workId: workId,
            cacheWidth:
                (posterThumbnailSize.width *
                        MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
          ),
        ),
      ),
    ),
  );
}

class PortraitPoster extends StatelessWidget {
  const PortraitPoster({
    super.key,
    required this.medium,
    this.workId,
    this.heroTag,
  });
  final Medium medium;
  final int? workId;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final id = workId;
    final bytes = id == null
        ? null
        : context
              .dependOnInheritedWidgetOfExactType<ArchiveCovers>()
              ?.lookup(id);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AspectRatio(
      aspectRatio: 2 / 3,
      child: LayoutBuilder(
        builder: (context, box) {
          final cacheHeight = (box.maxHeight * dpr).ceil();
          final plate = DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(
                color: archiveInk.withValues(alpha: .09),
                width: .75,
              ),
            ),
            child: ColoredBox(
              color: medium.tint,
              child: MediaArtwork(
                medium: medium,
                workId: workId,
                fit: BoxFit.cover,
                cacheHeight: cacheHeight,
              ),
            ),
          );
          if (heroTag == null || reduced) return plate;
          return Hero(
            tag: heroTag!,
            flightShuttleBuilder: (_, _, _, _, _) => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.all(
                  color: archiveInk.withValues(alpha: .14),
                  width: .75,
                ),
              ),
              child: ColoredBox(
                color: medium.tint,
                child: bytes == null
                    ? MediaArtwork(medium: medium, fit: BoxFit.cover)
                    : Image.memory(
                        bytes,
                        cacheHeight: cacheHeight,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) =>
                            MediaArtwork(medium: medium, fit: BoxFit.cover),
                      ),
              ),
            ),
            child: plate,
          );
        },
      ),
    );
  }
}

class PosterTile extends StatelessWidget {
  const PosterTile({
    super.key,
    required this.medium,
    this.workId,
    this.heroTag,
    required this.title,
    this.caption = '',
  });
  final Medium medium;
  final int? workId;
  final Object? heroTag;
  final String title, caption;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PortraitPoster(medium: medium, workId: workId, heroTag: heroTag),
      const SizedBox(height: 8),
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: archiveInk,
          fontSize: 17,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (caption.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: archiveMuted,
              fontSize: 14,
              height: 1.35,
            ),
          ),
        ),
    ],
  );
}

/// Lazy rows leave room for wrapped captions and keep the last row aligned.
class SliverPosterWall extends StatelessWidget {
  const SliverPosterWall({
    super.key,
    required this.mobile,
    required this.count,
    required this.itemBuilder,
  });
  final bool mobile;
  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final gap = mobile ? 12.0 : 20.0;
      final textScale = (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(
        1.0,
        1.5,
      );
      final targetWidth = (mobile ? 166 : 194) * textScale;
      final columns = math.max(
        1,
        ((box.crossAxisExtent + gap) / (targetWidth + gap)).round(),
      );
      return SliverList.builder(
        itemCount: (count + columns - 1) ~/ columns,
        itemBuilder: (context, row) => Padding(
          padding: EdgeInsets.only(bottom: mobile ? 20 : 26),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var col = 0; col < columns; col++) ...[
                if (col > 0) SizedBox(width: gap),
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
    },
  );
}

/// Each still life identifies a medium, independent of the work's own cover.
class MediaArtwork extends StatelessWidget {
  const MediaArtwork({
    super.key,
    required this.medium,
    this.workId,
    this.cacheWidth,
    this.cacheHeight,
    this.fit,
    this.alignment = Alignment.center,
  });

  final Medium medium;
  final int? workId;
  final int? cacheWidth, cacheHeight;
  final BoxFit? fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final id = workId;
    if (id != null) {
      final bytes = context
          .dependOnInheritedWidgetOfExactType<ArchiveCovers>()
          ?.lookup(id);
      if (bytes != null) {
        return Image.memory(
          bytes,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          fit: fit ?? (medium == Medium.screen ? BoxFit.cover : BoxFit.contain),
          alignment: alignment,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => _stock(),
        );
      }
    }
    return _stock();
  }

  Widget _stock() => Image.asset(
    'assets/art/${medium.name}.webp',
    fit: fit ?? BoxFit.cover,
    alignment: alignment,
    width: double.infinity,
    height: double.infinity,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => ColoredBox(
      color: medium.tint,
      child: Center(
        child: Icon(medium.icon, size: 40, color: medium.identityColor),
      ),
    ),
  );
}

/// Paint behind a row of equally sized options. Its hit areas and labels stay
/// put while the selection travels between them.
class ArchiveSelectionTrack extends StatelessWidget {
  const ArchiveSelectionTrack({
    super.key,
    required this.count,
    required this.index,
    required this.color,
    this.radius = 8,
  }) : assert(count > 0),
       assert(index >= 0 && index < count);

  final int count;
  final int index;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final slot = Directionality.of(context) == TextDirection.ltr
        ? index
        : count - 1 - index;
    final target = Rect.fromLTWH(slot / count, 0, 1 / count, 1);
    Widget paint(Rect rect) => CustomPaint(
      size: Size.infinite,
      painter: _TrackPainter(rect, color, radius),
    );
    if (MediaQuery.disableAnimationsOf(context)) return paint(target);
    return TweenAnimationBuilder<Rect>(
      tween: _TrackTween(target),
      duration: const Duration(milliseconds: 280),
      builder: (_, rect, _) => paint(rect),
    );
  }
}

class _TrackTween extends Tween<Rect> {
  _TrackTween(Rect target) : super(begin: target, end: target);

  @override
  Rect lerp(double t) {
    final from = begin!;
    final to = end!;
    final rect = Rect.lerp(from, to, Curves.easeOutCubic.transform(t))!;
    final travel = (to.center.dx - from.center.dx).abs();
    final stretch =
        math.min(to.width * .16, travel / 2) * math.sin(math.pi * t);
    return Rect.fromLTRB(
      (rect.left - stretch).clamp(0, 1),
      0,
      (rect.right + stretch).clamp(0, 1),
      1,
    );
  }
}

class _TrackPainter extends CustomPainter {
  const _TrackPainter(this.rect, this.color, this.radius);
  final Rect rect;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          rect.left * size.width,
          0,
          rect.right * size.width,
          size.height,
        ),
        Radius.circular(radius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.rect != rect || old.color != color || old.radius != radius;
}

class ArchiveListEntrance extends StatefulWidget {
  const ArchiveListEntrance({
    super.key,
    required this.index,
    required this.seen,
    required this.id,
    required this.child,
  });
  final int index;
  final Set<int> seen;
  final int id;
  final Widget child;

  @override
  State<ArchiveListEntrance> createState() => _ArchiveListEntranceState();
}

class _ArchiveListEntranceState extends State<ArchiveListEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _entrance;
  late final int _index = widget.index;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_initialized) {
      if (reduced) _entrance?.value = 1;
      return;
    }
    _initialized = true;
    if (widget.seen.add(widget.id) && _index < 6 && !reduced) {
      _entrance = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 240 + 24 * _index),
      )..forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final animation = _entrance;
    if (animation == null) return widget.child;
    final start = 24 * _index / (240 + 24 * _index);
    return AnimatedBuilder(
      animation: animation,
      child: widget.child,
      builder: (_, child) {
        final t = Interval(start, 1).transform(animation.value);
        return Opacity(
          opacity: Curves.easeOut.transform(t),
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - Curves.easeOutBack.transform(t))),
            child: child,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _entrance?.dispose();
    super.dispose();
  }
}

class ArchiveSegmented<T> extends StatelessWidget {
  const ArchiveSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.accentColor = archiveInk,
    this.compact = false,
  });

  final List<({T value, String label})> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final Color accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = items.indexWhere((item) => item.value == selected);
    final activeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final minItemWidth = (compact ? 62.0 : 72.0) * textScale;
    final minHeight = compact ? 40.0 : 48.0;
    return LayoutBuilder(
      builder: (context, box) {
        final canFitTrack =
            box.hasBoundedWidth &&
            items.isNotEmpty &&
            items.length * minItemWidth + 8 <= box.maxWidth;
        if (canFitTrack) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: archiveTrack,
              border: Border.all(color: archiveLine),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ArchiveSelectionTrack(
                      count: items.length,
                      index: activeIndex,
                      color: archiveSurface,
                      radius: 7,
                    ),
                  ),
                  Row(
                    children: [
                      for (final item in items)
                        Expanded(
                          child: _SegmentOption(
                            label: item.label,
                            selected: item.value == selected,
                            accentColor: accentColor,
                            minHeight: minHeight - 6,
                            solidBackground: false,
                            onTap: () => onSelected(item.value),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: archiveTrack,
              border: Border.all(color: archiveLine),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in items)
                    _SegmentOption(
                      label: item.label,
                      selected: item.value == selected,
                      accentColor: accentColor,
                      minHeight: minHeight - 6,
                      solidBackground: true,
                      onTap: () => onSelected(item.value),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SegmentOption extends StatelessWidget {
  const _SegmentOption({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.minHeight,
    required this.solidBackground,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final double minHeight;
  final bool solidBackground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: solidBackground && selected
              ? archiveSurface
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(7),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: 48,
                minHeight: math.max(40, minHeight),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accentColor : archiveMuted,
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

class ArchiveViewMode extends StatelessWidget {
  const ArchiveViewMode({
    super.key,
    required this.asList,
    required this.onChanged,
  });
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
