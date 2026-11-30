import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/books/book_note_store.dart';
import 'package:record_everything/books/book_overlay.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  testWidgets(
    'overlay excerpt reads the clipboard only when the user asks to paste',
    (tester) async {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = BookStore(library);
      final id = store.saveBook(title: '局外人');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('record_everything/book_overlay');
      final events = [
        {'action': 'excerpt', 'bookId': id},
      ];
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'take' && events.isNotEmpty
            ? events.removeAt(0)
            : null,
      );
      var reads = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          reads++;
          return {'text': '复制的文字'};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookOverlayHost(
              store: store,
              onChange: () {},
              child: const Text('馆藏'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 0);
      await tester.tap(find.text('粘贴并编辑'));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('复制的文字'), findsOneWidget);
      expect(BookNotes(store.db).list(bookId: id), isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Android share opens an editable draft only after the app resumes',
    (tester) async {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = BookStore(library);
      final id = store.saveBook(title: '沙丘');
      final notes = BookNotes(store.db);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('record_everything/book_overlay');
      final actions = <Map<String, dynamic>>[
        {'action': 'share', 'text': '来自阅读器的句子', 'bookId': id},
      ];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'take' && actions.isNotEmpty) {
          return actions.removeAt(0);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookOverlayHost(
              store: store,
              onChange: () {},
              child: const Text('馆藏'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(actions, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      expect(find.text('来自阅读器的句子'), findsOneWidget);
      expect(notes.list(bookId: id), isEmpty);
      final save = find.text('保存');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(notes.list(bookId: id).single.body, '来自阅读器的句子');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
