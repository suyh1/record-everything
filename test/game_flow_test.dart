import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/games/game_lookup.dart';
import 'package:record_everything/games/game_store.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:sqlite3/sqlite3.dart';

import 'game_test.dart' show bodyBytes, subjectJson;
import 'library_test.dart' show tapControl;

void main() {
  testWidgets(
    'enrich a legacy game, save without artwork and start a separate playthrough',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.iOS;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(390, 844)
          : const Size(1100, 760);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      library.save(Medium.game, '手写的标题', '第一个存档');
      final calls = <String>[];
      final lookup = GameLookup(
        request: (uri, limit, {body}) async {
          calls.add(uri.path);
          if (uri.path.startsWith('/pic/')) {
            throw const SocketException('offline');
          }
          if (uri.path == '/v0/search/subjects') {
            return bodyBytes({
              'data': [subjectJson],
            });
          }
          expect(uri.path, '/v0/subjects/209250');
          return bodyBytes(subjectJson);
        },
      );
      await tester.pumpWidget(
        ArchiveApp(
          library: library,
          home: LibraryPage(library: library, gameLookup: lookup),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) => tapControl(tester, finder);
      Future<void> fill(String label, String value) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await tap(find.byKey(const ValueKey('filter-game')));
      await tap(find.text('手写的标题'));
      await tap(find.text('补全资料'));
      expect(find.text('空洞骑士'), findsOneWidget);
      expect(calls.where((p) => p.contains('/l/')), isEmpty);
      await fill('游戏名或 Bangumi 条目链接', 'https://bgm.tv/subject/209250');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('探索地下王国。'), findsOneWidget);
      await tap(find.text('使用这款游戏'));
      expect(find.textContaining('封面下载失败'), findsOneWidget);
      await tap(find.widgetWithText(ActionChip, 'Nintendo Switch'));
      await fill('本周目时长（分钟）', '125');
      await fill('本周目心得', '第一次通关');
      if (mobile) {
        await tap(find.text('保存'));
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }
      expect(library.find(1)?.title, '手写的标题');
      expect(find.text('第一个存档'), findsOneWidget);
      expect(find.textContaining('125 分钟'), findsOneWidget);
      expect(find.textContaining('Bangumi #209250'), findsOneWidget);
      await tap(find.text('新周目'));
      await tap(find.widgetWithText(ActionChip, 'PC'));
      await tap(find.text('保存'));
      final games = GameStore(library);
      expect(games.runs(1).map((r) => r.platform), ['PC', 'Nintendo Switch']);
      expect(games.runs(1).last.note, '第一次通关');
      expect(find.text('第 2 周目'), findsOneWidget);
      final count = calls.length;
      await tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(find.text('在玩'));
      await tap(find.text('手写的标题'));
      if (mobile) {
        await tester.scrollUntilVisible(find.text('探索地下王国。'), 220);
      }
      expect(find.text('探索地下王国。'), findsOneWidget);
      expect(calls.length, count);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.windows,
    }),
  );
}
