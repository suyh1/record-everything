part of 'book_detail.dart';

class _ProgressSummary extends StatelessWidget {
  const _ProgressSummary({
    required this.book,
    required this.round,
    required this.data,
    required this.records,
    required this.excerptCount,
  });
  final Book book;
  final ReadingRound round;
  final ReadingProgress data;
  final List<ReadingRecord> records;
  final int excerptCount;

  int get daysRead {
    int dayNumber(DateTime instant) {
      final local = instant.toLocal();
      return DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).difference(DateTime.utc(1970)).inDays;
    }

    final intervals = <({int start, int end})>[];
    for (final record in records) {
      final spans = record.spans;
      if (spans.isEmpty) {
        final day = dayNumber(record.date);
        intervals.add((start: day, end: day));
      }
      for (final span in spans) {
        final last = span.end.isAfter(span.start)
            ? span.end.subtract(const Duration(microseconds: 1))
            : span.start;
        intervals.add((start: dayNumber(span.start), end: dayNumber(last)));
      }
    }
    intervals.sort((a, b) => a.start.compareTo(b.start));
    int total = 0;
    int? previousEnd;
    for (final interval in intervals) {
      final first = previousEnd == null
          ? interval.start
          : math.max(interval.start, previousEnd + 1);
      if (interval.end >= first) {
        total += interval.end - first + 1;
        previousEnd = interval.end;
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final total = book.lastPosition, base = book.firstPosition;
    final length = total == null ? null : total - base;
    double timedDistance = 0;
    int timedSeconds = 0;
    for (final item in records) {
      if (item.end != null &&
          item.start != null &&
          item.end! > item.start! &&
          item.seconds > 0) {
        timedDistance += item.end! - item.start!;
        timedSeconds += item.seconds;
      }
    }
    final rate = timedSeconds == 0 ? null : timedDistance * 3600 / timedSeconds;
    final remaining = rate == null || length == null || round.finishedAt != null
        ? null
        : math.max(0.0, length - data.covered) * 3600 / rate;
    final words = length != null && length > 0 && book.wordCount != null
        ? (data.covered / length * book.wordCount!).round()
        : null;
    final coverage = data.fraction;
    final estimated = records.any((r) => r.estimated);
    final metrics = _ReadingMetrics(
      values: [
        (
          '阅读时长',
          _duration(data.seconds).replaceAll(' 小时', '时').replaceAll(' 分钟', '分'),
        ),
        ('阅读天数', '$daysRead 天'),
        ('打卡次数', '${data.count} 次'),
        ('全书书摘', '$excerptCount 条'),
      ],
      columns: 2,
    );
    final analysis = [
      if (words != null) ('估计已读', '$words 字'),
      if (rate != null)
        (
          '平均速度',
          '${rate.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} ${_unit(book)}/时',
        ),
      if (remaining != null)
        (
          '预计剩余',
          _duration(remaining.ceil())
              .replaceAll(' 小时', '时')
              .replaceAll(' 分钟', '分'),
        ),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(14);
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: dark
            ? (highContrast
                  ? const Color(0xee16171a)
                  : Colors.black.withValues(alpha: .44))
            : archiveSurface,
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: highContrast ? .36 : .18)
              : Theme.of(context).dividerColor,
        ),
        borderRadius: radius,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    coverage == null
                        ? '阅读数据'
                        : '阅读进度  ${_num(coverage * 100)}%',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '进度说明',
                  icon: const Icon(Icons.info_outline, size: 19),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: const Text('阅读进度'),
                      content: const Text(
                        '环内是最近一次打卡的结束位置和全书终点。环上着色的部分对应已保存的区间，跳过的部分留空，重复区间只计算一次。历史中标为「估算区间」的部分按打卡时长推算。\n\n阅读速度由同时记录了区间和时长的打卡计算。预计剩余时间按尚未读过的区间和平均速度推算。',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final hasRing = total != null && length != null && length > 0;
                if (!hasRing || box.maxWidth < 270 * scale || scale > 1.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '上次位置  ${_position(book, data.current)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 20,
                        ),
                      ),
                      if (total != null)
                        Text(
                          '终点  ${_position(book, total)}',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 14),
                      metrics,
                    ],
                  );
                }
                final diameter = math.min(150.0, box.maxWidth * .38);
                final ring = Semantics(
                  label:
                      '上次位置 ${_position(book, data.current)}，终点 ${_position(book, total)}。已记录 ${_num((coverage ?? 0) * 100)}%${estimated ? '，含估算区间' : ''}。',
                  child: ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: diameter,
                      child: CustomPaint(
                        painter: _ReadingRing(
                          data.ranges,
                          base,
                          length,
                          trackColor: dark ? Colors.white24 : archiveLine,
                          activeColor: dark
                              ? const Color(0xffee7a5c)
                              : archiveAccent,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(diameter * .16),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _num(data.current),
                                  style: const TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: archiveTabularFigures,
                                  ),
                                ),
                                const SizedBox(
                                  width: 32,
                                  child: Divider(),
                                ),
                                Text(
                                  '${_num(total)} ${_unit(book)}',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      ring,
                      const SizedBox(width: 18),
                      Expanded(child: metrics),
                    ],
                  ),
                );
              },
            ),
            if (estimated)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('进度与分析含按时长估算的区间。', style: TextStyle(fontSize: 13)),
              ),
            if (analysis.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              _ReadingMetrics(values: analysis, columns: 3),
            ],
            if (round.startedAt != null || round.finishedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  [
                    if (round.startedAt != null)
                      '开始 ${_date(round.startedAt!)}',
                    if (round.finishedAt != null)
                      '读完 ${_date(round.finishedAt!)}',
                  ].join('  ·  '),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (!dark || highContrast || reduced) return card;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: card,
      ),
    );
  }
}

