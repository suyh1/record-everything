import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_cover.dart';
import 'package:record_everything/books/book_editor.dart';
import 'package:record_everything/books/book_lookup.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('validates ISBN checksums and excludes ordinary product barcodes', () {
    expect(isValidIsbn('978-0-441-17271-9'), isTrue);
    expect(isValidIsbn('0-8044-2957-X'), isTrue);
    expect(normalizeIsbn('ISBN-13：９７８–0–441–17271–9'), '9780441172719');
    expect(isValidIsbn('9780441172718'), isFalse);
    expect(isValidIsbn('4006381333931'), isFalse);
  });

  testWidgets(
    'local cover is downsampled and survives removing the source image',
    (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawColor(const ui.Color(0xffbc6040), ui.BlendMode.src);
        final picture = recorder.endRecording();
        final original = await picture.toImage(1800, 1200);
        final data = await original.toByteData(format: ui.ImageByteFormat.png);
        final cover = await resizeBookCover(data!.buffer.asUint8List());
        original.dispose();
        picture.dispose();
        final library = Library(sqlite3.openInMemory());
        final store = BookStore(library);
        try {
          final id = store.saveBook(title: '封面测试', cover: cover);
          final codec = await ui.instantiateImageCodec(store.book(id).cover!);
          final frame = await codec.getNextFrame();
          expect(frame.image.width, 900);
          expect(frame.image.height, 600);
          frame.image.dispose();
          codec.dispose();
        } finally {
          library.db.close();
        }
      });
    },
  );

  testWidgets(
    'manual additions preserve names, organisation and notes through edits',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(360, 680)
          : const Size(1000, 800);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = BookStore(library);
      int? id;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  id = await showBookEditor(context, store, bookId: id);
                },
                child: const Text('资料'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> field(String name, String value) async {
        final input = find.byKey(ValueKey('book-$name'));
        await tester.ensureVisible(input);
        await tester.enterText(input, value);
      }

      await tap(find.text('资料'));
      await field('title', '沙丘');
      await field('author', 'Frank Herbert');
      await field('isbn', '9780441172718');
      await tap(find.byKey(const ValueKey('save-book')));
      expect(store.books(), isEmpty);
      expect(find.text('请核对 10 位或 13 位 ISBN。'), findsOneWidget);
      await field('isbn', '978-0-441-17271-9');
      await field('shelf', '客厅');
      await field('category', '科幻');
      await field('tags', '沙漠、系列、沙漠');
      await field('note', '留给重读');
      await tap(find.byKey(const ValueKey('save-book')));
      expect(id, isNotNull);
      final first = store.book(id!);
      expect(first.tags, ['沙漠', '系列']);
      expect(first.isbn, '9780441172719');
      expect(first.category, '科幻');
      expect(first.shelf, '客厅');
      await tap(find.text('资料'));
      await field('publisher', 'Ace');
      await tap(find.byKey(const ValueKey('save-book')));
      expect(store.books(), hasLength(1));
      expect(store.book(id!).note, '留给重读');
      expect(store.book(id!).publisher, 'Ace');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );
}
