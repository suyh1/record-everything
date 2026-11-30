import 'package:flutter_test/flutter_test.dart';
import 'package:record_everything/books/book_progress_estimate.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Library library;
  late BookStore store;
  late BookProgressEstimator estimator;
  final day = DateTime(2026, 5);
  setUp(() {
    library = Library(sqlite3.openInMemory());
    store = BookStore(library);
    estimator = BookProgressEstimator(store);
  });
  tearDown(() => library.db.close());

  test('weighted percent preview is read-only and undo respects manual position corrections', () {
    final book = store.saveBook(title: '一地鸡毛', unit: BookUnit.percent);
    final round = store.rounds(book).single.id;
    final first = store.saveRecord(
      bookId: book,
      date: day,
      seconds: 37 * 60,
      note: '甲',
    );
    final secondDay = day.add(const Duration(days: 5));
    final second = store.saveRecord(
      bookId: book,
      date: secondDay,
      seconds: 2 * 60,
      note: '乙',
    );
    final plan = estimator.preview(book, roundId: round, finalPosition: 18);
    expect(plan.rows.map((r) => (r.start, r.end)), [
      (0.0, 17.08),
      (17.08, 18.0),
    ]);
    expect(store.records(bookId: book).every((r) => r.start == null), isTrue);
    expect(estimator.apply(plan), 2);
    expect(store.progress(book).seconds, 39 * 60);
    expect(store.records(bookId: book).every((r) => r.estimated), isTrue);
    store.saveRecord(
      id: first,
      bookId: book,
      date: day,
      seconds: 37 * 60,
      note: '改笔记',
      start: 0,
      end: 17.08,
    );
    store.saveRecord(
      id: second,
      bookId: book,
      date: secondDay,
      seconds: 2 * 60,
      note: '乙',
      start: 17.2,
      end: 18,
    );
    expect(estimator.undo(book, roundId: round), 1);
    final rows = store.records(roundId: round);
    expect(
      (rows.first.start, rows.first.end, rows.first.estimated),
      (17.2, 18.0, false),
    );
    expect(
      (
        rows.last.start,
        rows.last.end,
        rows.last.note,
        rows.last.date,
        rows.last.seconds,
      ),
      (null, null, '改笔记', day, 37 * 60),
    );
    expect(estimator.undo(book, roundId: round), 0);
  });

  test('actual anchors split runs; jumps, backward bounds, and no-duration notes stay intact', () {
    final book = store.saveBook(title: '段落', startPage: 10, totalPages: 100);
    final round = store.rounds(book).single.id;
    int add(int d, int seconds, [double? start, double? end]) =>
        store.saveRecord(
          bookId: book,
          date: day.add(Duration(days: d)),
          seconds: seconds,
          start: start,
          end: end,
          note: '注',
        );
    final a = add(1, 10);
    final b = add(2, 30);
    add(3, 15, 30, 45);
    add(4, 15, 60, 80);
    final backward = add(5, 20);
    add(6, 15, 40, 45);
    final unmeasured = add(7, 0);
    final tail = add(8, 30);
    final partial = estimator.preview(book, roundId: round);
    expect(partial.rows.map((r) => r.recordId), [a, b]);
    final plan = estimator.preview(book, roundId: round, finalPosition: 60);
    expect(plan.rows.map((r) => (r.recordId, r.start, r.end)), [
      (a, 10.0, 15.0),
      (b, 15.0, 30.0),
      (tail, 45.0, 60.0),
    ]);
    expect(plan.warnings.join(''), contains('倒退'));
    expect(plan.warnings.join(''), contains('没有有效时长'));
    estimator.apply(plan);
    expect(
      store
          .records(bookId: book)
          .where((r) => r.id == backward || r.id == unmeasured)
          .every((r) => r.start == null),
      isTrue,
    );
  });

  test('ambiguous order is skipped and a rounded zero-page segment is never written', () {
    final book = store.saveBook(title: '时序');
    final round = store.rounds(book).single.id;
    store.saveRecord(bookId: book, date: day, seconds: 3);
    store.saveRecord(bookId: book, date: day, seconds: 7);
    final unclear = estimator.preview(book, roundId: round, finalPosition: 30);
    expect(unclear.rows, isEmpty);
    expect(unclear.warnings.single, contains('顺序'));
    final first = store.records(bookId: book).last;
    store.saveRecord(
      id: first.id,
      bookId: book,
      date: day.subtract(const Duration(days: 1)),
      seconds: 1,
    );
    final onePage = estimator.preview(book, roundId: round, finalPosition: 1);
    expect(onePage.rows, hasLength(1));
    expect(onePage.rows.single.seconds, 7);
    expect(onePage.warnings.single, contains('不足'));
  });

  test('stale previews and a database error leave every row untouched', () {
    final book = store.saveBook(title: '原子性', totalPages: 60);
    final round = store.rounds(book).single.id;
    store.saveRecord(bookId: book, date: day, seconds: 60);
    final old = estimator.preview(book, roundId: round, finalPosition: 20);
    final lateId = store.saveRecord(
      bookId: book,
      date: day.add(const Duration(days: 1)),
      seconds: 120,
    );
    expect(() => estimator.apply(old), throwsStateError);
    final fresh = estimator.preview(book, roundId: round, finalPosition: 20);
    store.db.execute(
      "CREATE TEMP TRIGGER stop_estimate BEFORE UPDATE ON book_record WHEN NEW.id=$lateId BEGIN SELECT RAISE(ABORT, 'interrupted'); END",
    );
    expect(() => estimator.apply(fresh), throwsA(isA<SqliteException>()));
    expect(
      store.records(bookId: book).every((r) => r.start == null && !r.estimated),
      isTrue,
    );
    store.db.execute('DROP TRIGGER stop_estimate');
    store.saveBook(id: book, title: '修改上限', totalPages: 15);
    expect(() => estimator.apply(fresh), throwsStateError);
  });

  test('v1 records migrate as manual and old estimates never become inferred anchors', () {
    final book = store.saveBook(title: '迁移');
    final round = store.rounds(book).single.id;
    store.saveRecord(bookId: book, date: day, seconds: 5, start: 0, end: 2);
    library.db.execute('ALTER TABLE book_record DROP COLUMN estimated');
    library.db.userVersion = 1;
    store = BookStore(library);
    estimator = BookProgressEstimator(store);
    expect(library.db.userVersion, 2);
    expect(store.records(bookId: book).single.estimated, isFalse);
    store.saveRecord(
      bookId: book,
      date: day.add(const Duration(days: 1)),
      seconds: 30,
    );
    estimator.apply(estimator.preview(book, roundId: round, finalPosition: 9));
    store.saveRecord(
      bookId: book,
      date: day.add(const Duration(days: 2)),
      seconds: 30,
    );
    final again = estimator.preview(book, roundId: round, finalPosition: 15);
    expect(again.rows, isEmpty);
    expect(again.warnings.single, contains('旧估算'));
    expect(estimator.undo(book, roundId: round), 1);
    expect(
      estimator.preview(book, roundId: round, finalPosition: 15).rows,
      hasLength(2),
    );
  });
}
