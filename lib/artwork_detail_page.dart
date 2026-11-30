import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'library.dart';

/// Keep the work's artwork fixed behind navigation and scrolling
/// content. Only the reading surface gets a paper tint.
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
    this.maxWidth = 1120,
    this.scrollKey,
  });

  final Medium medium;
  final String title, pageTitle;
  final Uint8List? cover;
  final bool mobile;
  final ImageProvider? backdrop;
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

  Widget _portrait(ImageInfo? artwork, double available) {
    final width = (available * .34).clamp(76.0, mobile ? 124.0 : 150.0);
    return Row(
      children: [
        SizedBox(
          width: width,
          height: width * 1.5,
          child: ColoredBox(
            color: medium.tint,
            child: artwork == null
                ? MediaArtwork(medium: medium)
                : RawImage(image: artwork.image, fit: BoxFit.contain),
          ),
        ),
        SizedBox(width: mobile ? 16 : 24),
        Expanded(child: _title(false)),
      ],
    );
  }

  Widget _page(ImageInfo? background, ImageInfo? portrait) {
    final immersive = background != null;
    final outer = mobile ? 16.0 : 28.0;
    final inner = immersive ? (mobile ? 14.0 : 24.0) : 0.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: archivePaper),
        if (background != null) ...[
          RawImage(
            key: const ValueKey('detail-backdrop'),
            image: background.image,
            fit: BoxFit.cover,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xb8000000),
                  Color(0x38000000),
                  Color(0x66000000),
                ],
                stops: [0, .34, 1],
              ),
            ),
          ),
        ],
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
                            child: immersive
                                ? Container(
                                    alignment: Alignment.bottomLeft,
                                    constraints: BoxConstraints(
                                      minHeight: (box.maxHeight * .28).clamp(
                                        80.0,
                                        220.0,
                                      ),
                                    ),
                                    child: _title(true),
                                  )
                                : _portrait(portrait, available),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(outer, 0, outer, 32),
                          sliver: DecoratedSliver(
                            decoration: BoxDecoration(
                              color: immersive
                                  ? archivePaper.withValues(alpha: .88)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            sliver: SliverPadding(
                              padding: EdgeInsets.all(inner),
                              sliver: SliverMainAxisGroup(
                                slivers: content(available - 2 * inner),
                              ),
                            ),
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
        builder: (remote, _) {
          final portrait = _tall(local)
              ? local
              : (_tall(remote) ? remote : null);
          final landscape = _wide(remote)
              ? remote
              : (_wide(local) ? local : null);
          final background = preferPortrait ? portrait ?? landscape : landscape;
          return _page(background, portrait ?? local ?? remote);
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
  late final _listener = ImageStreamListener(
    (frame, synchronous) {
      if (synchronous) {
        _replace(frame);
      } else {
        setState(() => _replace(frame));
      }
    },
    onError: (Object _, StackTrace? _) {
      setState(() {
        _failed = true;
        _replace(null);
      });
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
    _replace(null);
    _failed = false;
    _stream = next;
    next?.addListener(_listener);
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
