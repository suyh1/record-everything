import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:record_everything/screen/poster_lookup.dart';
import 'package:record_everything/screen/poster_picker.dart';
import 'package:record_everything/screen/screen_store.dart';
import 'package:sqlite3/sqlite3.dart';

const _tmdbPage = '''
<section class="search_results"><div data-object-id="1">
<a href="/movie/27205-inception"><img alt="盗梦空间" src="https://media.themoviedb.org/t/p/w94_and_h141_face/abc.jpg"></a>
<span class="release_date">2010 年 7 月 16 日</span></div></section>
''';
const _api =
    '{"results":[{"media_type":"person"},{"media_type":"movie","title":"盗梦空间",'
    '"release_date":"2010-07-16","poster_path":"/abc.jpg"},{"media_type":"tv","name":"剧集","poster_path":null}]}';
const _douban =
    '[{"title":"绝命毒师","episode":"7","type":"movie","year":"2008",'
    '"img":"https://img3.doubanio.com/view/photo/s_ratio_poster/public/p123.jpg"}]';

void main() {
  test(
    'public and authenticated searches reuse requests and isolate credentials',
    () async {
      final hosts = <String>[];
      String? saved;
      final lookup = PosterLookup(
        persistToken: (v) => saved = v,
        request: (uri, limit, {bearer}) async {
          hosts.add(uri.host);
          expect(uri.queryParameters.values, isNot(contains('fixture-token')));
          expect(
            bearer,
            uri.host == 'api.themoviedb.org' ? 'fixture-token' : null,
          );
          return utf8.encode(switch (uri.host) {
            'movie.douban.com' => _douban,
            'www.themoviedb.org' => _tmdbPage,
            'api.themoviedb.org' => _api,
            _ => throw StateError('unexpected host'),
          });
        },
      );
      final results = await Future.wait([
        lookup.search(PosterSource.tmdb, ' Inception '),
        lookup.search(PosterSource.tmdb, 'inception'),
      ]);
      expect(results.first.single.poster.path, '/t/p/w500/abc.jpg');
      expect(results.first.single.year, '2010');
      expect(hosts, ['www.themoviedb.org']);
      lookup.configure('fixture-token', remember: false);
      expect(saved, '');
      expect(
        (await lookup.search(PosterSource.tmdb, 'Inception')).single.kind,
        ScreenKind.movie,
      );
      final tv = (await lookup.search(
        PosterSource.douban,
        'Breaking Bad',
      )).single;
      expect(tv.kind, ScreenKind.tv);
      expect(tv.poster.path, contains('/m_ratio_poster/'));
      expect(hosts, [
        'www.themoviedb.org',
        'api.themoviedb.org',
        'movie.douban.com',
      ]);
      lookup.configure('', remember: false);
      await lookup.search(PosterSource.tmdb, 'Inception');
      expect(hosts.last, 'www.themoviedb.org');
    },
  );

  test('a failed search can be retried', () async {
    int attempts = 0;
    final lookup = PosterLookup(
      request: (_, _, {bearer}) async {
        if (++attempts == 1) throw const SocketException('offline');
        return utf8.encode(_douban);
      },
    );
    await expectLater(
      lookup.search(PosterSource.douban, '剧'),
      throwsA(isA<SocketException>()),
    );
    expect(await lookup.search(PosterSource.douban, '剧'), hasLength(1));
  });

  test(
    'list rebuilds share a thumbnail request without sending the TMDB token',
    () async {
      final response = Completer<Uint8List>();
      var requests = 0;
      final match = parseTmdbApi(_api).single;
      final lookup = PosterLookup(
        savedToken: 'fixture-token',
        request: (uri, limit, {bearer}) {
          expect(uri, match.thumb);
          expect(bearer, isNull);
          requests++;
          return response.future;
        },
      );
      final first = lookup.thumbnail(match);
      expect(identical(first, lookup.thumbnail(match)), isTrue);
      response.complete(Uint8List.fromList([1]));
      await first;
      expect(await lookup.thumbnail(match), [1]);
      expect(requests, 1);
    },
  );

  test('old records keep their IDs, selected posters and configuration survive reopening', () {
    final dir = Directory.systemTemp.createTempSync('screen-store-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/library.db';
    final library = Library(sqlite3.open(path))
      ..save(Medium.screen, '片名', '旧备注');
    final id = library.all().single.id;
    final store = ScreenStore(library);
    expect(store.catalog()[id], isNull);
    store.save(
      '片名',
      '旧备注',
      const ScreenInfo(
        kind: ScreenKind.movie,
        year: '2010',
        status: WatchStatus.watching,
        source: 'TMDB',
      ),
      Uint8List.fromList([1, 2, 3]),
      id: id,
    );
    // A failure in the second write must roll back the title edit as well.
    library.db.execute(
      "CREATE TRIGGER fail_update BEFORE UPDATE ON screen_detail BEGIN SELECT RAISE(ABORT,'full'); END;",
    );
    expect(
      () => store.save('新片名', '', const ScreenInfo(), null, id: id),
      throwsA(isA<SqliteException>()),
    );
    store.rememberToken('test-token');
    library.db.close();
    final reopened = Library(sqlite3.open(path));
    addTearDown(reopened.db.close);
    final saved = ScreenStore(reopened);
    expect(saved.savedToken, 'test-token');
    saved.rememberToken('');
    expect(saved.savedToken, '');
    expect(reopened.all().single, (
      id: id,
      medium: Medium.screen,
      title: '片名',
      note: '旧备注',
    ));
    expect(saved.poster(id), [1, 2, 3]);
    expect(saved.catalog()[id]!.caption, '2010  ·  电影  ·  在看');
    reopened.save(Medium.game, '改分类', '', id: id);
    expect(saved.catalog()[id], isNull);
  });

  testWidgets(
    'TMDB credentials are optional, remembered only on request and removable',
    (tester) async {
      final saved = <String>[];
      final lookup = PosterLookup(persistToken: saved.add);
      await tester.pumpWidget(
        ArchiveApp(
          home: Scaffold(
            body: PosterPicker(lookup: lookup, initial: '', mobile: false),
          ),
        ),
      );
      Future<void> settings() async {
        await tester.tap(find.byTooltip('海报来源'));
        await tester.pumpAndSettle();
      }

      Future<void> apply() async {
        await tester.tap(find.text('应用'));
        await tester.pumpAndSettle();
      }

      await settings();
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      await tester.enterText(field, 'test-token');
      await apply();
      expect(lookup.token, 'test-token');
      expect(saved, ['']);
      await settings();
      await tester.tap(find.byType(Checkbox));
      await apply();
      expect(saved.last, 'test-token');
      await settings();
      await tester.enterText(field, '');
      await apply();
      expect(saved.last, '');
      expect(lookup.token, '');
    },
  );

  testWidgets(
    'fast source is selectable while the other source is pending, stale results stay hidden',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(390, 844)
          : const Size(1100, 750);
      addTearDown(tester.view.reset);
      final slow = Completer<List<PosterMatch>>();
      final lookup = _PickerLookup(slow);
      SelectedPoster? selected;
      await tester.pumpWidget(
        ArchiveApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  selected = await showPosterPicker(
                    context,
                    lookup: lookup,
                    initial: '旧',
                    mobile: mobile,
                  );
                },
                child: const Text('选海报'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('选海报'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('旧结果'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '新');
      await tester.pump();
      expect(find.text('旧结果'), findsNothing);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      slow.complete([_match('迟到的旧结果')]);
      await tester.pump();
      expect(find.text('迟到的旧结果'), findsNothing);
      await tester.tap(find.text('新结果'));
      await tester.pumpAndSettle();
      expect(selected?.match.title, '新结果');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}

PosterMatch _match(String title) => PosterMatch(
  title,
  '2024',
  ScreenKind.movie,
  PosterSource.douban,
  Uri.https('img3.doubanio.com', '/$title.jpg'),
  Uri.https('img3.doubanio.com', '/large/$title.jpg'),
);

class _PickerLookup extends PosterLookup {
  _PickerLookup(this.slow);
  final Completer<List<PosterMatch>> slow;
  @override
  Future<List<PosterMatch>> search(PosterSource source, String input) async {
    if (source == PosterSource.tmdb) {
      if (input == '旧') return slow.future;
      throw const SocketException('offline');
    }
    return [_match('$input结果')];
  }

  @override
  Future<Uint8List> download(PosterMatch match) async => Uint8List(1);
}
