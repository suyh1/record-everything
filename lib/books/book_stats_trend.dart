import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../archive_motion.dart';
import '../archive_style.dart';
import 'book_stats_data.dart';

enum _Metric {
  minutes('时长'),
  words('字数'),
  books('本数'),
  days('天数');

  const _Metric(this.label);
  final String label;
  int read(PeriodSummary summary) => switch (this) {
    _Metric.minutes => summary.seconds,
    _Metric.words => summary.words,
    _Metric.books => summary.books.length,
    _Metric.days => summary.readingDays,
  };
  String format(int value) => switch (this) {
    _Metric.minutes =>
      value < 60 && value > 0 ? '$value 秒' : '${value ~/ 60} 分钟',
    _Metric.words => '$value 字',
    _Metric.books => '$value 本',
    _Metric.days => '$value 天',
  };
}

typedef _Bucket = ({ReadingWindow range, String label, PeriodSummary summary});

class ReadingTrend extends StatefulWidget {
  const ReadingTrend({
    super.key,
    required this.stats,
    required this.window,
    required this.onDay,
  });
  final ReadingStatistics stats;
  final ReadingWindow window;
  final ValueChanged<DateTime> onDay;
  @override
  State<ReadingTrend> createState() => _ReadingTrendState();
}

class _ReadingTrendState extends State<ReadingTrend> {
  final graphFocus = FocusNode(debugLabel: '阅读趋势');
  _Metric metric = _Metric.minutes;
  int _lastDirection = 1;
  bool _dragging = false;
  int _announcedIndex = 0;

  @override
  void dispose() {
    graphFocus.dispose();
    super.dispose();
  }

