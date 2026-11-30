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
  double _luminance = 0;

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
    final image = widget.image;
    if (image == null) {
      if (_shade != Colors.black || _luminance != 0) {
        setState(() {
          _shade = Colors.black;
          _luminance = 0;
        });
      }
      return;
    }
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
        setState(() {
          _shade = Color.lerp(Colors.black, color, .20)!;
          _luminance = color.computeLuminance();
        });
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
    final boost = (_luminance * .28).clamp(0.0, .28);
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
                  _shade.withValues(
                    alpha: highContrast ? .92 : (.74 + boost * .45).clamp(0, .92),
                  ),
                  _shade.withValues(
                    alpha: highContrast ? .82 : (.48 + boost).clamp(0, .82),
                  ),
                  _shade.withValues(
                    alpha: highContrast ? .90 : (.70 + boost * .55).clamp(0, .90),
                  ),
                  _shade.withValues(
                    alpha: highContrast ? .96 : (.84 + boost * .35).clamp(0, .95),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
