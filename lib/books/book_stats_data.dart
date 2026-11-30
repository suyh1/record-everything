import 'dart:math' as math;

import 'book_store.dart';

DateTime readingDay(DateTime instant) {
  final local = instant.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime _nextDay(DateTime day) => DateTime(day.year, day.month, day.day + 1);

enum ReadingPeriod {
  week('周'),
  month('月'),
  year('年'),
  all('全部'),
  custom('自定义');

  const ReadingPeriod(this.label);
  final String label;
}

/// Both endpoints are local civil dates and are included.
class ReadingWindow {
  ReadingWindow(DateTime first, DateTime last)
    : first = readingDay(first),
      last = readingDay(last);

  final DateTime first;
  final DateTime last;

  bool contains(DateTime day) => !day.isBefore(first) && !day.isAfter(last);

  factory ReadingWindow.forPeriod(
    ReadingPeriod period,
    DateTime anchor, {
    required DateTime earliest,
    required DateTime latest,
    ReadingWindow? custom,
  }) {
    final date = readingDay(anchor);
    switch (period) {
      case ReadingPeriod.week:
        final start = DateTime(
          date.year,
          date.month,
          date.day - date.weekday + 1,
        );
        return ReadingWindow(
          start,
          DateTime(start.year, start.month, start.day + 6),
        );
      case ReadingPeriod.month:
        return ReadingWindow(
          DateTime(date.year, date.month),
          DateTime(date.year, date.month + 1, 0),
        );
      case ReadingPeriod.year:
        return ReadingWindow(DateTime(date.year), DateTime(date.year, 12, 31));
      case ReadingPeriod.all:
        return ReadingWindow(earliest, latest);
      case ReadingPeriod.custom:
        return custom ?? ReadingWindow(date, date);
    }
  }
}

typedef DayReading = ({
  ReadingRecord record,
  Book book,
  int seconds,
  int? words,
});
typedef FinishedReading = ({Book book, ReadingRound round, DateTime date});
typedef _Slice = ({DateTime day, int slot, int micros});

class ReadingStatistics {
  ReadingStatistics(
    BookStore store, {
    DateTime? now,
    List<Book>? books,
    List<ReadingRecord>? records,
    bool includeCompletions = true,
  }) {
    final today = readingDay(now ?? DateTime.now());
    earliest = today;
    latest = today;
    final byId = {
      for (final book in books ?? store.books(includeCovers: false))
        book.id: book,
    };
    if (includeCompletions) {
      final roundsByBook = store.allRounds();
      for (final book in byId.values) {
        for (final round in roundsByBook[book.id] ?? const <ReadingRound>[]) {
          final date = round.finishedAt;
          if (date != null) {
            final day = readingDay(date);
            completions.add((book: book, round: round, date: day));
            _include(day);
          }
        }
      }
      completions.sort((a, b) => b.date.compareTo(a.date));
    }
    for (final record in records ?? store.records()) {
      final book = byId[record.bookId];
      if (book != null) _add(book, record);
    }
  }

  late DateTime earliest;
  late DateTime latest;
  final Map<DateTime, List<DayReading>> days = {};
  final List<FinishedReading> completions = [];
  final _timeSlots = <DateTime, List<int>>{};

  static const slotNames = [
    '凌晨 0–6 时',
    '上午 6–12 时',
    '下午 12–18 时',
    '夜间 18–24 时',
  ];

  void _include(DateTime day) {
    if (day.isBefore(earliest)) earliest = day;
    if (day.isAfter(latest)) latest = day;
  }

  static int? estimateWords(Book book, ReadingRecord record) {
    final totalWords = book.wordCount;
    final fraction = record.fractionOf(book);
    if (totalWords == null ||
        totalWords <= 0 ||
        fraction == null ||
        !fraction.isFinite) {
      return null;
    }
    return (totalWords * fraction.clamp(0, 1)).round();
  }

  void _add(Book book, ReadingRecord record) {
    // Split real active spans at civil-time boundaries. Allocate the stored
    // whole seconds and estimated words by cumulative duration so rounding
    // never loses time or moves words into a timer pause.
    final slices = <_Slice>[];
    var totalMicros = 0;
    for (final span in record.spans) {
      var cursor = span.start.toLocal();
      final end = span.end.toLocal();
      while (cursor.isBefore(end)) {
        final day = readingDay(cursor);
        final slot = cursor.hour ~/ 6;
        final boundary = DateTime(day.year, day.month, day.day, (slot + 1) * 6);
        final next = boundary.isBefore(end) ? boundary : end;
        final micros = next.difference(cursor).inMicroseconds;
        if (micros <= 0) break;
        slices.add((day: day, slot: slot, micros: micros));
        totalMicros += micros;
        cursor = next;
      }
    }
    if (slices.isEmpty) {
      final date = record.date.toLocal();
      slices.add((day: readingDay(date), slot: date.hour ~/ 6, micros: 1));
      totalMicros = 1;
    }
    final words = estimateWords(book, record);
    var microsSoFar = 0;
    var secondsSoFar = 0;
    var wordsSoFar = 0;
    final daily = <DateTime, ({int seconds, int words})>{};
    for (final slice in slices) {
      microsSoFar += slice.micros;
      final nextSeconds = (record.seconds * microsSoFar / totalMicros).round();
      final nextWords = ((words ?? 0) * microsSoFar / totalMicros).round();
      final seconds = nextSeconds - secondsSoFar;
      final partWords = nextWords - wordsSoFar;
      secondsSoFar = nextSeconds;
      wordsSoFar = nextWords;
      final previous = daily[slice.day];
      daily[slice.day] = (
        seconds: (previous?.seconds ?? 0) + seconds,
        words: (previous?.words ?? 0) + partWords,
      );
      (_timeSlots[slice.day] ??= List.filled(4, 0))[slice.slot] += seconds;
    }
    for (final pair in daily.entries) {
      _include(pair.key);
      (days[pair.key] ??= []).add((
        record: record,
        book: book,
        seconds: pair.value.seconds,
        words: words == null ? null : pair.value.words,
      ));
    }
  }

  PeriodSummary summarize(ReadingWindow window) {
    final summary = PeriodSummary();
    final dates = days.keys.where(window.contains).toList()..sort();
    DateTime? previous;
    var streak = 0;
    final unknownIds = <int>{};
    for (final day in dates) {
      streak = previous != null && _nextDay(previous) == day ? streak + 1 : 1;
      summary.longestStreak = math.max(streak, summary.longestStreak);
      previous = day;
      summary.readingDays++;
      for (var i = 0; i < 4; i++) {
        summary.slots[i] += _timeSlots[day]![i];
      }
      for (final reading in days[day]!) {
        summary.seconds += reading.seconds;
        summary.words += reading.words ?? 0;
        if (reading.words == null) unknownIds.add(reading.record.id);
        summary.books[reading.book.id] = reading.book;
        summary.ranking.update(
          reading.book.id,
          (s) => s + reading.seconds,
          ifAbsent: () => reading.seconds,
        );
        final category = reading.book.category.trim().isEmpty
            ? '未分类'
            : reading.book.category.trim();
        summary.categories.update(
          category,
          (s) => s + reading.seconds,
          ifAbsent: () => reading.seconds,
        );
      }
    }
    summary.missingWordRecords = unknownIds.length;
    summary.finished.addAll(
      completions.where((item) => window.contains(item.date)),
    );
    return summary;
  }
}

class PeriodSummary {
  int seconds = 0;
  int words = 0;
  int missingWordRecords = 0;
  int readingDays = 0;
  int longestStreak = 0;
  final slots = List.filled(4, 0);
  final books = <int, Book>{};
  final ranking = <int, int>{};
  final categories = <String, int>{};
  final finished = <FinishedReading>[];
  int get finishedTitles =>
      finished.map((value) => value.book.id).toSet().length;
}

class ReadingGoals {
  ReadingGoals(this.store) {
    store.db.execute(
      'CREATE TABLE IF NOT EXISTS book_reading_goal (goal_key TEXT PRIMARY KEY, target INTEGER NOT NULL CHECK(target > 0))',
    );
  }
  final BookStore store;

  int? _get(String key) =>
      store.db.select('SELECT target FROM book_reading_goal WHERE goal_key=?', [
            key,
          ]).firstOrNull?['target']
          as int?;
  int? get dailyMinutes => _get('daily_minutes');
  int? annualBooks(int year) => _get('year_books:$year');

  void save({
    required int year,
    required int? dailyMinutes,
    required int? annualBooks,
  }) {
    if ((dailyMinutes != null && (dailyMinutes <= 0 || dailyMinutes > 1440)) ||
        (annualBooks != null && annualBooks <= 0)) {
      throw ArgumentError('目标必须为正整数，每日阅读最多 1440 分钟。');
    }
    final values = {
      'daily_minutes': dailyMinutes,
      'year_books:$year': annualBooks,
    };
    store.db.execute('SAVEPOINT update_reading_goals');
    try {
      for (final value in values.entries) {
        if (value.value == null) {
          store.db.execute('DELETE FROM book_reading_goal WHERE goal_key=?', [
            value.key,
          ]);
        } else {
          store.db.execute(
            'INSERT INTO book_reading_goal(goal_key,target) VALUES(?,?) ON CONFLICT(goal_key) DO UPDATE SET target=excluded.target',
            [value.key, value.value],
          );
        }
      }
      store.db.execute('RELEASE update_reading_goals');
    } catch (_) {
      store.db.execute('ROLLBACK TO update_reading_goals');
      store.db.execute('RELEASE update_reading_goals');
      rethrow;
    }
  }
}
