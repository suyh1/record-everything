import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Library library;
  late BookStore store;
  late DateTime now;
  final day = DateTime(2025, 4, 2, 14);

  setUp(() {
    library = Library(sqlite3.openInMemory());
    now = day;
    store = BookStore(library, clock: () => now);
  });
  tearDown(() => library.db.close());

  test(
    'adopting the old work table does not alter data or duplicate rounds',
    () {
      final old = Library(sqlite3.openInMemory());
      addTearDown(old.db.close);
      old.save(Medium.game, '同名游戏', '存档');
      old.save(Medium.book, '旧书', '原有备注');
      final id = old.all().first.id;
      final migrated = BookStore(old);
      expect(migrated.book(id).createdAt, isNull);
      expect(migrated.book(id).note, '原有备注');
      expect(migrated.book(id).title, '旧书');
      expect(BookStore(old).rounds(id), hasLength(1));
      expect(migrated.books(), hasLength(1));
      old.save(Medium.book, '后来新增', '');
      expect(migrated.books(), hasLength(2));
      migrated.deleteBook(id);
      expect(old.all().last.medium, Medium.game);
      expect(old.all().last.note, '存档');
      expect(old.db.select('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test('metadata, image bytes and tags round trip together', () {
    final id = store.saveBook(
      title: ' 春秋 ',
      author: ' 作者 ',
      isbn: '123',
      publisher: '出版社',
      wordCount: 8000,
      totalPages: 110,
      totalLocations: 220,
      unit: BookUnit.pages,
      series: '套装',
      startPage: 10,
      note: '手记',
      status: BookStatus.wanted,
      shelf: '东架',
      category: '历史',
      source: '图书馆',
      tags: [' 文学', '历史', '文学', ''],
      cover: Uint8List.fromList([1, 2, 3]),
    );
    final b = store.book(id);
    expect(
      [
        b.title,
        b.author,
        b.isbn,
        b.publisher,
        b.note,
        b.series,
        b.shelf,
        b.source,
        b.category,
      ],
      ['春秋', '作者', '123', '出版社', '手记', '套装', '东架', '图书馆', '历史'],
    );
    expect(b.tags, ['文学', '历史']);
    expect(b.cover, [1, 2, 3]);
    expect(b.status, BookStatus.wanted);
    expect(b.createdAt, day);
    expect(store.progress(id).current, 10);
    expect(store.progress(id).fraction, 0);
    store.setStatus(
      id,
      BookStatus.finished,
      date: day.subtract(const Duration(days: 1)),
    );
    expect(
      store.rounds(id).single.finishedAt,
      day.subtract(const Duration(days: 1)),
    );
  });

  test(
    'backdating and editing use the real timeline and non-overlapping ranges',
    () {
      final id = store.saveBook(title: '手册', totalPages: 110, startPage: 10);
      int mark(int d, double start, double end, {bool finish = false}) =>
          store.saveRecord(
            bookId: id,
            date: day.add(Duration(days: d)),
            seconds: 300,
            start: start,
            end: end,
            finished: finish,
          );
      final first = mark(0, 30, 60);
      final last = mark(3, 70, 80, finish: true);
      final middle = mark(1, 40, 60);
      expect(store.progress(id).covered, 40);
      expect(store.progress(id).fraction, .4);
      expect(store.progress(id).current, 80);
      expect(store.progress(id).seconds, 900);
      expect(store.rounds(id).single.startedAt, day);
      expect(store.book(id).status, BookStatus.finished);
      store.saveRecord(
        id: middle,
        bookId: id,
        date: day.add(const Duration(days: 1)),
        seconds: 240,
        start: 50,
        end: 75,
      );
      expect(store.progress(id).covered, 50);
      store.deleteRecord(first);
      expect(
        store.rounds(id).single.startedAt,
        day.add(const Duration(days: 1)),
      );
      store.deleteRecord(last);
      expect(store.progress(id).current, 75);
      expect(store.progress(id).seconds, 240);
      expect(store.book(id).status, BookStatus.reading);
    },
  );

  test(
    'temporary rereads and merging preserve completed history and durations',
    () {
      final id = store.saveBook(title: '重读');
      final first = store.rounds(id).single.id;
      store.saveRecord(
        bookId: id,
        date: day,
        seconds: 100,
        start: 0,
        end: 30,
        finished: true,
      );
      store.reread(id);
      store.undoReread(id);
      expect(store.rounds(id).single.id, first);
      expect(store.book(id).status, BookStatus.finished);
      final second = store.reread(id);
      expect(store.progress(id).current, 0);
      final mark = store.saveRecord(
        bookId: id,
        date: day.add(const Duration(days: 2)),
        seconds: 240,
        start: 10,
        end: 40,
        finished: true,
      );
      expect(store.records(roundId: second).single.id, mark);
      expect(store.rounds(id), hasLength(2));
      store.mergeLatestRounds(id);
      expect(store.rounds(id).single.id, first);
      expect(store.progress(id).seconds, 340);
      expect(store.progress(id).covered, 40);
      expect(store.progress(id).fraction, isNull);
      expect(store.book(id).status, BookStatus.finished);
    },
  );

  test('unit conversion keeps relative progress and refuses ambiguous edits atomically', () {
    final b = store.saveBook(title: '套装', totalPages: 110, startPage: 10);
    store.saveRecord(bookId: b, date: day, seconds: 15, start: 20, end: 60);
    store.saveBook(
      id: b,
      title: '百分比',
      unit: BookUnit.percent,
      totalPages: 110,
      startPage: 10,
    );
    expect(store.records(bookId: b).single.start, 10);
    expect(store.records(bookId: b).single.end, 50);
    expect(store.progress(b).fraction, .4);
    expect(
      () => store.saveBook(id: b, title: '错误改名', unit: BookUnit.location),
      throwsFormatException,
    );
    expect(store.book(b).title, '百分比');
    store.saveBook(
      id: b,
      title: '位置',
      unit: BookUnit.location,
      totalLocations: 500,
    );
    expect(store.records(bookId: b).single.end, 250);
    expect(
      () => store.saveBook(
        id: b,
        title: '压缩',
        unit: BookUnit.location,
        totalLocations: 101,
      ),
      throwsFormatException,
    );
    expect(store.book(b).totalLocations, 500);
    expect(
      () => store.saveRecord(
        bookId: b,
        date: day,
        seconds: 30,
        start: 1,
        end: 3.5,
      ),
      throwsFormatException,
    );
  });

  test('timer persists across reopening and excludes pauses overnight', () {
    final dir = Directory.systemTemp.createTempSync('book-timer-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    BookStore open() => BookStore(
      Library(sqlite3.open('${dir.path}/db.sqlite')),
      clock: () => now,
    );
    var disk = open();
    final id = disk.saveBook(title: '第一本'), other = disk.saveBook(title: '另一本');
    now = DateTime(2025, 4, 2, 23, 50);
    disk.startTimer(id);
    expect(() => disk.startTimer(other), throwsStateError);
    now = DateTime(2025, 4, 2, 23, 55);
    disk.pauseTimer();
    disk.db.close();
    disk = open();
    addTearDown(disk.db.close);
    now = DateTime(2025, 4, 3, 0, 15);
    expect(disk.activeTimer!.elapsed(now).inMinutes, 5);
    disk.resumeTimer();
    now = DateTime(2025, 4, 3, 0, 25);
    expect(
      () => disk.finishTimer(
        bookId: id,
        date: DateTime(2025, 4, 2),
        start: 10,
        end: 2,
      ),
      throwsFormatException,
    );
    expect(disk.activeTimer!.running, isTrue);
    expect(disk.records(), isEmpty);
    disk.finishTimer(bookId: id, date: DateTime(2025, 4, 2), start: 0, end: 35);
    expect(disk.activeTimer, isNull);
    final entry = disk.records().single;
    expect(entry.seconds, 900);
    expect(entry.spans.map((s) => s.end.difference(s.start).inMinutes), [
      5,
      10,
    ]);
    expect(entry.spans.last.start, DateTime(2025, 4, 3, 0, 15));
    expect(() => disk.finishTimer(bookId: id, date: day), throwsStateError);
    disk.saveRecord(
      id: entry.id,
      bookId: id,
      date: entry.date,
      start: 0,
      end: 36,
      seconds: 900,
      note: '修正页码',
    );
    expect(disk.records().single.spans.length, 2);
  });

  test('foreign keys and outer savepoints keep failed writes and deletions consistent', () {
    final id = store.saveBook(title: '保留');
    store.startTimer(id);
    store.db.execute("""
      CREATE TRIGGER injected_error BEFORE DELETE ON book_timer
      BEGIN SELECT RAISE(ABORT,'temporary failure'); END;
    """);
    now = now.add(const Duration(seconds: 20));
    expect(
      () => store.finishTimer(bookId: id, date: day),
      throwsA(isA<SqliteException>()),
    );
    expect(store.activeTimer, isNotNull);
    expect(store.records(), isEmpty);
    store.db.execute('DROP TRIGGER injected_error');
    store.db.execute('SAVEPOINT importer');
    store.saveBook(title: '也需回滚');
    store.deleteBook(id);
    store.db.execute('ROLLBACK TO importer');
    store.db.execute('RELEASE importer');
    expect(store.books().single.title, '保留');
    expect(store.activeTimer?.bookId, id);
    store.deleteBook(id);
    expect(store.activeTimer, isNull);
    expect(store.records(), isEmpty);
    expect(store.db.select('PRAGMA foreign_key_check'), isEmpty);
  });
  test('manual completion and reversible check-in completion keep distinct meanings', () {
    final manual = store.saveBook(title: '只标记', totalPages: 300);
    store.setStatus(manual, BookStatus.finished, date: day);
    expect(store.rounds(manual).first.markedOnly, true);
    expect(store.records(bookId: manual), isEmpty);
    expect(store.progress(manual).seconds, 0);
    expect(store.progress(manual).fraction, 0);
    store.reread(manual);
    store.saveRecord(
      bookId: manual,
      date: day.add(const Duration(days: 4)),
      seconds: 100,
      finished: true,
    );
    expect(() => store.mergeLatestRounds(manual), throwsStateError);
    expect(store.rounds(manual), hasLength(2));

    final id = store.saveBook(title: '打卡读完', totalPages: 40);
    final record = store.saveRecord(
      bookId: id,
      date: day,
      seconds: 120,
      start: 0,
      end: 20,
      finished: true,
    );
    final corrected = day.add(const Duration(days: 1));
    store.setRoundFinishedDate(id, store.rounds(id).first.id, corrected);
    store.setStatus(id, BookStatus.reading);
    final rolledBack = store.rounds(id).first;
    expect(rolledBack.revertedFinish, corrected);
    expect(rolledBack.finishedAt, isNull);
    expect(store.records(bookId: id).single.finished, false);
    expect(store.progress(id).covered, 20);
    store.setStatus(id, BookStatus.finished);
    expect(store.rounds(id).first.finishedAt, corrected);
    expect(store.rounds(id).first.markedOnly, false);
    expect(store.records(bookId: id).single.finished, true);
    store.deleteRecord(record);
    expect(store.progress(id).seconds, 0);
    expect(store.rounds(id).first.finishedAt, isNull);
    expect(store.book(id).status, BookStatus.reading);
  });

  test('merging historical adjacent cycles keeps check-in IDs and renumbers later rounds', () {
    final id = store.saveBook(title: '四遍');
    final completed = <int>[];
    for (var pass = 1; pass <= 4; pass++) {
      if (pass > 1) store.reread(id);
      completed.add(
        store.saveRecord(
          bookId: id,
          date: day.add(Duration(days: pass)),
          seconds: pass * 60,
          finished: true,
        ),
      );
    }
    final before = store.rounds(id).reversed.toList();
    expect(
      () => store.mergeRounds(id, before[0].id, before[2].id),
      throwsStateError,
    );
    store.mergeRounds(id, before[0].id, before[1].id);
    final after = store.rounds(id);
    expect(after.map((r) => r.number), [3, 2, 1]);
    expect(after.map((r) => r.id), [before[3].id, before[2].id, before[0].id]);
    expect(store.records(bookId: id).map((r) => r.id), completed.reversed);
    expect(store.progress(id, roundId: before[0].id).seconds, 180);
    store.reread(id);
    store.startTimer(id);
    expect(
      () => store.mergeRounds(id, after.last.id, after[1].id),
      throwsStateError,
    );
    expect(store.activeTimer?.bookId, id);
  });

  test('quantized display positions preserve the original percentage across conversions', () {
    final id = store.saveBook(title: '短册', unit: BookUnit.percent);
    final record = store.saveRecord(
      bookId: id,
      date: day,
      start: 0,
      end: 37.5,
      seconds: 60,
    );
    store.saveBook(id: id, title: '短册', totalPages: 3);
    expect(store.records(bookId: id).single.end, 1);
    expect(store.progress(id).fraction, .375);
    store.saveRecord(
      id: record,
      bookId: id,
      date: day,
      start: 0,
      end: 1,
      seconds: 90,
      note: '只改时长',
    );
    store.saveBook(id: id, title: '短册', unit: BookUnit.percent);
    expect(store.records(bookId: id).single.end, 37.5);
    expect(store.progress(id).fraction, .375);
  });
  test('metadata projections omit large cover blobs while the normal editor still receives every byte', () {
    final large = Uint8List(1024 * 1024)
      ..first = 31
      ..last = 127;
    final id = store.saveBook(
      title: '带封面的书',
      author: '阿城',
      totalPages: 125,
      cover: large,
    );
    final lightweight = store.books(includeCovers: false).single;
    expect(lightweight.cover, isNull);
    expect(
      [lightweight.id, lightweight.author, lightweight.totalPages],
      [id, '阿城', 125],
    );
    expect(store.book(id, includeCover: false).cover, isNull);
    for (final bytes in [store.book(id).cover!, store.books().single.cover!]) {
      expect(bytes.length, large.length);
      expect(bytes.first, 31);
      expect(bytes.last, 127);
    }
    expect(store.progress(id).fraction, 0);
    expect(
      store.db.select('SELECT length(cover) AS n FROM book_detail').single['n'],
      large.length,
    );
  });

  test('a timed span retains its elapsed instants through a repeated civil-clock hour', () {
    final book = store.saveBook(title: '夜读');
    now = DateTime.utc(2025, 11, 2, 5, 50);
    store.startTimer(book);
    final start = store.activeTimer!.startedAt;
    now = now.add(const Duration(minutes: 30));
    expect(store.activeTimer!.elapsed().inMinutes, 30);
    store.finishTimer(bookId: book, date: start);
    final record = store.records().single;
    expect(record.seconds, 1800);
    expect(record.spans.single.start.toUtc(), DateTime.utc(2025, 11, 2, 5, 50));
    expect(record.spans.single.end.toUtc(), DateTime.utc(2025, 11, 2, 6, 20));
  });
}
