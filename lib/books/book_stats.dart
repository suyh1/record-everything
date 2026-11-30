import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../archive_motion.dart';
import '../archive_style.dart';
import 'book_stats_data.dart';
import 'book_stats_trend.dart';
import 'book_store.dart';

export 'book_stats_data.dart';

const bookStatsRouteName = '/books/statistics';

Future<void> showBookStats(BuildContext context, BookStore store) =>
    Navigator.of(context).push<void>(
      archiveRoute<void>(
        context,
        (_) => BookStatsPage(store: store),
        settings: const RouteSettings(name: bookStatsRouteName),
      ),
    );

enum _View {
  overview('统计总览', Icons.stacked_bar_chart),
  calendar('打卡日历', Icons.calendar_month_outlined),
  goals('目标与回顾', Icons.flag_outlined);

  const _View(this.label, this.icon);
  final String label;
  final IconData icon;
}

String _date(DateTime date) => '${date.year}/${date.month}/${date.day}';
String _clock(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
String _duration(int seconds) {
  if (seconds < 60 && seconds > 0) return '$seconds 秒';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes 分钟';
  final hours = minutes ~/ 60;
  return minutes % 60 == 0 ? '$hours 小时' : '$hours 小时 ${minutes % 60} 分';
}

class BookStatsPage extends StatefulWidget {
  const BookStatsPage({super.key, required this.store});
  final BookStore store;

  @override
  State<BookStatsPage> createState() => _BookStatsPageState();
}

class _BookStatsPageState extends State<BookStatsPage> {
  late final stats = ReadingStatistics(widget.store);
  late final goals = ReadingGoals(widget.store);
  late final today = readingDay(DateTime.now());
  late DateTime anchor = today, calendarDay = today;
  late int goalYear = today.year;
  ReadingPeriod period = ReadingPeriod.month;
  ReadingWindow? custom;
  _View section = _View.overview;
  bool expandBooks = false;

  ReadingWindow get window => ReadingWindow.forPeriod(
    period,
    anchor,
    earliest: stats.earliest,
    latest: stats.latest,
    custom: custom,
  );

  void _shift(int delta) {
    setState(() {
      anchor = switch (period) {
        ReadingPeriod.week => DateTime(
          anchor.year,
          anchor.month,
          anchor.day + 7 * delta,
        ),
        ReadingPeriod.month => DateTime(anchor.year, anchor.month + delta),
        ReadingPeriod.year => DateTime(anchor.year + delta),
        _ => anchor,
      };
    });
  }

  Future<void> _period(ReadingPeriod value) async {
    if (value == ReadingPeriod.custom) {
      final selected = await showDateRangePicker(
        context: context,
        firstDate: DateTime(math.min(stats.earliest.year, 1900)),
        lastDate: DateTime(math.max(stats.latest.year, today.year) + 1, 12, 31),
        initialDateRange: custom == null
            ? null
            : DateTimeRange(start: custom!.first, end: custom!.last),
      );
      if (selected == null || !mounted) return;
      custom = ReadingWindow(selected.start, selected.end);
    }
    setState(() {
      period = value;
      anchor = today;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: calendarDay,
      firstDate: DateTime(
        math.min(1900, math.min(stats.earliest.year, calendarDay.year)),
      ),
      lastDate: DateTime(
        math.max(stats.latest.year, calendarDay.year) + 1,
        12,
        31,
      ),
    );
    if (picked != null && mounted) setState(() => calendarDay = picked);
  }

  Future<void> _editGoals() async {
    final result = await showDialog<({int? daily, int? annual})>(
      context: context,
      builder: (_) => _GoalEditor(
        year: goalYear,
        daily: goals.dailyMinutes,
        annual: goals.annualBooks(goalYear),
      ),
    );
    if (result == null || !mounted) return;
    try {
      goals.save(
        year: goalYear,
        dailyMinutes: result.daily,
        annualBooks: result.annual,
      );
      setState(() {});
    } on Object {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('目标保存失败，请重试。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final desktop =
        platform != TargetPlatform.android &&
        platform != TargetPlatform.iOS &&
        platform != TargetPlatform.fuchsia;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: archivePaper,
        title: const Text('阅读统计'),
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final rail = desktop && box.maxWidth >= 760;
            final body = ListView(
              key: PageStorageKey(section),
              padding: EdgeInsets.fromLTRB(
                rail ? 32 : 18,
                16,
                rail ? 32 : 18,
                40,
              ),
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: switch (section) {
                      _View.overview => _overview(),
                      _View.calendar => _calendar(),
                      _View.goals => _goals(),
                    },
                  ),
                ),
              ],
            );
            if (rail) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 176,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
                    ),
                    decoration: const BoxDecoration(
                      color: archiveTrack,
                      border: Border(right: BorderSide(color: archiveLine)),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          for (final tab in _View.values)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                horizontalTitleGap: 10,
                                minLeadingWidth: 22,
                                selected: section == tab,
                                selectedColor: archiveInk,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                selectedTileColor: const Color(0xffe4e2dd),
                                leading: Icon(tab.icon, size: 20),
                                title: Text(
                                  tab.label,
                                  style: TextStyle(
                                    fontWeight: section == tab
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                onTap: () => setState(() => section = tab),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: body),
                ],
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
                  child: ArchiveSegmented<_View>(
                    selected: section,
                    accentColor: archiveAccent,
                    compact: true,
                    onSelected: (tab) => setState(() => section = tab),
                    items: [
                      for (final tab in _View.values)
                        (value: tab, label: tab.label),
                    ],
                  ),
                ),
                Expanded(child: body),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _overview() {
    final chosen = window;
    final summary = stats.summarize(chosen);
    final ordered = summary.ranking.entries.toList()
      ..sort((a, b) {
        final byTime = b.value.compareTo(a.value);
        return byTime != 0
            ? byTime
            : summary.books[a.key]!.title.compareTo(
                summary.books[b.key]!.title,
              );
      });
    final categories = summary.categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final rangeLabel = switch (period) {
      ReadingPeriod.week ||
      ReadingPeriod.custom ||
      ReadingPeriod.all => '${_date(chosen.first)} – ${_date(chosen.last)}',
      ReadingPeriod.month => '${anchor.year} 年 ${anchor.month} 月',
      ReadingPeriod.year => '${anchor.year} 年',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ArchiveSegmented<ReadingPeriod>(
              selected: period,
              accentColor: archiveInk,
              compact: true,
              onSelected: _period,
              items: [
                for (final value in ReadingPeriod.values)
                  (value: value, label: value.label),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                rangeLabel,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFeatures: archiveTabularFigures,
                ),
              ),
            ),
            if (period != ReadingPeriod.all &&
                period != ReadingPeriod.custom) ...[
              IconButton(
                tooltip: '上一周期',
                onPressed: () => _shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: '下一周期',
                onPressed: chosen.last.isBefore(stats.latest)
                    ? () => _shift(1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ],
        ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: archiveInk,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('阅读时长', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 5),
              Text(
                _duration(summary.seconds),
                style: const TextStyle(
                  fontSize: 35,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontFeatures: archiveTabularFigures,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 22,
                runSpacing: 8,
                children: [
                  for (final label in [
                    '${summary.readingDays} 天有记录',
                    '${summary.books.length} 本读过',
                    '${summary.finishedTitles} 本读完',
                    '${summary.words} 字估算',
                  ])
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontFeatures: archiveTabularFigures,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (summary.missingWordRecords > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${summary.missingWordRecords} 条记录缺少总字数、篇幅或起止位置，未计入字数。',
              style: const TextStyle(color: archiveMuted),
            ),
          ),
        const SizedBox(height: 14),
        _Panel(
          title: '阅读趋势',
          children: [
            ReadingTrend(
              stats: stats,
              window: chosen,
              onDay: (day) => setState(() {
                calendarDay = day;
                section = _View.calendar;
              }),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _contentPair(
          _Panel(
            title: '阅读时段',
            children: [
              for (var i = 0; i < summary.slots.length; i++)
                _bar(
                  ReadingStatistics.slotNames[i],
                  summary.slots[i],
                  summary.seconds,
                ),
            ],
          ),
          _Panel(
            title: '阅读分类',
            children: [
              if (categories.isEmpty) const Text('当前周期还没有阅读记录。'),
              for (final category in categories)
                _bar(category.key, category.value, summary.seconds),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Panel(
          title: '书籍时长排行',
          children: [
            if (ordered.isEmpty) const Text('保存阅读记录后，这里会列出读过的书。'),
            for (final item in ordered.take(expandBooks ? ordered.length : 5))
              _bar(summary.books[item.key]!.title, item.value, summary.seconds),
            if (ordered.length > 5)
              TextButton(
                onPressed: () => setState(() => expandBooks = !expandBooks),
                child: Text(expandBooks ? '收起' : '查看全部 ${ordered.length} 本'),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _Panel(
          title: '周期回顾',
          children: [
            Text('最长连续阅读 ${summary.longestStreak} 天'),
            const SizedBox(height: 6),
            Text(
              '读完 ${summary.finishedTitles} 本，共 ${summary.finished.length} 遍',
            ),
            for (final item in summary.finished) _completion(item),
          ],
        ),
      ],
    );
  }

  Widget _completion(FinishedReading item) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: const Icon(Icons.task_alt, color: archiveAccent),
    title: Text(item.book.title),
    subtitle: Text('${_date(item.date)} · 第 ${item.round.number} 遍'),
  );

  Widget _contentPair(Widget a, Widget b) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= 640 &&
          MediaQuery.textScalerOf(context).scale(16) <= 21) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: 14),
            Expanded(child: b),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [a, const SizedBox(height: 14), b],
      );
    },
  );

  Widget _bar(String name, int value, int total) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(name),
            Text(
              _duration(value),
              style: const TextStyle(
                color: archiveMuted,
                fontFeatures: archiveTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          minHeight: 3,
          borderRadius: BorderRadius.circular(5),
          value: total > 0 ? value / total : 0,
          color: archiveAccent,
          backgroundColor: archiveLine,
        ),
      ],
    ),
  );

  Widget _calendar() {
    final month = DateTime(calendarDay.year, calendarDay.month);
    final firstWeekday = month.weekday - 1;
    final length = DateTime(month.year, month.month + 1, 0).day;
    final records = stats.days[calendarDay] ?? [];
    final finished = stats.completions
        .where((c) => c.date == calendarDay)
        .toList();
    final monthSummary = stats.summarize(
      ReadingWindow(month, DateTime(month.year, month.month + 1, 0)),
    );
    void moveMonth(int offset) => setState(
      () => calendarDay = DateTime(month.year, month.month + offset),
    );
    final calendar = _Panel(
      title: '阅读日历',
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => moveMonth(-1),
              tooltip: '上个月',
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: _pickDate,
                child: Text(
                  '${month.year} 年 ${month.month} 月',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            IconButton(
              onPressed:
                  month.isBefore(
                    DateTime(stats.latest.year, stats.latest.month),
                  )
                  ? () => moveMonth(1)
                  : null,
              tooltip: '下个月',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final d in ['一', '二', '三', '四', '五', '六', '日'])
              Expanded(
                child: Center(
                  child: Text(d, style: const TextStyle(color: archiveMuted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var week = 0; week < ((firstWeekday + length) / 7).ceil(); week++)
          Row(
            children: [
              for (var weekday = 0; weekday < 7; weekday++)
                Expanded(
                  child: _calendarCell(
                    month,
                    week * 7 + weekday - firstWeekday + 1,
                    length,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 10),
        Text(
          '本月打卡 ${monthSummary.readingDays} 天 · 最长连续 ${monthSummary.longestStreak} 天',
          style: const TextStyle(color: archiveMuted),
        ),
      ],
    );
    final details = _Panel(
      title: '${calendarDay.month} 月 ${calendarDay.day} 日 · 打卡记录',
      children: [
        if (records.isEmpty && finished.isEmpty) const Text('当天没有阅读记录。'),
        for (final row in records)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.book.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${_date(row.record.date)} ${_clock(row.record.date)} 开始 · 当天 ${_duration(row.seconds)}',
                ),
                if (row.record.start != null && row.record.end != null)
                  Text(
                    '${_position(row.record.start!)} → ${_position(row.record.end!)} ${row.book.unit.label}',
                  ),
                if (row.record.note.isNotEmpty) Text(row.record.note),
              ],
            ),
          ),
        for (final item in finished) _completion(item),
      ],
    );
    return _contentPair(calendar, details);
  }

  String _position(double pos) => pos == pos.roundToDouble()
      ? pos.toInt().toString()
      : pos.toStringAsFixed(1);

  Widget _calendarCell(DateTime month, int number, int length) {
    if (number < 1 || number > length) return const SizedBox(height: 48);
    final day = DateTime(month.year, month.month, number);
    final active = stats.days.containsKey(day);
    final selected = day == calendarDay;
    return Semantics(
      button: true,
      selected: selected,
      label: '${_date(day)}，${active ? '有阅读记录' : '无阅读记录'}',
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => calendarDay = day),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: selected ? archiveInk : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$number',
                  style: TextStyle(
                    color: selected ? Colors.white : archiveInk,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w400,
                    fontFeatures: archiveTabularFigures,
                  ),
                ),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? (selected ? Colors.white : archiveAccent)
                        : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _goals() {
    final annual = stats.summarize(
      ReadingWindow(DateTime(goalYear), DateTime(goalYear, 12, 31)),
    );
    final seconds = stats.summarize(ReadingWindow(today, today)).seconds;
    final target = goals.annualBooks(goalYear);
    final daily = goals.dailyMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('阅读目标', style: Theme.of(context).textTheme.headlineMedium),
            TextButton.icon(
              onPressed: _editGoals,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('设置目标'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _contentPair(
          _Panel(
            title: '今日阅读',
            children: [
              Text(
                '已读 ${_duration(seconds)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(daily == null ? '尚未设置每日目标' : '目标 $daily 分钟'),
              if (daily != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (seconds / (daily * 60)).clamp(0, 1),
                ),
              ],
            ],
          ),
          _Panel(
            title: '年度阅读计划',
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: '上一年',
                    onPressed: goalYear > 1970
                        ? () => setState(() => goalYear--)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(child: Text('$goalYear 年')),
                  IconButton(
                    tooltip: '下一年',
                    onPressed: goalYear < today.year + 1
                        ? () => setState(() => goalYear++)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Text(
                target == null
                    ? '已读完 ${annual.finishedTitles} 本 · 尚未设定目标'
                    : '已读完 ${annual.finishedTitles} / $target 本',
              ),
              if (target != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (annual.finishedTitles / target).clamp(0, 1),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: archiveSurface,
            border: Border.all(color: archiveLine),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArchiveAuroraHeader(
                title: '$goalYear 年阅读回顾',
                subtitle:
                    '${annual.readingDays} 天 · ${_duration(annual.seconds)} · 最长连续 ${annual.longestStreak} 天',
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (annual.finished.isEmpty)
                      const Text(
                        '这一年还没有读完的书。',
                        style: TextStyle(color: archiveMuted),
                      ),
                    for (final item in annual.finished) _completion(item),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: archiveLine),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: archiveInk,
          ),
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({required this.year, this.daily, this.annual});
  final int year;
  final int? daily, annual;
  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late final daily = TextEditingController(text: widget.daily?.toString());
  late final annual = TextEditingController(text: widget.annual?.toString());
  String? error;
  @override
  void dispose() {
    daily.dispose();
    annual.dispose();
    super.dispose();
  }

  void save() {
    final d = daily.text.trim(), a = annual.text.trim();
    final minutes = int.tryParse(d), books = int.tryParse(a);
    if ((d.isNotEmpty && (minutes == null || minutes < 1 || minutes > 1440)) ||
        (a.isNotEmpty && (books == null || books < 1))) {
      setState(() => error = '每日目标为 1–1440 分钟，年度目标为正整数。');
      return;
    }
    Navigator.pop(context, (daily: minutes, annual: books));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('设置阅读目标'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: daily,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '每日阅读（分钟）'),
        ),
        TextField(
          controller: annual,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: '${widget.year} 年读完（本）'),
        ),
        const SizedBox(height: 8),
        const Text('留空可清除对应目标。'),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}
