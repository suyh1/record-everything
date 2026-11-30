import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_stats.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/books/book_widget.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late BookStore store;
  setUp(() => store = BookStore(Library(sqlite3.openInMemory())));
  tearDown(() => store.db.close());

  test(
    'week and month include whole local dates across years and leap days',
    () {
      ReadingWindow period(ReadingPeriod value, DateTime anchor) =>
          ReadingWindow.forPeriod(
            value,
            anchor,
            earliest: DateTime(2020),
            latest: DateTime(2030),
          );
      final week = period(ReadingPeriod.week, DateTime(2025, 1, 1, 22));
      expect(week.first, DateTime(2024, 12, 30));
      expect(week.last, DateTime(2025, 1, 5));
      expect(
        period(ReadingPeriod.month, DateTime(2024, 2, 5)).last,
        DateTime(2024, 2, 29),
      );
    },
  );

  test(
    'cross-midnight session conserves duration and words in each local day',
    () {
      final id = store.saveBook(
        title: '沙丘',
        category: '科幻',
        totalPages: 200,
        wordCount: 10000,
      );
      final day = DateTime(2024, 2, 29);
      final next = DateTime(2024, 3, 1);
      store.saveRecord(
        bookId: id,
        date: DateTime(2024, 2, 29, 23, 50),
        seconds: 1800,
        start: 0,
        end: 30,
      );
      final all = ReadingStatistics(store);
      final previous = all.summarize(ReadingWindow(day, day));
      final following = all.summarize(ReadingWindow(next, next));
      final both = all.summarize(ReadingWindow(day, next));
      expect(previous.seconds, 600);
      expect(previous.words, 500);
      expect(previous.slots, [0, 0, 0, 600]);
      expect(following.seconds, 1200);
      expect(following.words, 1000);
      expect(both.longestStreak, 2);
      expect(both.readingDays, 2);
      expect(both.books.keys, [id]);
      expect(both.ranking[id], 1800);
      expect(both.categories['科幻'], 1800);
      expect(all.days[next]!.single.record.id, all.days[day]!.single.record.id);
    },
  );

  test(
    'repeated reading counts effort, missing word metadata stays unknown',
    () {
      final known = store.saveBook(
        title: '已知字数',
        unit: BookUnit.percent,
        wordCount: 1000,
      );
      final unknown = store.saveBook(title: '篇幅未知');
      final day = DateTime(2025, 5, 5, 12);
      for (final hour in [9, 10]) {
        store.saveRecord(
          bookId: known,
          date: DateTime(2025, 5, 5, hour),
          seconds: 60,
          start: 5,
          end: 25,
        );
      }
      store.saveRecord(
        bookId: unknown,
        date: day,
        seconds: 45,
        start: 0,
        end: 4,
      );
      final summary = ReadingStatistics(store)
          .summarize(ReadingWindow(day, day));
      expect(summary.words, 400);
      expect(summary.missingWordRecords, 1);
      expect(summary.books.length, 2);
      expect(summary.readingDays, 1);
      expect(summary.seconds, 165);
    },
  );

  test('two completed rounds remain one finished title; deletion refreshes summaries', () {
    final book = store.saveBook(title: '重读', totalPages: 40);
    final day = DateTime(2025, 5, 5, 9);
    store.saveRecord(
      bookId: book,
      date: day,
      seconds: 120,
      start: 0,
      end: 40,
      finished: true,
    );
    store.reread(book);
    store.saveRecord(
      bookId: book,
      date: DateTime(2025, 5, 7, 10),
      seconds: 60,
      start: 0,
      end: 40,
      finished: true,
    );
    final period = ReadingWindow(day, DateTime(2025, 5, 8));
    final summary = ReadingStatistics(store).summarize(period);
    expect(summary.finishedTitles, 1);
    expect(summary.finished.length, 2);
    expect(summary.longestStreak, 1);
    store.deleteBook(book);
    expect(ReadingStatistics(store).summarize(period).seconds, 0);
  });

  test('daily and independent annual targets persist and clear explicitly', () {
    final goals = ReadingGoals(store);
    expect(goals.dailyMinutes, isNull);
    goals.save(year: 2025, dailyMinutes: 20, annualBooks: 10);
    goals.save(year: 2026, dailyMinutes: 25, annualBooks: 15);
    final reopened = ReadingGoals(store);
    expect(reopened.annualBooks(2025), 10);
    expect(reopened.annualBooks(2026), 15);
    expect(reopened.dailyMinutes, 25);
    expect(
      () => goals.save(year: 2026, dailyMinutes: 0, annualBooks: 20),
      throwsArgumentError,
    );
    expect(reopened.annualBooks(2026), 15);
    goals.save(year: 2025, dailyMinutes: null, annualBooks: null);
    expect(reopened.dailyMinutes, isNull);
    expect(reopened.annualBooks(2025), isNull);
    expect(reopened.annualBooks(2026), 15);
  });
  test('paused timer assigns only the real active spans to a day and slot', () {
    var clock = DateTime(2025, 5, 1, 23, 58);
    final timed = BookStore(store.library, clock: () => clock);
    final id = timed.saveBook(title: '时段', totalPages: 120, wordCount: 1200);
    timed.startTimer(id);
    clock = DateTime(2025, 5, 1, 23, 59);
    timed.pauseTimer();
    clock = DateTime(2025, 5, 3, 7);
    timed.resumeTimer();
    clock = DateTime(2025, 5, 3, 7, 2);
    timed.finishTimer(
      bookId: id,
      date: DateTime(2025, 5, 1),
      start: 0,
      end: 30,
    );
    final stats = ReadingStatistics(timed);
    final summary = stats.summarize(
      ReadingWindow(DateTime(2025, 5, 1), DateTime(2025, 5, 3)),
    );
    expect(summary.slots, [0, 120, 0, 60]);
    expect(summary.readingDays, 2);
    expect(summary.longestStreak, 1);
    expect(summary.words, 300);
    expect(stats.days[DateTime(2025, 5, 2)], isNull);
  });

  testWidgets('trend opens actual check-in and goal controls write to SQLite', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final id = store.saveBook(title: '时间简史', totalPages: 100);
    store.saveRecord(
      bookId: id,
      date: DateTime.now(),
      seconds: 1200,
      start: 0,
      end: 10,
      note: '今天的阅读笔记',
    );
    await tester.pumpWidget(MaterialApp(home: BookStatsPage(store: store)));
    await tester.pumpAndSettle();
    final drill = find.text('查看打卡记录');
    await tester.ensureVisible(drill);
    await tester.tap(drill);
    await tester.pumpAndSettle();
    expect(find.text('今天的阅读笔记'), findsOneWidget);
    await tester.tap(find.text('目标与回顾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置目标'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '45');
    await tester.enterText(find.byType(TextField).last, '12');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(ReadingGoals(store).dailyMinutes, 45);
    expect(ReadingGoals(store).annualBooks(DateTime.now().year), 12);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  testWidgets(
    'Android widget consumes a launcher destination and publishes a local snapshot',
    (tester) async {
      const channel = MethodChannel('record_everything/reading_widget');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var target = 'stats';
      Map<String, dynamic>? snapshot;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'consumeLaunchTarget') return target;
        if (call.method == 'updateSnapshot') {
          snapshot =
              jsonDecode(call.arguments as String) as Map<String, dynamic>;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        ReadingHomeWidget.detach();
      });
      final destinations = <bool>[];
      await ReadingHomeWidget.attach(destinations.add);
      expect(destinations, [true]);
      target = 'shelf';
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('launchTargetAvailable'),
        ),
        (_) {},
      );
      expect(destinations, [true, false]);
      final id = store.saveBook(title: '当日在读', totalPages: 100);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day, 12);
      store.saveRecord(bookId: id, date: day, seconds: 1500, start: 0, end: 25);
      ReadingGoals(store)
          .save(year: now.year, dailyMinutes: 30, annualBooks: null);
      await ReadingHomeWidget.sync(store);
      expect(snapshot!['title'], '当日在读');
      expect(snapshot!['percent'], 25);
      expect(snapshot!['goal'], 30);
      expect((snapshot!['daily'] as Map).values, [1500]);
      store.deleteBook(id);
      await ReadingHomeWidget.sync(store);
      expect(snapshot!['daily'], isEmpty);
      expect(snapshot!['title'], isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