  late List<_Bucket> buckets;
  late int selected;
  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(ReadingTrend oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.window.first != widget.window.first ||
        oldWidget.window.last != widget.window.last ||
        oldWidget.stats != widget.stats) {
      _rebuild();
    }
  }

  void _rebuild() {
    final window = widget.window;
    final span = window.last.difference(window.first).inDays;
    var cursor = window.first;
    buckets = [];
    do {
      final next = span < 32
          ? DateTime(cursor.year, cursor.month, cursor.day + 1)
          : span < 740
          ? DateTime(cursor.year, cursor.month + 1)
          : DateTime(cursor.year + 1);
      final end = DateTime(next.year, next.month, next.day - 1);
      final range = ReadingWindow(
        cursor,
        end.isAfter(window.last) ? window.last : end,
      );
      final label = span < 32
          ? '${cursor.month}/${cursor.day}'
          : span < 740
          ? '${cursor.year}/${cursor.month}'
          : '${cursor.year} 年';
      buckets.add((
        range: range,
        label: label,
        summary: widget.stats.summarize(range),
      ));
      cursor = next;
    } while (!cursor.isAfter(window.last));
    selected = buckets.lastIndexWhere(
      (bucket) => bucket.summary.readingDays > 0,
    );
    if (selected < 0) selected = 0;
    _announcedIndex = selected;
  }

  Future<void> _records() async {
    final bucket = buckets[selected];
    final dates = widget.stats.days.keys.where(bucket.range.contains).toList()
      ..sort((a, b) => b.compareTo(a));
    if (dates.isEmpty) return;
    if (dates.length == 1) {
      widget.onDay(dates.single);
      return;
    }
    final day = await showDialog<DateTime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('${bucket.label} 的阅读记录'),
        children: [
          for (final d in dates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, d),
              child: Text(
                '${d.year}/${d.month}/${d.day} · ${widget.stats.days[d]!.length} 条',
              ),
            ),
        ],
      ),
    );
    if (day != null && mounted) widget.onDay(day);
  }

  @override
  Widget build(BuildContext context) {
    final series = [for (final bucket in buckets) metric.read(bucket.summary)];
    final peak = math.max(1, series.fold<int>(0, math.max));
    final current = buckets[selected];
    final activePoints = [
      for (var i = 0; i < series.length; i++)
        if (series[i] > 0) i,
    ];
    void select(int i, {bool haptic = false, bool commitSemantics = true}) {
      final clamped = i.clamp(0, buckets.length - 1);
      if (clamped != selected) {
        _lastDirection = clamped > selected ? 1 : -1;
        if (haptic) HapticFeedback.selectionClick();
      }
      setState(() {
        selected = clamped;
        if (commitSemantics) _announcedIndex = clamped;
      });
    }

    int snapIndex(double dx, double width) {
      final raw = (dx / width * series.length).floor().clamp(
        0,
        series.length - 1,
      );
      if (activePoints.isEmpty) return raw;
      final cursorPos = dx / width * series.length - .5;
      var best = activePoints.first;
      var bestDist = (best - cursorPos).abs();
      for (final point in activePoints.skip(1)) {
        final dist = (point - cursorPos).abs();
        final tiePreferDirection =
            (dist - bestDist).abs() < 1e-6 &&
            ((_lastDirection > 0 && point > best) ||
                (_lastDirection < 0 && point < best));
        if (dist < bestDist - 1e-6 || tiePreferDirection) {
          best = point;
          bestDist = dist;
        }
      }
      return best;
    }

    final announced = buckets[_announcedIndex.clamp(0, buckets.length - 1)];
    const graphHeight = 104.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: ArchiveSegmented<_Metric>(
              selected: metric,
              accentColor: archiveInk,
              compact: true,
              onSelected: (m) => setState(() => metric = m),
              items: [
                for (final m in _Metric.values) (value: m, label: m.label),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${current.label} · ',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: archiveMuted,
                fontFeatures: archiveTabularFigures,
              ),
            ),
            Flexible(
              child: ArchiveRollingNumber(
                value: series[selected],
                format: (v) => metric.format(v.round()),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: archiveInk,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            void nearest(double x, {required bool dragging}) {
              if (box.maxWidth <= 0 || series.isEmpty) return;
              select(
                snapIndex(x, box.maxWidth),
                haptic: dragging,
                commitSemantics: !dragging,
              );
            }

            return Focus(
              focusNode: graphFocus,
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: (_, event) {
                if (event is KeyUpEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  select(selected - 1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  select(selected + 1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: graphFocus.hasFocus
                      ? Border.all(color: archiveAccent)
                      : null,
                ),
                child: Semantics(
                  slider: true,
                  label: '${metric.label}趋势',
                  value:
                      '${announced.label}，${metric.format(series[_announcedIndex.clamp(0, series.length - 1)])}',
                  increasedValue: selected + 1 < series.length
                      ? '${buckets[selected + 1].label}，${metric.format(series[selected + 1])}'
                      : null,
                  decreasedValue: selected > 0
                      ? '${buckets[selected - 1].label}，${metric.format(series[selected - 1])}'
                      : null,
                  onIncrease: selected < series.length - 1
                      ? () => select(selected + 1)
                      : null,
                  onDecrease: selected > 0 ? () => select(selected - 1) : null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) {
                      graphFocus.requestFocus();
                      nearest(d.localPosition.dx, dragging: false);
                    },
                    onHorizontalDragStart: (d) {
                      _dragging = true;
                      nearest(d.localPosition.dx, dragging: true);
                    },
                    onHorizontalDragUpdate: (d) {
                      if (d.delta.dx != 0) {
                        _lastDirection = d.delta.dx > 0 ? 1 : -1;
                      }
                      nearest(d.localPosition.dx, dragging: true);
                    },
                    onHorizontalDragEnd: (_) {
                      if (_dragging) {
                        setState(() {
                          _dragging = false;
                          _announcedIndex = selected;
                        });
                      }
                    },
                    onHorizontalDragCancel: () {
                      if (_dragging) {
                        setState(() {
                          _dragging = false;
                          _announcedIndex = selected;
                        });
                      }
                    },
                    child: SizedBox(
                      height: graphHeight,
                      child: CustomPaint(
                        painter: _TrendPainter(series, selected, peak),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                buckets.first.label,
                style: const TextStyle(color: archiveMuted),
              ),
            ),
            Text(
              buckets.last.label,
              style: const TextStyle(color: archiveMuted),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '上一个数据点',
                  onPressed: selected > 0 ? () => select(selected - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: '下一个数据点',
                  onPressed: selected < series.length - 1
                      ? () => select(selected + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            TextButton(
              onPressed: current.summary.readingDays > 0 ? _records : null,
              child: const Text('查看打卡记录'),
            ),
          ],
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values, this.selected, this.peak);
  final List<int> values;
  final int selected, peak;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    const topPad = 10.0;
    const bottomPad = 8.0;
    final usable = math.max(1.0, size.height - topPad - bottomPad);
    final baseY = size.height - bottomPad;
    final step = size.width / values.length;

    // Subtle baseline & midpoint guide.
    final guidePaint = Paint()
      ..color = archiveLine
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), guidePaint);
    canvas.drawLine(
      Offset(0, topPad + usable * .5),
      Offset(size.width, topPad + usable * .5),
      guidePaint..color = archiveLine.withValues(alpha: .45),
    );

    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          (i + .5) * step,
          values[i] == 0 ? baseY : baseY - (values[i] / peak) * usable,
        ),
    ];

    if (points.length == 1) {
      final p = points.single;
      canvas.drawLine(
        Offset(p.dx, baseY),
        p,
        Paint()
          ..color = archiveAccent
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    } else {
      final line = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i];
        final b = points[i + 1];
        final midX = (a.dx + b.dx) / 2;
        line.cubicTo(midX, a.dy, midX, b.dy, b.dx, b.dy);
      }
      final fill = Path.from(line)
        ..lineTo(points.last.dx, baseY)
        ..lineTo(points.first.dx, baseY)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              archiveAccent.withValues(alpha: .20),
              archiveAccent.withValues(alpha: .01),
            ],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = archiveInk
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Observation markers for non-zero values when readable.
    if (values.length <= 36) {
      final dotPaint = Paint()..color = archiveInk;
      for (var i = 0; i < points.length; i++) {
        if (values[i] > 0 && i != selected) {
          canvas.drawCircle(points[i], 2.5, dotPaint);
        }
      }
    }

    // Magnetic vertical cursor & highlighted active node.
    final active = points[selected.clamp(0, points.length - 1)];
    canvas.drawLine(
      Offset(active.dx, 0),
      Offset(active.dx, baseY),
      Paint()
        ..color = archiveAccent.withValues(alpha: .42)
        ..strokeWidth = 1.25,
    );
    canvas.drawCircle(
      active,
      6.5,
      Paint()..color = archiveAccent.withValues(alpha: .20),
    );
    canvas.drawCircle(active, 4.0, Paint()..color = archiveSurface);
    canvas.drawCircle(
      active,
      4.0,
      Paint()
        ..color = archiveAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      values != old.values || selected != old.selected || peak != old.peak;
}
