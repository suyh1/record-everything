import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_backup.dart';
import 'package:record_everything/books/book_catalog.dart';
import 'package:record_everything/books/book_list_transfer.dart';
import 'package:record_everything/books/book_note_store.dart';
import 'package:record_everything/books/book_spreadsheet.dart';
import 'package:record_everything/books/book_stats_data.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/books/book_transfer.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

BookStore memory() {
  final db = sqlite3.openInMemory();
  addTearDown(db.close);
  return BookStore(Library(db));
}

void main() {
  test(
    'real Excel shared strings, sparse cells, rich text and Chinese headers',
    () {
      final bytes = File('test/fixtures/book_list.xlsx').readAsBytesSync();
      final rows = BookSpreadsheet.decode(bytes);
      final store = memory();
      final exchange = BookListTransfer(store);
      expect(exchange.preview(rows).rows, hasLength(2));
      expect(exchange.importRows(rows), 2);
      final dune = store.books().singleWhere((b) => b.title == '沙丘');
      expect(dune.status, BookStatus.finished);
      expect(dune.note, '沙漠，和\n"海"');
      expect(dune.tags, ['科幻', '译本']);
      expect(
        store.books().singleWhere((b) => b.title == '时间简史').status,
        BookStatus.wanted,
      );
      expect(exchange.preview(rows).duplicates, 2);
      expect(exchange.importRows(rows), 0);

      final exported = BookSpreadsheet.encode(exchange.exportRows());
      expect(exported.take(4), [80, 75, 3, 4]);
      final next = BookListTransfer(memory());
      expect(next.importRows(BookSpreadsheet.decode(exported)), 2);
      expect(
        next.exportRows().skip(1).map(jsonEncode).toSet(),
        exchange.exportRows().skip(1).map(jsonEncode).toSet(),
      );
    },
  );

  test('CSV and TSV retain multiline notes, tags and distinct editions', () {
    final store = memory();
    final exchange = BookListTransfer(store);
    store.saveBook(title: '同名', author: '王', isbn: '111');
    final rows = [
      ['书名', '作者', 'ISBN', '备注'],
      ['同名', '王', '222', '含有\t"引号"\n以及逗号,'],
      ['重复ISBN', '李', '111', ''],
      ['同名', '王', '', ''],
    ];
    for (final sep in [',', '\t']) {
      final text = BookSpreadsheet.delimited(rows, sep);
      final parsed = BookSpreadsheet.parseText('\uFEFF$text');
      expect(parsed, rows);
      final preview = exchange.preview(parsed);
      expect(preview.duplicates, 2);
      expect(preview.rows.single['ISBN'], '222');
    }
    final invalid = [
      ['书名', '总页数'],
      ['第一行', '183'],
      ['错误行', '负数'],
    ];
    expect(exchange.preview(invalid).errors.single, contains('第 3 行'));
    expect(() => exchange.importRows(invalid), throwsFormatException);
    expect(store.books(), hasLength(1));
  });

  test('backup restores attachments, rounds, notes and goals across colliding work IDs', () {
    final first = memory();
    final cover = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jIZkAAAAASUVORK5CYII=',
    );
    final id = first.saveBook(
      title: '沙丘',
      cover: cover,
      tags: ['科幻'],
      totalPages: 300,
    );
    first.saveRecord(
      bookId: id,
      date: DateTime(2025, 3, 4),
      start: 0,
      end: 300,
      seconds: 1200,
      finished: true,
    );
    first.db.execute('UPDATE book_record SET estimated=1');
    first.reread(id);
    BookNotes(first.db).save(
      BookNote(
        bookId: id,
        body: '再读的想法',
        kind: BookNoteKind.review,
        date: DateTime(2025, 3, 5),
        rating: 9,
        favorite: true,
        tags: ['重读'],
      ),
    );
    ReadingGoals(first).save(year: 2026, dailyMinutes: 30, annualBooks: 12);
    BookCatalog(first).add(BookFacet.shelf, '尚未放书的书架');
    first.db.execute(
      'INSERT INTO book_note_review_state(scope, quiz, day, payload) VALUES (?, ?, ?, ?)',
      [
        id,
        1,
        '2026-11-01',
        jsonEncode({
          'bookIds': [id, 9999],
          'cards': [BookNotes(first.db).list().single.id],
          'index': 1,
        }),
      ],
    );
    first.startTimer(id);
    first.pauseTimer();
    final file = BookBackup.export(first);
    final snapshot = BookBackup.read(file);
    expect(snapshot.noteCount, 1);
    final second = memory();
    second.library.save(Medium.screen, '保留电影', '其他分类');
    second.saveBook(title: '旧书');
    second.library.reduceMotion = true;
    snapshot.restore(second);
    final restored = second.books().single;
    expect(restored.id, isNot(id));
    expect(restored.cover, cover);
    expect(restored.tags, ['科幻']);
    expect(second.rounds(restored.id), hasLength(2));
    final restoredRecord = second.records(bookId: restored.id).single;
    expect(restoredRecord.seconds, 1200);
    expect(restoredRecord.estimated, isTrue);
    expect(BookNotes(second.db).list(bookId: restored.id).single.rating, 9);
    expect(ReadingGoals(second).annualBooks(2026), 12);
    expect(
      BookCatalog(second).names(BookFacet.shelf, second.books()),
      contains('尚未放书的书架'),
    );
    expect(second.activeTimer!.bookId, restored.id);
    final review = second.db
        .select('SELECT * FROM book_note_review_state')
        .single;
    expect(review['scope'], restored.id);
    expect(jsonDecode(review['payload'] as String)['bookIds'], [restored.id]);
    expect(second.library.reduceMotion, isTrue);
    expect(
      second.library.all().singleWhere((w) => w.medium == Medium.screen).title,
      '保留电影',
    );
    snapshot.restore(second);
    expect(second.books(), hasLength(1));
    expect(second.db.select('PRAGMA foreign_key_check'), isEmpty);

    final archive = ZipDecoder().decodeBytes(file);
    final manifest = jsonDecode(
      utf8.decode(archive.findFile('manifest.json')!.content),
    );
    for (final row in manifest['tables']['book_record']) {
      for (final key in [
        'start_fraction',
        'end_fraction',
        'reverted',
        'estimated',
      ]) {
        row.remove(key);
      }
    }
    final earlier = Archive()
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)));
    for (final item in archive.files.where(
      (f) => f.name.startsWith('covers/'),
    )) {
      earlier.addFile(item);
    }
    final compatible = BookBackup.read(
      Uint8List.fromList(ZipEncoder().encode(earlier)),
    );
    final legacy = memory();
    compatible.restore(legacy);
    expect(legacy.records().single.estimated, isFalse);
    manifest['tables']['book_record'][0]['round_id'] = 9876543;
    final broken = Archive()
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)));
    for (final member in archive.files.where(
      (f) => f.name.startsWith('covers/'),
    )) {
      broken.addFile(member);
    }
    expect(
      () => BookBackup.read(Uint8List.fromList(ZipEncoder().encode(broken))),
      throwsA(anything),
    );
    expect(second.books().single.title, '沙丘');
  });

  test('failed write rolls back the original library and groups', () {
    final source = memory()..saveBook(title: '导入失败');
    final backup = BookBackup.read(BookBackup.export(source));
    final dest = memory()..saveBook(title: '仍然存在');
    BookCatalog(dest).add(BookFacet.shelf, '我的书架');
    dest.db.execute(
      "CREATE TRIGGER simulate_write_failure BEFORE INSERT ON work WHEN NEW.title = '导入失败' BEGIN SELECT RAISE(ABORT, 'full'); END;",
    );
    expect(() => backup.restore(dest), throwsA(isA<SqliteException>()));
    expect(dest.books().single.title, '仍然存在');
    expect(
      BookCatalog(dest).names(BookFacet.shelf, dest.books()),
      contains('我的书架'),
    );
  });
  testWidgets(
    'clipboard import requires preview confirmation and exports the saved book',
    (tester) async {
      final store = memory();
      String clipboard = '书名\t作者\n局外人\t加缪';
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBookTransfer(context, store),
                child: const Text('数据'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('数据'));
      await tester.pumpAndSettle();
      final paste = find.text('从剪贴板导入书单或备份');
      await tester.scrollUntilVisible(
        paste,
        220,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(paste);
      await tester.pumpAndSettle();
      expect(find.text('预览书单'), findsOneWidget);
      expect(store.books(), isEmpty);
      await tester.tap(find.text('导入 1 本'));
      await tester.pumpAndSettle();
      expect(store.books().single.author, '加缪');
      final copy = find.text('复制书单');
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(BookSpreadsheet.parseText(clipboard)[1][0], '局外人');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
