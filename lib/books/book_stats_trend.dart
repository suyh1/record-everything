import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
    void select(int i) =>
        setState(() => selected = i.clamp(0, buckets.length - 1));
    const graphHeight = 84.0;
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
        Text(
          '${current.label} · ${metric.format(series[selected])}',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            fontFeatures: archiveTabularFigures,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            void nearest(double x) {
              if (box.maxWidth <= 0 || series.isEmpty) return;
              select((x / box.maxWidth * series.length).floor());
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
                  border: graphFocus.hasFocus
                      ? Border.all(color: archiveAccent)
                      : null,
                ),
                child: Semantics(
                  slider: true,
                  label: '${metric.label}趋势',
                  value: '${current.label}，${metric.format(series[selected])}',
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
                      nearest(d.localPosition.dx);
                    },
                    onHorizontalDragUpdate: (d) => nearest(d.localPosition.dx),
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
    final paint = Paint();
    final step = size.width / values.length;
    final bar = math.min(32.0, step * .76);
    for (var i = 0; i < values.length; i++) {
      final height = values[i] == 0
          ? 1.5
          : math.max(3.0, values[i] / peak * size.height);
      final rect = Rect.fromLTWH(
        (i + .5) * step - bar / 2,
        size.height - height,
        bar,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        paint
          ..color = i == selected
              ? archiveAccent
              : values[i] == 0
              ? archiveLine
              : archiveInk,
      );
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      values != old.values || selected != old.selected || peak != old.peak;
}
