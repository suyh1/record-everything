import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';

/// 3D perspective tilt (±5°), subtle specular sheen, and 0.96 -> 1.02 elastic
/// press feedback. Automatically degrades cleanly when Reduce Motion is active.
class ArchiveTiltPlate extends StatefulWidget {
  const ArchiveTiltPlate({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = BorderRadius.zero,
    this.enableTilt = true,
    this.focusColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final bool enableTilt;
  final Color? focusColor;

  @override
  State<ArchiveTiltPlate> createState() => _ArchiveTiltPlateState();
}

class _ArchiveTiltPlateState extends State<ArchiveTiltPlate>
    with TickerProviderStateMixin {
  late final AnimationController _tiltX = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _tiltY = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;
  Offset _pointer = Offset.zero;

  static const _maxRadians = 5.0 * math.pi / 180.0;
  static const _tiltSpring = SpringDescription(
    mass: 1,
    stiffness: 280,
    damping: 26,
  );
  static const _pressSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 22,
  );

  @override
  void dispose() {
    _tiltX.dispose();
    _tiltY.dispose();
    _scale.dispose();
    super.dispose();
  }

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  void _updatePointer(Offset local, Size size) {
    if (!widget.enableTilt || _reduced || size.isEmpty) return;
    final nx = ((local.dx / size.width) * 2 - 1).clamp(-1.0, 1.0);
    final ny = ((local.dy / size.height) * 2 - 1).clamp(-1.0, 1.0);
    _pointer = Offset(nx, ny);
    _tiltX.value = -ny * _maxRadians;
    _tiltY.value = nx * _maxRadians;
  }

  void _springBackTilt() {
    if (_reduced) {
      _tiltX.value = 0;
      _tiltY.value = 0;
      return;
    }
    _tiltX.animateWith(
      SpringSimulation(_tiltSpring, _tiltX.value, 0, 0, snapToEnd: true),
    );
    _tiltY.animateWith(
      SpringSimulation(_tiltSpring, _tiltY.value, 0, 0, snapToEnd: true),
    );
  }

  void _animateScale(double target, {double velocity = 0}) {
    if (_reduced) {
      _scale.value = 1;
      return;
    }
    _scale.animateWith(
      SpringSimulation(
        _pressSpring,
        _scale.value,
        target,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  void _onPressDown() {
    _pressed = true;
    _animateScale(.96);
  }

  void _onPressRelease({required bool cancelled}) {
    if (!_pressed) return;
    _pressed = false;
    _animateScale(1.0, velocity: cancelled ? 0 : 1.1);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = _reduced;
    final active = _hovered || _focused;
    final interactive = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onTapDown: (_) => _onPressDown(),
        onTapUp: (_) => _onPressRelease(cancelled: false),
        onTapCancel: () {
          _onPressRelease(cancelled: true);
          _springBackTilt();
        },
        onHover: (value) {
          setState(() => _hovered = value);
          if (!value) _springBackTilt();
        },
        onFocusChange: (value) {
          setState(() => _focused = value);
          if (value && widget.enableTilt && !reduced) {
            _tiltY.animateWith(
              SpringSimulation(
                _tiltSpring,
                _tiltY.value,
                -.04,
                0,
                snapToEnd: true,
              ),
            );
          } else if (!value && !_hovered) {
            _springBackTilt();
          }
        },
        hoverColor: Colors.transparent,
        focusColor: widget.focusColor ?? archiveAccent.withValues(alpha: .12),
        borderRadius: widget.borderRadius,
        child: widget.child,
      ),
    );

    if (reduced) return interactive;

    return LayoutBuilder(
      builder: (context, constraints) {
        return MouseRegion(
          onHover: (event) =>
              _updatePointer(event.localPosition, constraints.biggest),
          child: AnimatedBuilder(
            animation: Listenable.merge([_tiltX, _tiltY, _scale]),
            child: interactive,
            builder: (context, child) {
              final rx = _tiltX.value;
              final ry = _tiltY.value;
              final sc = _scale.value.clamp(.94, 1.02);
              final intensity = math
                  .max(rx.abs(), ry.abs())
                  .clamp(0.0, _maxRadians) /
                  _maxRadians;
              final matrix = Matrix4.identity()
                ..setEntry(3, 2, .0012)
                ..rotateX(rx)
                ..rotateY(ry)
                ..scaleByDouble(sc, sc, 1, 1);
              return Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    boxShadow: [
                      if (active || intensity > .02)
                        BoxShadow(
                          color: archiveInk.withValues(
                            alpha: (.08 + .08 * intensity).clamp(0.0, .18),
                          ),
                          blurRadius: 12 + 8 * intensity,
                          offset: Offset(-ry * 40, 5 + rx * 28),
                        ),
                    ],
                  ),
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      child!,
                      if (widget.enableTilt && intensity > .04)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipRRect(
                              borderRadius: widget.borderRadius,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: Alignment(
                                      -_pointer.dx * .75,
                                      -_pointer.dy * .75,
                                    ),
                                    radius: 1.05,
                                    colors: [
                                      Colors.white.withValues(
                                        alpha: .15 * intensity,
                                      ),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Restrained luminous gradient border & soft ambient glow reserved for the
/// currently active / timed work card. Sweeps gracefully on mount/update/hover
/// without burning background frames while idle.
class ArchiveGlowFrame extends StatefulWidget {
  const ArchiveGlowFrame({
    super.key,
    required this.child,
    this.active = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.accent = const Color(0xffe88c6c),
  });

  final Widget child;
  final bool active;
  final BorderRadius borderRadius;
  final Color accent;

  @override
  State<ArchiveGlowFrame> createState() => _ArchiveGlowFrameState();
}

class _ArchiveGlowFrameState extends State<ArchiveGlowFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active && !MediaQuery.disableAnimationsOf(context)) {
        _sweep.forward(from: 0);
      }
    });
  }

  @override
  void didUpdateWidget(ArchiveGlowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        !oldWidget.active &&
        !MediaQuery.disableAnimationsOf(context)) {
      _sweep.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!widget.active) return widget.child;
    if (reduced) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: Border.all(
            color: widget.accent.withValues(alpha: .75),
            width: 1.25,
          ),
        ),
        child: widget.child,
      );
    }
    return MouseRegion(
      onEnter: (_) {
        if (!_sweep.isAnimating) _sweep.forward(from: 0);
      },
      child: AnimatedBuilder(
        animation: _sweep,
        child: widget.child,
        builder: (context, child) {
          final angle = _sweep.value * math.pi * 2;
          final pulse = math.sin(_sweep.value * math.pi);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              boxShadow: [
                BoxShadow(
                  color: widget.accent.withValues(alpha: .16 + .12 * pulse),
                  blurRadius: 18 + 8 * pulse,
                  spreadRadius: -2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: CustomPaint(
              foregroundPainter: _GlowBorderPainter(
                angle: angle,
                radius: widget.borderRadius,
                accent: widget.accent,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _GlowBorderPainter extends CustomPainter {
  const _GlowBorderPainter({
    required this.angle,
    required this.radius,
    required this.accent,
  });

  final double angle;
  final BorderRadius radius;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect).deflate(.75);
    final shader = SweepGradient(
      colors: [
        accent.withValues(alpha: .25),
        accent,
        const Color(0xfffaf0e6),
        accent.withValues(alpha: .45),
        accent.withValues(alpha: .25),
      ],
      stops: const [0, .28, .48, .72, 1],
      transform: GradientRotation(angle),
    ).createShader(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = shader;
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_GlowBorderPainter old) =>
      old.angle != angle || old.radius != radius || old.accent != accent;
}

/// Smooth rolling counter (odometer) for numeric readouts linked to charts or
/// live metrics. Falls back to instant text when Reduce Motion is enabled.
class ArchiveRollingNumber extends StatelessWidget {
  const ArchiveRollingNumber({
    super.key,
    required this.value,
    required this.format,
    this.style,
  });

  final num value;
  final String Function(num value) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final merged = (style ?? const TextStyle()).copyWith(
      fontFeatures: archiveTabularFigures,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(format(value), style: merged);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, animated, _) => Text(format(animated), style: merged),
    );
  }
}

/// Fixed-dimension warm paper skeleton placeholder that avoids layout shift.
class ArchiveSkeleton extends StatelessWidget {
  const ArchiveSkeleton({
    super.key,
    required this.width,
    required this.height,
    this.radius = 6,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: archiveTrack,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: archiveLine.withValues(alpha: .7)),
      ),
    ),
  );
}

/// Focused/hovered marquee for single-line overflowing titles; wraps or stays
/// static when Reduce Motion is enabled.
class ArchiveMarquee extends StatefulWidget {
  const ArchiveMarquee({
    super.key,
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;

  @override
  State<ArchiveMarquee> createState() => _ArchiveMarqueeState();
}

class _ArchiveMarqueeState extends State<ArchiveMarquee> {
  final _scroll = ScrollController();
  bool _active = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pan() async {
    if (!mounted ||
        !_scroll.hasClients ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final max = _scroll.position.maxScrollExtent;
    if (max <= 2) return;
    final ms = (max * 26).round().clamp(600, 4200);
    await _scroll.animateTo(
      max,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeInOut,
    );
  }

  void _reset() {
    if (!mounted || !_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.style,
      );
    }
    return MouseRegion(
      onEnter: (_) {
        _active = true;
        _pan();
      },
      onExit: (_) {
        _active = false;
        _reset();
      },
      child: Focus(
        onFocusChange: (focused) {
          if (focused) {
            _active = true;
            _pan();
          } else if (_active) {
            _active = false;
            _reset();
          }
        },
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Text(widget.text, maxLines: 1, style: widget.style),
        ),
      ),
    );
  }
}

/// Editorial Aurora cover surface for the Annual Reading Review header.
/// Keeps the palette anchored in warm archival paper, vermilion, and cobalt,
/// while body content underneath remains on solid paper for legibility.
class ArchiveAuroraHeader extends StatelessWidget {
  const ArchiveAuroraHeader({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
      child: Stack(
        children: [
          Positioned.fill(
            child: highContrast
                ? const ColoredBox(color: archiveInk)
                : CustomPaint(painter: const _AuroraPainter()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -.4,
                    fontFeatures: archiveTabularFigures,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xffeae6df),
                    fontFeatures: archiveTabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = const Color(0xff1e2026));
    void blob(Alignment center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          center: center,
          radius: radius,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
    }

    blob(const Alignment(-.75, -.6), .95, const Color(0x99263b9e));
    blob(const Alignment(.85, -.3), .90, const Color(0x99b84024));
    blob(const Alignment(.15, 1.1), .85, const Color(0x6680446f));
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) => false;
}

/// Multi-anchor (35% / 65% / 92%) warm-paper bottom sheet with damped snapping
/// and clean keyboard / Reduce Motion support.
Future<T?> showArchiveAnchoredSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext context, ScrollController controller)
  builder,
  double initialSize = .65,
  double minSize = .35,
  double maxSize = .92,
}) {
  final clampedInitial = initialSize.clamp(minSize, maxSize);
  final snaps = <double>{minSize, clampedInitial, .65, maxSize}
      .where((v) => v >= minSize && v <= maxSize)
      .toList()
    ..sort();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: .42),
    builder: (ctx) {
      final reduced = MediaQuery.disableAnimationsOf(ctx);
      final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: clampedInitial,
          minChildSize: minSize,
          maxChildSize: maxSize,
          snap: !reduced,
          snapSizes: reduced ? null : snaps,
          snapAnimationDuration: const Duration(milliseconds: 220),
          builder: (sheetContext, scrollController) => Material(
            color: archivePaper,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              side: BorderSide(color: archiveLine),
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: archiveMuted.withValues(alpha: .35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: builder(sheetContext, scrollController)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
