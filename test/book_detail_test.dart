import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_detail.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> openDetail(
  WidgetTester tester,
  BookStore store,
  int id, {
  bool checkIn = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showBookDetail(context, store, id, checkIn: checkIn),
            child: const Text('查看书籍'),
          ),
        ),
      ),
    ),
  );
  await tap(tester, find.text('查看书籍'));
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'manual reading continues from the last position and survives history edits and rereading',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final store = BookStore(Library(sqlite3.openInMemory()));
      addTearDown(store.db.close);
      final id = store.saveBook(title: '分册二', startPage: 100, totalPages: 200);
      store.saveRecord(
        bookId: id,
        date: DateTime(2024, 1, 1),
        start: 100,
        end: 130,
        seconds: 600,
      );
      await openDetail(tester, store, id);
      await tap(tester, find.text('补录阅读'));
      final start = find.byKey(const ValueKey('record-start'));
      final end = find.byKey(const ValueKey('record-end'));
      final save = find.byKey(const ValueKey('save-reading'));
      expect(tester.widget<TextField>(start).controller!.text, '130');
      await tester.enterText(end, '120');
      await tap(tester, save);
      expect(find.text('结束位置不能早于起始位置。'), findsOneWidget);
      await tester.enterText(end, '170');
      await tester.enterText(
        find.byKey(const ValueKey('record-minutes')),
        '20',
      );
      await tap(tester, save);
      expect(store.progress(id).fraction, .7);
      expect(store.progress(id).seconds, 1800);
      await tap(tester, find.byTooltip('记录选项').first);
      await tap(tester, find.text('修改记录'));
      await tester.enterText(
        start,
        '120',
      ); // overlapping pages only count once.
      await tester.enterText(end, '150');
      await tap(tester, find.text('本遍已读完'));
      await tap(tester, save);
      expect(store.progress(id).covered, 50);
      expect(store.book(id).status, BookStatus.finished);
      await tap(tester, find.text('开始重读'));
      expect(store.progress(id).current, 100);
      expect(store.rounds(id), hasLength(2));
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('撤销本次重读'));
      await tap(tester, find.text('撤销重读'));
      expect(store.rounds(id), hasLength(1));
      final completion = store.rounds(id).single.finishedAt;
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('改回在读'));
      await tap(tester, find.text('改回在读'));
      expect(store.book(id).status, BookStatus.reading);
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('恢复已读'));
      await tap(tester, find.text('恢复已读'));
      expect(store.rounds(id).single.finishedAt, completion);
      await tap(tester, find.byTooltip('记录选项').first);
      await tap(tester, find.text('删除记录'));
      await tap(tester, find.text('删除记录'));
      expect(store.progress(id).current, 130);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'direct check-in, marking without a session and correcting the completion date',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final store = BookStore(Library(sqlite3.openInMemory()));
      addTearDown(store.db.close);
      final id = store.saveBook(
        title: '待补记',
        unit: BookUnit.location,
        totalLocations: 2000,
      );
      await openDetail(tester, store, id, checkIn: true);
      expect(find.byKey(const ValueKey('record-end')), findsOneWidget);
      await tap(tester, find.text('取消'));
      await tap(tester, find.text('快速读完'));
      await tap(tester, find.text('标记读完'));
      expect(store.records(bookId: id), isEmpty);
      final before = store.rounds(id).single.finishedAt!;
      await tap(tester, find.byTooltip('遍次选项'));
      expect(find.text('改回在读'), findsNothing);
      await tap(tester, find.text('修改读完日期'));
      final target = before.day == 1 ? 1 : before.day - 1;
      await tap(tester, find.text(target.toString()).last);
      final ok = MaterialLocalizations.of(
        tester.element(find.byType(DatePickerDialog)),
      ).okButtonLabel;
      await tap(tester, find.text(ok));
      expect(store.rounds(id).single.finishedAt!.day, target);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'adjacent completed rounds merge while later rounds keep their identity',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      final store = BookStore(Library(sqlite3.openInMemory()));
      addTearDown(store.db.close);
      final id = store.saveBook(title: '三遍', totalPages: 30);
      final original = store.saveRecord(
        bookId: id,
        date: DateTime(2024, 1, 10),
        start: 0,
        end: 30,
        seconds: 600,
        finished: true,
      );
      store.reread(id);
      final second = store.saveRecord(
        bookId: id,
        date: DateTime(2024, 2, 10),
        start: 0,
        end: 30,
        seconds: 900,
        finished: true,
      );
      final third = store.reread(id);
      await openDetail(tester, store, id);
      await tap(tester, find.byType(DropdownButton<int>));
      await tap(tester, find.text('第 2 遍 · 已读完').last);
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('与上一遍合并'));
      await tap(tester, find.text('合并遍次'));
      final rounds = store.rounds(id);
      expect(rounds, hasLength(2));
      expect(rounds.first.id, third);
      final combined = store.records(roundId: rounds.last.id);
      expect(combined.map((r) => r.id), [second, original]);
      expect(store.progress(id, roundId: rounds.last.id).seconds, 1500);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'large type exposes the raw position and total without shrinking them into a ring',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      final store = BookStore(Library(sqlite3.openInMemory()));
      addTearDown(store.db.close);
      final id = store.saveBook(title: '大字', totalPages: 180);
      store.saveRecord(
        bookId: id,
        date: DateTime(2026, 2, 2, 23, 50),
        start: 20,
        end: 40,
        seconds: 1200,
      );
      await openDetail(tester, store, id);
      final position = find.text('上次位置  第 40 页');
      await tester.ensureVisible(position);
      expect(position, findsOneWidget);
      expect(find.text('终点  第 180 页'), findsOneWidget);
      expect(find.text('2 天'), findsOneWidget);
      await tap(tester, find.text('补录阅读'));
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('record-start')))
            .controller!
            .text,
        '40',
      );
      await tap(tester, find.text('取消'));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'estimating a round previews before writing and undo keeps corrected history',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final store = BookStore(Library(sqlite3.openInMemory()));
      addTearDown(store.db.close);
      final id = store.saveBook(title: '补全示例', totalPages: 100);
      final known = store.saveRecord(
        bookId: id,
        date: DateTime(2024, 1, 1),
        seconds: 600,
        start: 0,
        end: 10,
      );
      final a = store.saveRecord(
        bookId: id,
        date: DateTime(2024, 1, 2),
        seconds: 300,
        note: '第一段',
      );
      final b = store.saveRecord(
        bookId: id,
        date: DateTime(2024, 1, 3),
        seconds: 900,
        note: '第二段',
      );
      ReadingRecord row(int key) =>
          store.records(bookId: id).singleWhere((r) => r.id == key);
      await openDetail(tester, store, id);
      await tap(tester, find.byTooltip('书籍选项'));
      await tap(tester, find.text('自动补全进度'));
      final input = find.byKey(const ValueKey('estimate-final-position'));
      await tester.enterText(input, '50');
      await tap(tester, find.text('预览估算'));
      expect(find.text('10 → 20 页'), findsOneWidget);
      expect(find.text('20 → 50 页'), findsOneWidget);
      expect(row(a).start, isNull);
      expect(row(b).start, isNull);
      await tester.enterText(input, '60');
      await tester.pumpAndSettle();
      expect(find.text('确认补全'), findsNothing);
      await tap(tester, find.text('取消'));
      expect(row(a).start, isNull);
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('自动补全进度'));
      await tester.enterText(input, '50');
      await tap(tester, find.text('预览估算'));
      await tap(tester, find.text('确认补全'));
      expect(row(known).estimated, isFalse);
      expect(row(a).estimated, isTrue);
      expect(row(b).estimated, isTrue);
      expect(store.progress(id).seconds, 1800);
      final second = find.byKey(ValueKey('reading-record-$b'));
      await tester.scrollUntilVisible(
        second,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: second, matching: find.textContaining('估算区间')),
        findsOneWidget,
      );
      await tap(tester, second);
      await tester.enterText(find.byKey(const ValueKey('record-end')), '48');
      await tap(tester, find.text('保存记录'));
      expect(row(b).estimated, isFalse);
      await tap(tester, find.byTooltip('遍次选项'));
      await tap(tester, find.text('撤销本遍估算'));
      await tap(tester, find.text('确认撤销'));
      expect(row(a).start, isNull);
      expect(row(a).note, '第一段');
      expect(row(a).seconds, 300);
      expect(row(b).end, 48);
      expect(row(known).end, 10);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'paused timers survive a database reopen and finish with exact elapsed time',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 720);
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync('reading-timer-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/shelf.db';
      var now = DateTime.now();
      BookStore reopen() =>
          BookStore(Library(sqlite3.open(path)), clock: () => now);
      var store = reopen();
      final id = store.saveBook(title: '计时', unit: BookUnit.percent);
      await openDetail(tester, store, id);
      await tap(tester, find.text('开始计时'));
      now = now.add(const Duration(minutes: 2, seconds: 5));
      await tap(tester, find.text('暂停计时'));
      expect(
        store.activeTimer!.elapsed(),
        const Duration(minutes: 2, seconds: 5),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      store.db.close();
      store = reopen();
      addTearDown(store.db.close);
      now = now.add(const Duration(hours: 1));
      await openDetail(tester, store, id);
      await tap(tester, find.text('继续计时'));
      now = now.add(const Duration(seconds: 25));
      await tap(tester, find.text('结束计时'));
      await tester.enterText(find.byKey(const ValueKey('record-end')), '20');
      await tap(tester, find.text('保存记录'));
      expect(store.activeTimer, isNull);
      expect(store.records(bookId: id).single.seconds, 150);
      expect(store.progress(id).current, 20);
      await tap(tester, find.byTooltip('书籍选项'));
      await tap(tester, find.text('删除书籍'));
      await tap(tester, find.text('取消'));
      expect(store.book(id).title, '计时');
      await tap(tester, find.byTooltip('书籍选项'));
      await tap(tester, find.text('删除书籍'));
      await tap(tester, find.text('删除书籍'));
      expect(store.books(), isEmpty);
      expect(store.records(), isEmpty);
      expect(find.text('查看书籍'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
