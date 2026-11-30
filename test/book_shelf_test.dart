import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:record_everything/main.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/books/book_catalog.dart';
import 'package:record_everything/books/book_store.dart';

void main() {
  test('merging and removing categories preserves reading data, volume copies are independent', () {
    final lib = Library(sqlite3.openInMemory());
    addTearDown(lib.db.close);
    final store = BookStore(lib);
    final catalog = BookCatalog(store);
    final a = store.saveBook(
      title: '第一卷',
      tags: ['旧', '新'],
      shelf: '客厅',
      author: '作者 A',
      series: '文集',
      totalPages: 100,
    );
    final b = store.saveBook(title: '第二卷', tags: ['旧'], author: '作者A');
    store.saveRecord(
      bookId: a,
      date: DateTime(2026, 1, 1),
      start: 0,
      end: 20,
      seconds: 900,
    );
    catalog.rename(BookFacet.tags, '旧', '新');
    catalog.rename(BookFacet.author, '作者 A', '作者A');
    catalog.setMembers(BookFacet.shelf, '客厅', {a}, {a, b});
    expect(store.book(b).shelf, '客厅');
    expect(store.book(a).tags, ['新']);
    expect(store.book(a).author, '作者A');
    final volume = catalog.copyVolume(
      store.book(a),
      '第三卷',
      start: 100,
      end: 200,
    );
    expect(store.book(volume).firstPosition, 100);
    expect(store.records(bookId: volume), isEmpty);
    catalog.rename(BookFacet.shelf, '客厅', null);
    expect(store.book(a).shelf, '');
    expect(store.progress(a).covered, 20);
    expect(store.books(), hasLength(3));
  });

  testWidgets('phone and desktop remember their own cover layout', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.close);
    final store = BookStore(library);
    store.saveBook(title: '山水之间', status: BookStatus.wanted);
    final catalog = BookCatalog(store);
    await tester.pumpWidget(
      ArchiveApp(
        library: library,
        home: LibraryPage(library: library),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-book')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('列表视图'));
    await tester.pumpAndSettle();
    expect(catalog.coverView(mobile: true), isFalse);
    expect(catalog.coverView(mobile: false), isNull);
    await tester.tap(find.byKey(const ValueKey('filter-screen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-book')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('封面视图'), findsOneWidget);
    expect(find.text('山水之间'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'from the main catalogue a book opens its reading workspace and remains searchable after editing',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 950);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = BookStore(library);
      final id = store.saveBook(
        title: '沙丘',
        author: '赫伯特',
        tags: ['沙漠'],
        status: BookStatus.wanted,
      );
      store.saveBook(title: '银河帝国', author: '阿西莫夫');
      await tester.pumpWidget(
        ArchiveApp(
          library: library,
          home: LibraryPage(library: library),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('filter-book')));
      expect(find.text('阅读书架'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await tester.enterText(find.byType(TextField).first, '沙漠');
      await tester.pumpAndSettle();
      await tap(find.text('沙丘'));
      expect(find.text('书籍详情'), findsOneWidget);
      await tap(find.byTooltip('编辑书籍'));
      await tester.enterText(
        find.byKey(const ValueKey('book-title')),
        '沙丘：修订版',
      );
      await tap(find.byKey(const ValueKey('save-book')));
      await tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();
      expect(store.book(id).title, '沙丘：修订版');
      expect(find.text('沙丘：修订版'), findsOneWidget);
      await tap(find.text('阅读统计'));
      expect(find.text('打卡日历'), findsWidgets);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