class _ReadingMetrics extends StatelessWidget {
  const _ReadingMetrics({required this.values, required this.columns});
  final List<(String, String)> values;
  final int columns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final minCell = MediaQuery.textScalerOf(context).scale(14) * 5;
      final availableCount = ((box.maxWidth + gap) / (minCell + gap))
          .floor()
          .clamp(1, columns);
      final width =
          (box.maxWidth - gap * (availableCount - 1)) / availableCount;
      return Wrap(
        spacing: gap,
        runSpacing: 12,
        children: [
          for (final (label, value) in values)
            SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                      fontFeatures: archiveTabularFigures,
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _ReadingRing extends CustomPainter {
  const _ReadingRing(
    this.ranges,
    this.start,
    this.length, {
    required this.trackColor,
    required this.activeColor,
  });
  final List<({double start, double end})> ranges;
  final double start, length;
  final Color trackColor, activeColor;
  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final box = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawOval(box, paint);
    paint.color = activeColor;
    for (final range in ranges) {
      final from = ((range.start - start) / length).clamp(0, 1);
      final to = ((range.end - start) / length).clamp(0, 1);
      canvas.drawArc(
        box,
        -math.pi / 2 + 2 * math.pi * from,
        2 * math.pi * (to - from),
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ReadingRing old) =>
      old.ranges != ranges ||
      old.start != start ||
      old.length != length ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}

class _TimerReadout extends StatefulWidget {
  const _TimerReadout({required this.timer});
  final ReadingTimer timer;
  @override
  State<_TimerReadout> createState() => _TimerReadoutState();
}

class _TimerReadoutState extends State<_TimerReadout> {
  Timer? tick;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(_TimerReadout old) {
    super.didUpdateWidget(old);
    if (widget.timer.running != old.timer.running) schedule();
  }

  void schedule() {
    tick?.cancel();
    if (widget.timer.running) {
      tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.timer.elapsed();
    final clock = [
      elapsed.inHours,
      elapsed.inMinutes % 60,
      elapsed.inSeconds % 60,
    ].map((v) => v.toString().padLeft(2, '0')).join(':');
    return Text(
      '${widget.timer.running ? '计时中' : '已暂停'}  $clock',
      style: const TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}
