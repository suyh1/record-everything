import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('reopening the database preserves edits and media types', () {
    final dir = Directory.systemTemp.createTempSync('archive-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/library.sqlite3';
    final first = Library(sqlite3.open(path));
    for (final medium in Medium.values) {
      first.save(medium, medium.label, '');
    }
    final book = first.all().firstWhere((e) => e.medium == Medium.book);
    first.save(book.medium, '沙丘', '第 128 页', id: book.id);
    first.db.close();
    final reopened = Library(sqlite3.open(path));
    addTearDown(reopened.db.close);
    expect(reopened.all(), hasLength(3));
    expect(reopened.all().last, (
      id: book.id,
      medium: Medium.book,
      title: '沙丘',
      note: '第 128 页',
    ));
  });

  testWidgets('add a work, find it by category, and edit the note', (
    tester,
  ) async {
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.close);
    await tester.pumpWidget(ArchiveApp(home: LibraryPage(library: library)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加作品'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('游戏')),
    );
    await tester.enterText(find.byType(TextField).first, '星露谷物语');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书籍'));
    await tester.pumpAndSettle();
    expect(find.text('星露谷物语'), findsNothing);
    await tester.tap(find.text('游戏').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('星露谷物语'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '春季第 8 天');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('春季第 8 天'), findsOneWidget);
    expect(library.all(), hasLength(1));
  });
}
