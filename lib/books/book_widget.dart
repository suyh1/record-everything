import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'book_stats_data.dart';
import 'book_store.dart';

/// Native launchers can render the saved snapshot while Flutter is stopped.
class ReadingHomeWidget {
  static const _channel = MethodChannel('record_everything/reading_widget');
  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> attach(void Function(bool statistics) onOpen) async {
    if (!_supported) return;
    Future<void> consume() async {
      final target = await _channel.invokeMethod<String>('consumeLaunchTarget');
      if (target == 'stats' || target == 'shelf') onOpen(target == 'stats');
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'launchTargetAvailable') await consume();
    });
    try {
      await consume();
    } on MissingPluginException {
      // Widget tests and third-party embedders can omit the Android channel.
    }
  }

  static void detach() {
    if (_supported) _channel.setMethodCallHandler(null);
  }

  static Future<void> sync(BookStore store) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>(
        'updateSnapshot',
        jsonEncode(snapshot(store)),
      );
    } on MissingPluginException {
      // A missing host integration must not interrupt a saved reading record.
    } on PlatformException catch (error) {
      debugPrint('Reading widget refresh failed: ${error.code}');
    }
  }

  @visibleForTesting
  static Map<String, Object?> snapshot(BookStore store, {DateTime? now}) {
    final local = readingDay(now ?? DateTime.now());
    final monthStart = DateTime(local.year, local.month);
    final firstWeekDay = DateTime(local.year, local.month, local.day - 6);
    final since = monthStart.isBefore(firstWeekDay) ? monthStart : firstWeekDay;
    final library = store.books(includeCovers: false);
    final records = store.records();
    final stats = ReadingStatistics(
      store,
      now: local,
      books: library,
      records: records,
      includeCompletions: false,
    );
    final daily = <String, int>{};
    for (final row in stats.days.entries) {
      if (row.key.isBefore(since)) continue;
      final date = row.key;
      final key =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      daily[key] = row.value.fold<int>(
        0,
        (total, part) => total + part.seconds,
      );
    }
    final allBooks = {for (final b in library) b.id: b};
    final books = {
      for (final b in library)
        if (b.status == BookStatus.reading) b.id: b,
    };
    final timer = store.activeTimer;
    final latest = records
        .map((r) => r.bookId)
        .firstWhere(books.containsKey, orElse: () => -1);
    final book =
        allBooks[timer?.bookId] ?? books[latest] ?? books.values.firstOrNull;
    final fraction = book == null ? null : store.progress(book.id).fraction;
    return {
      'daily': daily,
      'title': book?.title,
      'percent': fraction == null
          ? null
          : (fraction * 100).round().clamp(0, 100),
      'goal': ReadingGoals(store).dailyMinutes,
    };
  }
}
