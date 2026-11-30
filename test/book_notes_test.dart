import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_note_io.dart';
import 'package:record_everything/books/book_note_documents.dart';
import 'package:record_everything/books/book_note_exchange.dart';
import 'package:record_everything/books/book_note_store.dart';
import 'package:record_everything/books/book_notes.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late BookStore books;
  late BookNotes notes;
  late int bookId;
  final day = DateTime(2026, 11, 30);
  setUp(() {
    books = BookStore(Library(sqlite3.openInMemory()));
    notes = BookNotes(books.db);
    bookId = books.saveBook(title: '沙丘');
  });
  tearDown(() => books.db.close());

  test(
    'notes, thoughts and half-star reviews can be edited, filtered and deleted',
    () {
      final id = notes.save(
        BookNote(
          bookId: bookId,
          body: ' 海的颜色 ',
          comment: '此处有转折',
          page: 34,
          chapter: '沙漠',
          date: day,
          tags: [' 主角 ', '主角', '水'],
          favorite: true,
        ),
      );
      final review = notes.save(
        BookNote(
          bookId: bookId,
          kind: BookNoteKind.review,
          body: '故事严整',
          rating: 9,
          date: day,
        ),
      );
      expect(notes.list(query: '主角 34 沙丘').single.body, '海的颜色');
      expect(notes.list(favorites: true).single.tags, ['主角', '水']);
      expect(notes.list(kind: BookNoteKind.review).single.rating, 9);
      notes.toggleFavorite(id);
      expect(notes.list(favorites: true), isEmpty);
      notes.save(
        BookNote(
          id: id,
          bookId: bookId,
          kind: BookNoteKind.thought,
          body: '修改后的想法',
          date: day,
        ),
      );
      expect(notes.list(kind: BookNoteKind.thought).single.id, id);
      notes.remove(review);
      books.library.save(Medium.game, '沙丘', '', id: bookId);
      expect(notes.list(), isEmpty);
    },
  );

  test(
    'Kindle highlights and notes retain their source, date, page and position',
    () {
      final result = parseBookNotes('''沙丘 (赫伯特)
- Your Highlight on page 34 | Location 123-124 | Added on Monday, November 30, 2026 8:10:00 AM

The first paragraph.
Second line.
==========
另一本书
- 您在位置 #200 的笔记 | 添加于 2026年11月29日星期日

自己的评论
==========
另一本书
- Your Bookmark on Location 34
==========''', NoteImportFormat.kindle);
      expect(result, hasLength(2));
      expect(result.first.page, 34);
      expect(result.first.chapter, '位置 123-124');
      expect(result.first.date, day);
      expect(result.last.kind, BookNoteKind.thought);
      expect(matchSourceBook(result.first.sourceTitle, notes.titles), bookId);
      expect(matchSourceBook('沙丘', {1: '沙丘', 2: '沙丘'}), isNull);
      expect(decodeNoteFile(Uint8List.fromList([0xff, 0xfe, 0x66, 0x4e])), '书');
      expect(
        () => decodeNoteFile(Uint8List.fromList([0xff, 0xfe, 0x66])),
        throwsFormatException,
      );
    },
  );

  test('WeChat excerpts preserve multiline thoughts, import once, and export with provenance', () {
    final parsed = parseBookNotes('''《沙丘》
赫伯特
2 个笔记

◆ 第一章

>> 第一段
第二行

◆ 2026/11/29 发表想法

当时的想法
原文：这是一段原文

-- 来自微信读书''', NoteImportFormat.wechat);
    expect(parsed, hasLength(2));
    expect(parsed.first.sourceTitle, '沙丘');
    expect(parsed.last.comment, '当时的想法');
    expect(parsed.last.date, DateTime(2026, 11, 29));
    final batch = parsed.map((i) => i.forBook(bookId, day)).toList();
    expect(notes.importNotes(batch), (added: 2, duplicate: 0));
    expect(notes.importNotes(batch), (added: 0, duplicate: 2));
    final output = exportBookNotes(notes.list(), markdown: true);
    expect(output, contains('# 《沙丘》'));
    expect(output, contains('> 第一段\n> 第二行'));
    expect(output, contains('想法：当时的想法'));
    expect(
      exportBookNotes(notes.list(), markdown: false),
      isNot(contains('> 第一段')),
    );
    expect(
      () => notes.importNotes([
        BookNote(bookId: bookId, body: '回滚', date: day),
        BookNote(bookId: 999, body: '无效外键', date: day),
      ]),
      throwsA(isA<SqliteException>()),
    );
    expect(notes.list(), hasLength(2));
  });

  test('daily review is stable for a day and obeys book, tag, date and type filters', () {
    final other = books.saveBook(title: '书二');
    for (var i = 0; i < 14; i++) {
      notes.save(
        BookNote(bookId: bookId, body: '书摘 $i', tags: ['主题'], date: day),
      );
    }
    for (final n in [
      BookNote(bookId: other, body: '另一部', tags: ['主题'], date: day),
      BookNote(bookId: bookId, body: '排除', tags: ['主题', '未读'], date: day),
      BookNote(bookId: bookId, body: '过期', tags: ['主题'], date: DateTime(2025)),
      BookNote(
        bookId: bookId,
        body: '书评',
        tags: ['主题'],
        kind: BookNoteKind.review,
        date: day,
      ),
    ]) {
      notes.save(n);
    }
    List<int?> daily() => BookNotes.daily(
      notes.list(),
      day: day,
      limit: 8,
      months: 1,
      bookIds: {bookId},
      includeTags: {'主题'},
      excludeTags: {'未读'},
    ).map((n) => n.id).toList();
    expect(daily(), hasLength(8));
    expect(daily(), daily());
    expect(daily().toSet(), hasLength(8));
    expect(daily().every((id) => id! <= 14), isTrue);
  });

  test('HTML and ENEX encode markup literally while retaining line breaks and tags', () {
    final note = BookNote(
      bookId: bookId,
      bookTitle: '书 & <名>',
      body: '第一行\n<script> & ]]>',
      comment: '我的想法',
      tags: ['人&事'],
      date: day,
    );
    final html = exportNotesHtml([note]);
    final enex = exportNotesEnex([note], now: day);
    expect(html, contains('&lt;script&gt;'));
    expect(html, contains('第一行<br/>'));
    expect(html, isNot(contains('<script>')));
    expect(enex, contains('<tag>人&amp;事</tag>'));
    expect(enex, contains('<en-note>'));
    expect(enex, contains('我的想法'));
  });

  test(
    'PDF contains selectable Chinese mappings and an embedded typeface',
    () async {
      final font = await File('assets/fonts/NotoSansSC.ttf').readAsBytes();
      final pdf = await exportNotesPdf([
        BookNote(bookId: bookId, bookTitle: '流星', body: '第一行摘录', date: day),
      ], ByteData.sublistView(font));
      final raw = latin1.decode(pdf);
      expect(raw, startsWith('%PDF-'));
      expect(raw, contains('/ToUnicode'));
      expect(raw, contains('/FontFile2'));
    },
  );

  testWidgets(
    'an unmatched book can be created as idle when confirming a note import',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showNoteImport(context, notes, books: books),
                child: const Text('导入入口'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('导入入口'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '《新的一本书》\n◆ 第一章\n>> 原文一。');
      await tester.tap(find.text('预览导入'));
      await tester.pumpAndSettle();
      expect(find.text('新建闲置书籍'), findsOneWidget);
      expect(books.books(), hasLength(1));
      await tester.tap(find.text('导入 1 条'));
      await tester.pumpAndSettle();
      final n = notes.list().single;
      expect(n.bookTitle, '新的一本书');
      expect(books.book(n.bookId).status, BookStatus.idle);
    },
  );

  testWidgets(
    'a reader reveals an excerpt only after answering the review prompt',
    (tester) async {
      notes.save(
        BookNote(
          bookId: bookId,
          body: '当你翻开下一页，另一段旅途开始。',
          date: DateTime(2020),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBookNotes(context, books, bookId: bookId),
                child: const Text('笔记入口'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('笔记入口'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('答题回顾'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始答题'));
      await tester.pumpAndSettle();
      expect(find.text('当你翻开下一页，另一段旅途开始。'), findsNothing);
      await tester.enterText(find.byType(TextField), '我的答案');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('答题回顾'));
      await tester.pumpAndSettle();
      expect(find.text('我的答案'), findsOneWidget);
      await tester.tap(find.text('查看原文'));
      await tester.pumpAndSettle();
      expect(find.text('当你翻开下一页，另一段旅途开始。'), findsOneWidget);
      await tester.tap(find.text('记住了'));
      await tester.pumpAndSettle();
      expect(find.text('本轮答题完成'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('答题回顾'));
      await tester.pumpAndSettle();
      expect(find.text('共 1 题，已记住 1 题。'), findsOneWidget);
    },
  );
}
