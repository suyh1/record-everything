import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'artwork_backdrop.dart';
import 'library.dart';

/// Keep artwork fixed behind navigation and scrolling content.
class ArtworkDetailPage extends StatelessWidget {
  const ArtworkDetailPage({
    super.key,
    required this.medium,
    required this.title,
    required this.pageTitle,
    required this.cover,
    required this.mobile,
    required this.actions,
    required this.content,
    this.backdrop,
    this.heroTag,
    this.maxWidth = 1120,
    this.scrollKey,
  });

  final Medium medium;
  final String title, pageTitle;
  final Uint8List? cover;
  final bool mobile;
  final ImageProvider? backdrop;
  final Object? heroTag;
  final List<Widget> actions;
  final List<Widget> Function(double width) content;
  final double maxWidth;
  final PageStorageKey<String>? scrollKey;

  Widget _title(bool immersive) => Semantics(
    header: true,
    child: Text(
      title,
      style: TextStyle(
        color: immersive ? Colors.white : archiveInk,
        fontSize: mobile ? 29 : 38,
        height: 1.16,
        fontWeight: FontWeight.w700,
        letterSpacing: -.8,
        shadows: immersive
            ? const [
                Shadow(
                  blurRadius: 8,
                  color: Colors.black87,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
    ),
  );

  Widget _portrait(
    BuildContext context,
    ImageInfo? artwork,
    double available,
    bool immersive, {
    required bool loading,
  }) {
    final width = (available * .34).clamp(76.0, mobile ? 124.0 : 150.0);
    Widget plate = Container(
      width: width,
      height: width * 1.5,
      decoration: BoxDecoration(
        color: immersive ? Colors.black26 : medium.tint,
        boxShadow: immersive
            ? const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ]
            : null,
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(
          color: immersive
              ? Colors.white.withValues(alpha: .22)
              : archiveInk.withValues(alpha: .10),
          width: .75,
        ),
      ),
      child: artwork != null
          ? RawImage(image: artwork.image, fit: BoxFit.contain)
          : cover != null
          ? Image.memory(
              cover!,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => MediaArtwork(medium: medium),
            )
          : loading
          ? const SizedBox.expand()
          : MediaArtwork(medium: medium),
    );
    if (heroTag != null && !MediaQuery.disableAnimationsOf(context)) {
      plate = Hero(tag: heroTag!, child: plate);
    }
    return Row(
      children: [
        plate,
        SizedBox(width: mobile ? 16 : 24),
        Expanded(child: _title(immersive)),
      ],
    );
  }

  Widget _page(
    BuildContext context,
    ImageInfo? background,
    ImageInfo? portrait, {
    required bool showCover,
    required bool loading,
  }) {
    final immersive =
        background != null ||
        (loading && (cover != null || backdrop != null)) ||
        medium != Medium.book;
    final outer = mobile ? 16.0 : 28.0;
    final page = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: immersive ? Colors.black : archivePaper),
        if (immersive)
          !showCover &&
                  heroTag != null &&
                  !MediaQuery.disableAnimationsOf(context)
              ? Hero(
                  tag: heroTag!,
                  child: ArtworkBackdrop(
                    image: background?.image,
                    medium: medium,
                    loading: loading,
                  ),
                )
              : ArtworkBackdrop(
                  image: background?.image,
                  medium: medium,
                  loading: loading,
                ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(pageTitle),
            actions: actions,
            backgroundColor: Colors.transparent,
            scrolledUnderElevation: 0,
            elevation: 0,
            foregroundColor: immersive ? Colors.white : archiveInk,
            iconTheme: IconThemeData(
              color: immersive ? Colors.white : archiveInk,
            ),
            actionsIconTheme: IconThemeData(
              color: immersive ? Colors.white : archiveInk,
            ),
            systemOverlayStyle: immersive
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final available = box.maxWidth - outer * 2;
                    return CustomScrollView(
                      key: scrollKey,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(outer, 12, outer, 18),
                          sliver: SliverToBoxAdapter(
                            child: Container(
                              alignment: Alignment.bottomLeft,
                              constraints: BoxConstraints(
                                minHeight: immersive
                                    ? (box.maxHeight * .32).clamp(80.0, 250.0)
                                    : 0,
                              ),
                              child: showCover
                                  ? _portrait(
                                      context,
                                      portrait,
                                      available,
                                      immersive,
                                      loading: loading,
                                    )
                                  : _title(immersive),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(outer, 0, outer, 32),
                          sliver: SliverMainAxisGroup(
                            slivers: content(available),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (!immersive) return page;
    final base = Theme.of(context);
    const colors = ColorScheme.dark(
      primary: Colors.white,
      onPrimary: Colors.black,
      surface: Color(0xff202124),
      onSurface: Colors.white,
      onSurfaceVariant: Color(0xffeeeeee),
      outline: Colors.white60,
    );
    return Theme(
      data: base.copyWith(
        colorScheme: colors,
        canvasColor: colors.surface,
        scaffoldBackgroundColor: colors.surface,
        textTheme: base.textTheme.apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        dividerColor: Colors.white24,
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xff25262a),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: .16)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.black.withValues(alpha: .36),
          labelStyle: const TextStyle(color: Colors.white70),
          hintStyle: const TextStyle(color: Colors.white54),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: Colors.white.withValues(alpha: .30)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: Colors.white.withValues(alpha: .30)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white, width: 1.3),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: archivePaper,
            foregroundColor: archiveInk,
            shape: const StadiumBorder(),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: Colors.black.withValues(alpha: .28),
            side: BorderSide(color: Colors.white.withValues(alpha: .36)),
            shape: const StadiumBorder(),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: Colors.black.withValues(alpha: .38),
          selectedColor: archivePaper,
          shape: const StadiumBorder(),
          labelStyle: base.textTheme.labelLarge?.copyWith(color: Colors.white),
          secondaryLabelStyle: base.textTheme.labelLarge?.copyWith(
            color: archiveInk,
            fontWeight: FontWeight.w700,
          ),
          checkmarkColor: archiveInk,
          side: BorderSide(color: Colors.white.withValues(alpha: .34)),
        ),
      ),
      child: page,
    );
  }

  bool _wide(ImageInfo? frame) =>
      frame != null && frame.image.width > frame.image.height;
  bool _tall(ImageInfo? frame) =>
      frame != null && frame.image.height > frame.image.width;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final preferPortrait = mobile && size.height > size.width;
    return _ArtworkImage(
      provider: cover == null ? null : MemoryImage(cover!),
      builder: (local, pending) => _ArtworkImage(
        provider: preferPortrait && (pending || _tall(local)) ? null : backdrop,
        builder: (remote, loadingRemote) {
          final portrait = _tall(local)
              ? local
              : (_tall(remote) ? remote : null);
          final landscape = _wide(remote)
              ? remote
              : (_wide(local) ? local : null);
          final artwork = portrait ?? local ?? remote;
          final oriented = preferPortrait ? portrait ?? landscape : landscape;
          return _page(
            context,
            oriented ?? artwork,
            artwork,
            loading: pending || loadingRemote,
            showCover: artwork == null
                ? (medium == Medium.book ||
                      (!preferPortrait && cover != null && backdrop == null))
                : (!preferPortrait && oriented == null),
          );
        },
      ),
    );
  }
}

/// Inspect the same decoded frame we paint, including when a remote backdrop
/// is missing or the source unexpectedly returns a portrait.
class _ArtworkImage extends StatefulWidget {
  const _ArtworkImage({required this.provider, required this.builder});
  final ImageProvider? provider;
  final Widget Function(ImageInfo?, bool pending) builder;
  @override
  State<_ArtworkImage> createState() => _ArtworkImageState();
}

class _ArtworkImageState extends State<_ArtworkImage> {
  ImageStream? _stream;
  ImageInfo? _frame;
  bool _failed = false;
  bool _resolving = false;
  late final _listener = ImageStreamListener(
    (frame, synchronous) {
      if (synchronous || _resolving) {
        _replace(frame);
      } else if (mounted) {
        setState(() => _replace(frame));
      } else {
        frame.dispose();
      }
    },
    onError: (Object _, StackTrace? _) {
      if (_resolving) {
        _failed = true;
        _replace(null);
      } else if (mounted) {
        setState(() {
          _failed = true;
          _replace(null);
        });
      }
    },
  );

  void _replace(ImageInfo? next) {
    final previous = _frame;
    _frame = next;
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  void _resolve() {
    final provider = widget.provider;
    final next = provider == null
        ? null
        : ResizeImage(
            provider,
            width: 1440,
            height: 1440,
            policy: ResizeImagePolicy.fit,
          ).resolve(createLocalImageConfiguration(context));
    if (next?.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    if (next == null) _replace(null);
    _failed = false;
    _stream = next;
    _resolving = true;
    try {
      next?.addListener(_listener);
    } finally {
      _resolving = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_ArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.provider != oldWidget.provider) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _frame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_frame, _stream != null && _frame == null && !_failed);
}
