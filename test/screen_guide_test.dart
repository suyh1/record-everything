import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:record_everything/screen/guide_data.dart';
import 'package:record_everything/screen/guide_lookup.dart';
import 'package:record_everything/screen/poster_lookup.dart';
import 'package:record_everything/screen/screen_store.dart';
import 'package:sqlite3/sqlite3.dart';

const guide = ScreenGuide(
  title: '海边',
  overview: '属于这部剧的简介',
  facts: {'主创': '许导', '首播日期': '2024-02-01'},
  cast: [CastMember('周演员', '小田', '')],
  seasons: [
    SeasonGuide(0, '特别篇', 1),
    SeasonGuide(1, '第一季', 2),
    SeasonGuide(2, '第二季', 1),
  ],
);
const first = [
  EpisodeGuide(number: 1, title: '起点', runtime: '46 分钟'),
  EpisodeGuide(number: 3, title: '抵达', date: '2024-02-27', overview: '渡船到达海岸。'),
];
const second = [EpisodeGuide(number: 1, title: '灯塔', overview: '远处的灯光。')];

void main() {
  test('public movie, cast credits and season pages preserve source numbers and roles', () {
    const header = '''<header id="original_header"><div class="title"><h2><a>海边</a></h2></div>
      <span class="runtime">1h 42m</span><div class="overview">海岸的故事。</div>
      <ol class="people"><li class="profile"><a>许导</a><p class="character">Director</p></li></ol></header>
      <div id="cast_scroller"><li class="card"><p><a>周演员</a></p><p class="character">小田</p></li></div>''';
    final movie = guideFromPages([header]);
    expect(movie.facts['导演'], '许导');
    expect(movie.facts['片长'], '102 分钟');
    expect(movie.cast.single.role, '小田');
    final show = guideFromPages([
      header,
      '''<div class="season_wrapper"><div class="season"><h2><a href="/tv/20/season/3">第三季</a></h2><h4>2024 • 共 8 集</h4></div></div>''',
    ]);
    expect((show.seasons.single.number, show.total), (3, 8));
    final ep = episodesFromPage(
      '''<div class="episode_list"><div class="episode"><h3><a data-episode-number="4">港口</a></h3><span class="date">2024-03-05</span><span class="runtime">45m</span><div class="overview"><p>潮涨。</p></div></div></div>''',
    ).single;
    expect(
      (ep.number, ep.title, ep.runtime, ep.overview),
      (4, '港口', '45 分钟', '潮涨。'),
    );
    final actors = castFromPage(
      '''<section id="cast"><ol class="people"><li><div class="info"><p><a>周演员</a></p><p class="character">小田</p></div></li></ol></section>''',
    );
    expect(actors.single.name, '周演员');
    expect(actors.single.role, '小田');
    expect(() => episodesFromPage('<main>稍后再试</main>'), throwsFormatException);
  });
  test('preserves old works, distinct episodes, specials and offline progress across reopening', () {
    final dir = Directory.systemTemp.createTempSync('screen-guide');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/library.db';
    var library = Library(sqlite3.open(path))
      ..save(Medium.screen, '海边', '我的笔记');
    final id = library.all().single.id;
    var store = ScreenStore(library);
    store.save(
      '海边',
      '我的笔记',
      const ScreenInfo(year: '2024', source: '豆瓣'),
      Uint8List.fromList([4, 2]),
      id: id,
    );
    store.saveGuide(id, ScreenKind.tv, 20, guide);
    store.saveEpisodes(id, 20, 1, first);
    store.saveEpisodes(id, 20, 2, second);
    store.saveEpisodes(id, 20, 0, second);
    store.markEpisodes(id, 0, [1], watched: true);
    expect(store.catalog()[id]!.seen, 0);
    store.markEpisodes(id, 1, [3, 3], watched: true);
    expect(
      () => store.markEpisodes(id, 1, [1, 2], watched: true),
      throwsStateError,
    );
    expect(store.seenEpisodes(id, 1), {3});
    store.saveGuide(id, ScreenKind.tv, 20, guide);
    library.db.close();
    library = Library(sqlite3.open(path));
    addTearDown(library.db.close);
    store = ScreenStore(library);
    expect(store.guide(id)!.cast.single.role, '小田');
    expect(store.episodes(id, 1)!.last.overview, '渡船到达海岸。');
    final info = store.catalog()[id]!;
    expect(
      (info.tmdbId, info.seen, info.total, info.status),
      (20, 1, 3, WatchStatus.watching),
    );
    store.markEpisodes(id, 1, [1, 3], watched: true);
    store.markEpisodes(id, 2, [1], watched: true);
    expect(store.catalog()[id]!.status, WatchStatus.watched);
    store.markEpisodes(id, 1, [1], watched: false);
    expect(store.catalog()[id]!.status, WatchStatus.watching);
    expect(() => store.saveEpisodes(id, 20, 1, []), throwsFormatException);
    store.saveGuide(id, ScreenKind.movie, 21, const ScreenGuide(title: '另一作品'));
    expect(store.seenEpisodes(id, 1), isEmpty);
    expect(() => store.saveEpisodes(id, 20, 1, first), throwsStateError);
    expect(store.work(id)!.note, '我的笔记');
    expect(store.poster(id), [4, 2]);
  });
  test('TMDB read token requests aggregate roles and the selected season with episode stills', () async {
    final lookup = GuideLookup(
      PosterLookup(
        savedToken: 'fixture',
        request: (uri, limit, {bearer}) async {
          expect(uri.host, 'api.themoviedb.org');
          expect(bearer, 'fixture');
          if (uri.path.endsWith('/season/2')) {
            return utf8.encode(
              jsonEncode({
                'episodes': [
                  {
                    'episode_number': 9,
                    'name': '港口',
                    'air_date': '2023-02-07',
                    'runtime': 47,
                    'still_path': '/still.jpg',
                    'overview': '抵达。',
                  },
                ],
              }),
            );
          }
          expect(
            uri.queryParameters['append_to_response'],
            'aggregate_credits',
          );
          return utf8.encode(
            jsonEncode({
              'name': '海边',
              'created_by': [
                {'name': '许导'},
              ],
              'aggregate_credits': {
                'cast': [
                  {
                    'name': '演员',
                    'roles': [
                      {'character': '小田'},
                    ],
                    'profile_path': '/pic.jpg',
                  },
                ],
              },
              'seasons': [
                {'season_number': 1, 'episode_count': 7, 'name': '第一季'},
              ],
            }),
          );
        },
      ),
    );
    final data = await lookup.details(ScreenKind.tv, 20);
    expect(data.cast.single.role, '小田');
    expect(data.cast.single.photo, endsWith('/w185/pic.jpg'));
    expect(data.facts['主创'], '许导');
    expect(data.total, 7);
    final ep = (await lookup.episodes(20, 2)).single;
    expect((ep.number, ep.date, ep.runtime), (9, '2023-02-07', '47 分钟'));
    expect(ep.image, endsWith('/w500/still.jpg'));
  });
  testWidgets(
    'watch from the shelf, inspect a specific episode and resume the next unseen one offline',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(390, 844)
          : const Size(1120, 800);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = ScreenStore(library);
      store.save(
        '海边',
        '',
        const ScreenInfo(kind: ScreenKind.tv, tmdbId: 20),
        null,
      );
      final id = library.all().single.id;
      store.saveGuide(id, ScreenKind.tv, 20, guide);
      store.saveEpisodes(id, 20, 1, first);
      store.saveEpisodes(id, 20, 2, second);
      await tester.pumpWidget(
        ArchiveApp(
          library: library,
          home: LibraryPage(library: library),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await Scrollable.ensureVisible(tester.element(f.first), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('filter-screen')));
      await tap(find.text('海边'));
      expect(find.text('剧集详情'), findsOneWidget);
      await tap(find.byTooltip('标记第 3 集已看'));
      expect(find.text('正片已看 1 / 3 集'), findsOneWidget);
      await tap(find.text('查看全季 2 集'));
      await tap(find.textContaining('抵达'));
      expect(find.text('渡船到达海岸。'), findsOneWidget);
      await tap(find.text('关闭'));
      await tap(find.text('整季看过'));
      await tap(find.text('确定'));
      await tap(find.byType(BackButton));
      await tap(find.byType(DropdownButton<int>));
      await tap(find.text('第二季').last);
      expect(find.textContaining('灯塔'), findsOneWidget);
      if (!mobile) {
        final btn = find.widgetWithText(FilledButton, '标记第 1 集已看');
        await tester.ensureVisible(btn);
        final node = Focus.of(tester.element(find.text('标记第 1 集已看').first));
        node.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      } else {
        await tap(find.text('标记第 1 集已看'));
      }
      expect(store.catalog()[id]!.status, WatchStatus.watched);
      await tap(find.byTooltip('取消第 1 集已看'));
      expect(store.catalog()[id]!.seen, 2);
      await tap(find.byType(BackButton));
      expect(find.textContaining('已看 2/3 集'), findsWidgets);
      await tap(find.text('海边'));
      expect(find.textContaining('灯塔'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
