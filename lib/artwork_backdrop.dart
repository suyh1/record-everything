import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'library.dart';

/// Tint the fixed backdrop using the frame already decoded for display.
class ArtworkBackdrop extends StatefulWidget {
  const ArtworkBackdrop({
    super.key,
    required this.image,
    required this.medium,
    required this.loading,
  });
  final ui.Image? image;
  final Medium medium;
  final bool loading;

  @override
  State<ArtworkBackdrop> createState() => _ArtworkBackdropState();
}

class _ArtworkBackdropState extends State<ArtworkBackdrop> {
  Color _shade = Colors.black;

  @override
  void initState() {
    super.initState();
    _sample();
  }

  @override
  void didUpdateWidget(ArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _sample();
  }

  Future<void> _sample() async {
    _shade = Colors.black;
    final image = widget.image;
    if (image == null) return;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      const Rect.fromLTWH(0, 0, 1, 1),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    try {
      final pixel = await picture.toImage(1, 1);
      try {
        final rgb = await pixel.toByteData();
        if (rgb == null || !mounted || image != widget.image) return;
        final color = Color.fromARGB(
          255,
          rgb.getUint8(0),
          rgb.getUint8(1),
          rgb.getUint8(2),
        );
        setState(() => _shade = Color.lerp(Colors.black, color, .22)!);
      } finally {
        pixel.dispose();
      }
    } on Exception {
      // Some renderers cannot read pixels back. Keep the neutral scrim.
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedOpacity(
            opacity: widget.image != null || !widget.loading ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: widget.image == null
                ? (widget.loading
                      ? const SizedBox.expand()
                      : MediaArtwork(medium: widget.medium))
                : RawImage(
                    key: const ValueKey('detail-backdrop'),
                    image: widget.image,
                    fit: BoxFit.cover,
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .18, .42, 1],
                colors: [
                  _shade.withValues(alpha: highContrast ? .90 : .70),
                  _shade.withValues(alpha: highContrast ? .76 : .34),
                  _shade.withValues(alpha: highContrast ? .86 : .64),
                  _shade.withValues(alpha: highContrast ? .94 : .78),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
