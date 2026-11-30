import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/archive_style.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/books/book_shelf.dart';
import 'package:record_everything/books/book_stats.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  testWidgets(
    'warm widget destinations preserve the active editorial draft and ignore repeated taps',
    (tester) async {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('record_everything/reading_widget');
      String? pending;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'consumeLaunchTarget') {
          final next = pending;
          pending = null;
          return next;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ArchiveApp(
          library: library,
          home: LibraryPage(library: library),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> openWidget(String target) async {
        pending = target;
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('launchTargetAvailable'),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const ValueKey('filter-game')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-work')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '尚未保存的作品');
      await openWidget('stats');
      expect(find.byType(BookStatsPage), findsOneWidget);
      await tester.tap(find.text('打卡日历'));
      await tester.pumpAndSettle();
      await openWidget('stats');
      expect(find.text('阅读日历'), findsOneWidget);
      expect(find.byType(BookStatsPage, skipOffstage: false), findsOneWidget);
      final cover = await rootBundle.load('assets/art/book.webp');
      final original = cover.buffer.asUint8List(
        cover.offsetInBytes,
        cover.lengthInBytes,
      );
      final bookId = BookStore(library)
          .saveBook(title: '我的自选封面', cover: original);
      await openWidget('shelf');
      await openWidget('shelf');
      expect(find.byType(BookShelf, skipOffstage: false), findsOneWidget);
      final shelfContext = tester.element(find.byType(BookShelf));
      final covers = shelfContext
          .getInheritedWidgetOfExactType<ArchiveBookCovers>();
      expect(covers?.lookup(bookId), original);
      expect(
        library.all().where((entry) => entry.medium == Medium.game),
        isEmpty,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('尚未保存的作品'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        library.all().singleWhere((entry) => entry.medium == Medium.game).title,
        '尚未保存的作品',
      );

      await openWidget('shelf');
      await tester.tap(find.text('阅读统计'));
      await tester.pumpAndSettle();
      await openWidget('stats');
      expect(find.byType(BookStatsPage, skipOffstage: false), findsOneWidget);
      await openWidget('shelf');
      expect(find.byType(BookShelf), findsOneWidget);
      expect(find.byType(BookStatsPage, skipOffstage: false), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
