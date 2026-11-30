import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/artwork_backdrop.dart';
import 'package:record_everything/artwork_detail_page.dart';
import 'package:record_everything/books/book_list_transfer.dart';
import 'package:record_everything/books/book_note_io.dart';
import 'package:record_everything/books/book_note_store.dart';
import 'package:record_everything/books/book_spreadsheet.dart';
import 'package:record_everything/books/book_store.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/screen/guide_data.dart';
import 'package:record_everything/screen/poster_lookup.dart';
import 'package:record_everything/screen/screen_store.dart';
import 'package:sqlite3/sqlite3.dart';

Future<Uint8List> _solidPng(Color color, int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(color, ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = math.max(fg.computeLuminance(), bg.computeLuminance());
  final l2 = math.min(fg.computeLuminance(), bg.computeLuminance());
  return (l1 + 0.05) / (l2 + 0.05);
}

void main() {
  testWidgets(
    'bright artwork adaptive scrim keeps body text >= 4.5:1 and dark filled buttons legible',
    (tester) async {
      final bright = (await tester.runAsync(
        () => _solidPng(Colors.white, 80, 120),
      ))!;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: ArtworkDetailPage(
            medium: Medium.book,
            title: '白纸封面',
            pageTitle: '书籍详情',
            cover: bright,
            mobile: true,
            actions: const [],
            content: (_) => [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    FilledButton(onPressed: () {}, child: const Text('开始计时')),
                    ChoiceChip(
                      label: const Text('看过'),
                      selected: true,
                      onSelected: (_) {},
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final overlayFinder = find.descendant(
        of: find.byType(ArtworkBackdrop),
        matching: find.byType(DecoratedBox),
      );
      List<Color> scrimColors() =>
          ((tester.widget<DecoratedBox>(overlayFinder).decoration
                      as BoxDecoration)
                  .gradient!
              as LinearGradient)
              .colors;

      for (var i = 0; i < 60 && scrimColors()[1].a < 0.70; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      final lightestScrim = scrimColors()[1];
      final composited = Color.alphaBlend(lightestScrim, Colors.white);
      expect(_contrastRatio(Colors.white, composited), greaterThanOrEqualTo(4.5));

      final theme = Theme.of(tester.element(find.text('开始计时')));
      final btnBg = theme.filledButtonTheme.style?.backgroundColor?.resolve({});
      final btnFg = theme.filledButtonTheme.style?.foregroundColor?.resolve({});
      expect(btnBg, isNotNull);
      expect(btnFg, isNotNull);
      expect(_contrastRatio(btnFg!, btnBg!), greaterThanOrEqualTo(7.0));
    },
  );

  test('book completion state machine clears marked_finished and protects reverted check-ins', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final store = BookStore(Library(db));
    final bookId = store.saveBook(title: '沙丘', totalPages: 500);

    // 1. Mark finished directly, then add a finished check-in record: markedOnly must clear.
    store.setStatus(bookId, BookStatus.finished, date: DateTime(2026, 1, 10));
    expect(store.rounds(bookId).single.markedOnly, isTrue);

    store.saveRecord(
      bookId: bookId,
      date: DateTime(2026, 1, 15, 20, 0),
      start: 400,
      end: 500,
      seconds: 1800,
      finished: true,
    );
    final afterCheckIn = store.rounds(bookId).single;
    expect(afterCheckIn.markedOnly, isFalse);
    expect(afterCheckIn.finishedAt, DateTime(2026, 1, 15, 20, 0));

    // 2. Revert to reading, then quick-finish with an explicit date: old record stays unfinished.
    store.setStatus(bookId, BookStatus.reading);
    store.setStatus(bookId, BookStatus.finished, date: DateTime(2026, 2, 1));
    final afterQuick = store.rounds(bookId).single;
    expect(afterQuick.markedOnly, isTrue);
    expect(afterQuick.finishedAt, DateTime(2026, 2, 1));
    expect(store.records(bookId: bookId).single.finished, isFalse);

    // 3. Cannot mark finished while an active timer is running.
    store.setStatus(bookId, BookStatus.reading);
    store.startTimer(bookId);
    expect(
      () => store.setStatus(bookId, BookStatus.finished),
      throwsStateError,
    );
  });

  test('Kindle page 0, UK dates, and WeRead blank blockquote lines import cleanly', () {
    const kindle = '''
序言测试 (Author)
- Your Highlight on page 0 | location 12-15 | Added on Friday, 15 March 2024 09:30:00

第一段摘录。
==========
''';
    final kindleNotes = parseBookNotes(kindle, NoteImportFormat.kindle);
    expect(kindleNotes.single.page, isNull);
    expect(kindleNotes.single.date, DateTime(2024, 3, 15));

    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final store = BookStore(Library(db));
    final id = store.saveBook(title: '序言测试');
    final result = BookNotes(db).importNotes([
      kindleNotes.single.forBook(id, DateTime(2026, 1, 1)),
    ]);
    expect(result.added, 1);

    const weread = '''
《多段摘录》
◆ 第一章
> 第一段引用
>
> 第二段引用
''';
    final wereadNotes = parseBookNotes(weread, NoteImportFormat.wechat);
    expect(wereadNotes.length, 1);
    expect(wereadNotes.single.body, '第一段引用\n\n第二段引用');
  });

  test('book list parser handles TSV title lines, bracketed tags and huge floats safely', () {
    const tsv = '\n我的导出书单\n书名\t作者\t标签\t总页数\n三体\t刘慈欣\t[科幻]\t302\n';
    final rows = BookSpreadsheet.parseText(tsv);
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final transfer = BookListTransfer(BookStore(Library(db)));
    final preview = transfer.preview(rows);
    expect(preview.errors, isEmpty);
    expect(preview.rows.single['书名'], '三体');

    final badFloat = transfer.preview([
      ['书名', '总页数'],
      ['测试', '1e30'],
    ]);
    expect(badFloat.errors, isNotEmpty);
  });

  test('TMDB token validation rejects newlines and ScreenStore syncs TV status safely', () {
    final lookup = PosterLookup();
    expect(
      () => lookup.configure('bad\ntoken', remember: false),
      throwsFormatException,
    );

    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final screens = ScreenStore(Library(db));
    final id = screens.save(
      '剧集',
      '',
      const ScreenInfo(kind: ScreenKind.tv, tmdbId: 10),
      null,
    );
    screens.saveGuide(
      id,
      ScreenKind.tv,
      10,
      const ScreenGuide(
        title: '剧集',
        seasons: [SeasonGuide(1, '第 1 季', 1)],
      ),
    );
    screens.saveEpisodes(id, 10, 1, const [EpisodeGuide(number: 1, title: 'E1')]);
    screens.markEpisodes(id, 1, const [1], watched: true);
    expect(screens.catalog(id: id)[id]?.status, WatchStatus.watched);

    // Adding a second season switches status back to watching automatically.
    screens.saveGuide(
      id,
      ScreenKind.tv,
      10,
      const ScreenGuide(
        title: '剧集',
        seasons: [
          SeasonGuide(1, '第 1 季', 1),
          SeasonGuide(2, '第 2 季', 2),
        ],
      ),
    );
    expect(screens.catalog(id: id)[id]?.status, WatchStatus.watching);

    // Corrupted cached JSON does not crash guide() reader.
    db.execute('UPDATE screen_guide SET body=? WHERE work_id=?', ['{bad json', id]);
    expect(screens.guide(id), isNull);
  });
}
