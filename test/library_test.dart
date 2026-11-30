import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/archive_style.dart';
import 'package:record_everything/desktop_library.dart';
import 'package:record_everything/entry_editor.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart' show ArchiveApp, LibraryPage;
import 'package:record_everything/mobile_library.dart';
import 'package:record_everything/screen/screen_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  testWidgets(
    'configure TMDB from an empty library and reopen it from the film shelf',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      final library = await openTestLibrary(
        tester,
        size: mobile ? const Size(390, 844) : const Size(1120, 760),
      );
      final store = ScreenStore(library);
      final settings = find.byKey(const ValueKey('open-settings'));
      final field = find.byType(TextField);
      await tapControl(tester, settings);
      expect(find.text('TMDB 影视资料'), findsOneWidget);
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      await tester.enterText(field, ' temporary ');
      if (mobile) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
      }
      await tapControl(tester, find.text('应用'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(store.savedToken, isEmpty);
      await tapControl(tester, find.byKey(const ValueKey('filter-screen')));
      if (mobile) {
        await tapControl(tester, settings);
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.comma);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(field).controller!.text, 'temporary');
      await tapControl(tester, find.byType(Checkbox));
      await tapControl(tester, find.text('应用'));
      expect(store.savedToken, 'temporary');
      await tapControl(tester, settings);
      await tester.enterText(field, 'discard');
      if (mobile) {
        await tapControl(tester, find.byType(BackButton));
      } else {
        await tapControl(tester, find.text('取消'));
      }
      expect(store.savedToken, 'temporary');
      await tapControl(tester, settings);
      await tester.enterText(field, '');
      await tapControl(tester, find.text('应用'));
      expect(store.savedToken, isEmpty);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'all catalogue thumbnails and detail previews stay compact',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      final library = Library(sqlite3.openInMemory());
      for (final medium in Medium.values) {
        library.save(medium, '${medium.label}样本', '');
      }
      await openTestLibrary(
        tester,
        library: library,
        size: mobile ? const Size(390, 844) : const Size(1280, 800),
      );

      void checkThumbnails() {
        final thumbnails = find.byType(CatalogThumbnail);
        expect(thumbnails, findsWidgets);
        for (final thumb in thumbnails.evaluate()) {
          final size = tester.getSize(
            find.byElementPredicate((e) => identical(e, thumb)),
          );
          expect(size.width, lessThanOrEqualTo(40));
          expect(size.height, lessThanOrEqualTo(60));
        }
      }

      checkThumbnails();
      if (mobile) {
        await tester.drag(
          find.byKey(const ValueKey('catalog-shelf')),
          const Offset(-320, 0),
        );
        await tester.pumpAndSettle();
        checkThumbnails();
      } else {
        await tapControl(tester, find.byKey(const ValueKey('view-list')));
        checkThumbnails();
      }
      for (final medium in Medium.values) {
        await tapControl(tester, find.byKey(ValueKey('filter-${medium.name}')));
        if (medium == Medium.book &&
            find.byTooltip('封面视图').evaluate().isNotEmpty) {
          await tapControl(tester, find.byTooltip('封面视图'));
        }
        final title = find.text('${medium.label}样本').last;
        await tester.ensureVisible(title);
        checkThumbnails();
        await tapControl(tester, title);
        expect(tester.getSize(find.byType(PosterPreview)), const Size(76, 114));
        await tapControl(tester, find.byType(BackButton));
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  test('an existing catalogue opens with its original IDs and notes', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    db.execute('''
      CREATE TABLE work (
        id INTEGER PRIMARY KEY, medium TEXT NOT NULL,
        title TEXT NOT NULL, note TEXT NOT NULL DEFAULT ''
      );
      INSERT INTO work VALUES (21, 'book', '沙丘', '第 128 页');
    ''');
    final library = Library(db);
    expect(library.reduceMotion, isFalse);
    expect(library.all().single, (
      id: 21,
      medium: Medium.book,
      title: '沙丘',
      note: '第 128 页',
    ));
  });

  test('reopening the database preserves edits and motion preference', () {
    final dir = Directory.systemTemp.createTempSync('archive-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/library.sqlite3';
    final first = Library(sqlite3.open(path));
    expect(first.reduceMotion, isFalse);
    first.reduceMotion = true;
    for (final medium in Medium.values) {
      first.save(medium, medium.label, '');
    }
    final book = first.all().firstWhere((e) => e.medium == Medium.book);
    first.save(book.medium, '沙丘', '第 128 页', id: book.id);
    first.db.close();
    final reopened = Library(sqlite3.open(path));
    addTearDown(reopened.db.close);
    expect(reopened.reduceMotion, isTrue);
    expect(reopened.all(), hasLength(3));
    expect(reopened.all().last, (
      id: book.id,
      medium: Medium.book,
      title: '沙丘',
      note: '第 128 页',
    ));
  });

  testWidgets(
    'create, filter and edit a work',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.iOS;
      final library = await openTestLibrary(
        tester,
        size: mobile ? const Size(390, 844) : const Size(1280, 800),
      );
      await tapControl(tester, find.byKey(const ValueKey('add-work')));
      await tapControl(
        tester,
        find.descendant(
          of: find.byType(SimpleDialog),
          matching: find.text('游戏'),
        ),
      );
      await tester.enterText(find.byType(TextField).first, '星露谷物语');
      await tapControl(tester, find.text('保存'));
      await tapControl(tester, find.byKey(const ValueKey('filter-book')));
      expect(find.text('星露谷物语'), findsNothing);
      await tapControl(tester, find.byKey(const ValueKey('filter-game')));
      await tapControl(tester, find.text('星露谷物语'));
      await tapControl(tester, find.byTooltip('编辑游戏记录'));
      await tester.enterText(find.byType(TextField).last, '春季第 8 天');
      if (mobile) {
        await tapControl(tester, find.text('保存'));
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      }

      expect(find.text('春季第 8 天'), findsOneWidget);
      expect(library.all().single, (
        id: 1,
        medium: Medium.game,
        title: '星露谷物语',
        note: '春季第 8 天',
      ));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'resizing keeps the platform layout and the active category',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      final library = Library(sqlite3.openInMemory());
      library.save(Medium.screen, '星际穿越', '影院');
      library.save(Medium.book, '沙丘', '第 128 页');
      await openTestLibrary(
        tester,
        library: library,
        size: mobile ? const Size(390, 844) : const Size(1200, 800),
      );
      final platformLayout = find.byType(
        mobile ? MobileLibrary : DesktopLibrary,
      );
      expect(platformLayout, findsOneWidget);
      await tapControl(tester, find.byKey(const ValueKey('filter-screen')));

      tester.view.physicalSize = mobile
          ? const Size(844, 390)
          : const Size(390, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(platformLayout, findsOneWidget);
      expect(find.text('沙丘'), findsNothing);
      await tester.ensureVisible(find.text('星际穿越'));
      await tester.pumpAndSettle();
      expect(find.text('星际穿越').hitTestable(), findsOneWidget);

      if (mobile) {
        await tapControl(tester, find.byKey(const ValueKey('add-work')));
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField).first, '未保存');
      if (mobile) {
        await tapControl(tester, find.text('取消'));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      expect(find.byType(EntryEditor), findsNothing);
      expect(library.all(), hasLength(2));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'catalogue covers create a work in the chosen category',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.iOS;
      final library = await openTestLibrary(
        tester,
        size: mobile ? const Size(390, 844) : const Size(1120, 760),
      );
      if (mobile) {
        await tester.drag(
          find.byKey(const ValueKey('catalog-shelf')),
          const Offset(-320, 0),
        );
        await tester.pumpAndSettle();
      }
      await tapControl(tester, find.byKey(const ValueKey('add-screen')));
      await tester.enterText(find.byType(TextField).first, '星际穿越');
      await tapControl(tester, find.text('保存'));
      expect(library.all().single.medium, Medium.screen);
      expect(find.text('星际穿越'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('switching desktop views preserves category and edit target', (
    tester,
  ) async {
    final library = Library(sqlite3.openInMemory());
    library.save(Medium.screen, '星际穿越', '二刷');
    library.save(Medium.book, '沙丘', '第 128 页');
    await openTestLibrary(
      tester,
      library: library,
      size: const Size(1120, 760),
    );
    await tapControl(tester, find.byKey(const ValueKey('filter-screen')));
    await tapControl(tester, find.byKey(const ValueKey('view-list')));
    expect(find.text('沙丘'), findsNothing);
    expect(find.text('二刷'), findsOneWidget);
    await tapControl(tester, find.text('星际穿越'));
    await tapControl(tester, find.byTooltip('编辑观影记录'));
    await tester.enterText(find.byType(TextField).last, '影院重映');
    await tapControl(tester, find.text('保存'));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tapControl(tester, find.byKey(const ValueKey('view-grid')));
    expect(find.text('沙丘'), findsNothing);
    await tapControl(tester, find.text('星际穿越'));
    await tapControl(tester, find.byTooltip('编辑观影记录'));
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '影院重映',
    );
    expect(library.all(), hasLength(2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('system motion settings take priority over local preferences', (
    tester,
  ) async {
    final library = await openTestLibrary(tester, size: const Size(1100, 760));
    await tapControl(tester, find.byTooltip('减少动态效果'));
    expect(library.reduceMotion, isTrue);
    await tapControl(tester, find.byTooltip('恢复动态效果'));
    expect(library.reduceMotion, isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    final systemSetting = find.byTooltip('系统已启用减少动态效果');
    await tester.tap(systemSetting);
    await tester.pumpAndSettle();
    expect(systemSetting, findsOneWidget);
    expect(library.reduceMotion, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'mobile editor keeps the draft when the keyboard occupies the screen',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final library = await openTestLibrary(tester, size: const Size(390, 844));
      expect(find.byTooltip('系统已启用减少动态效果'), findsOneWidget);
      expect(library.reduceMotion, isFalse);
      await tapControl(tester, find.byKey(const ValueKey('filter-screen')));
      await tester.tap(find.byKey(const ValueKey('add-work')));
      await tester.pump();
      final grip = find.bySemanticsLabel('调整面板高度');
      final restingTop = tester.getTopLeft(grip).dy;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(grip).dy, closeTo(restingTop, 1));
      await tester.drag(grip, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(grip).dy, lessThan(restingTop - 100));

      tester.view.viewInsets = const FakeViewPadding(bottom: 305);
      await tester.pumpAndSettle();

      await tapControl(tester, find.text('保存'));
      expect(find.byType(EntryEditor), findsOneWidget);
      expect(library.all(), isEmpty);
      await tester.enterText(find.byType(TextField).last, '第 128 页');
      await tester.enterText(find.byType(TextField).first, '沙丘');
      final save = find.text('保存');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(save).dy, lessThanOrEqualTo(844 - 305));
      await tapControl(tester, save);
      expect(library.all().single.note, '第 128 页');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}

Future<Library> openTestLibrary(
  WidgetTester tester, {
  required Size size,
  Library? library,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final store = library ?? Library(sqlite3.openInMemory());
  addTearDown(store.db.close);
  await tester.pumpWidget(
    ArchiveApp(
      library: store,
      home: LibraryPage(library: store),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> tapControl(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}
