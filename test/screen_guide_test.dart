import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/library.dart';
import 'package:record_everything/main.dart';
import 'package:record_everything/screen/guide_data.dart';
import 'package:record_everything/screen/guide_lookup.dart';
import 'package:record_everything/screen/poster_lookup.dart';
import 'package:record_everything/screen/screen_detail_page.dart';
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
  testWidgets(
    'desktop wheel scrolling accumulates, reverses and respects reduced motion',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 700);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = ScreenStore(library);
      final id = store.save(
        '海边',
        '',
        const ScreenInfo(kind: ScreenKind.movie),
        null,
      );
      store.saveGuide(
        id,
        ScreenKind.movie,
        20,
        ScreenGuide(
          title: '海边',
          overview: List.filled(80, '镜头沿着海岸移动。').join('\n'),
        ),
      );
      Future<void> open({bool reduced = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: ScreenDetailPage(
                  entry: library.find(id)!,
                  store: store,
                  posters: PosterLookup(),
                  mobile: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> wheel(double delta) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: const Offset(750, 320),
            scrollDelta: Offset(0, delta),
          ),
        );
        await tester.pump();
      }

      await open();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      await wheel(120);
      await tester.pump(const Duration(milliseconds: 40));
      expect(position.pixels, inExclusiveRange(0, 120));
      await wheel(120);
      await tester.pumpAndSettle();
      expect(position.pixels, 240);
      await wheel(120);
      await tester.pump(const Duration(milliseconds: 40));
      final beforeReverse = position.pixels;
      await wheel(-90);
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(beforeReverse - 90, .01));
      await open(reduced: true);
      final before = position.pixels;
      await wheel(100);
      expect(position.pixels, before + 100);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  test(
    'Douban matches one subject with the right title, year, kind and season',
    () async {
      final rows = [
        for (final (id, title, year, episodes) in [
          (11, '海边 第一季', '2024', '8'),
          (12, '海边 第二季', '2024', '8'),
          (13, '海边', '2024', ''),
          (14, '海边', '2014', ''),
          (15, '海边', '2024', ''),
        ])
          {
            'id': '$id',
            'title': title,
            'sub_title': 'Coast',
            'year': year,
            'episode': episodes,
            'type': 'movie',
            'img': 'https://img1.doubanio.com/p.jpg',
          },
      ];
      final lookup = PosterLookup(
        request: (_, _, {bearer}) async => utf8.encode(jsonEncode(rows)),
      );
      expect(await lookup.matchDouban('海边', '2024', ScreenKind.tv), 11);
      expect(await lookup.matchDouban('Coast', '2024', ScreenKind.tv), 11);
      expect(await lookup.matchDouban('海边 第二季', '2024', ScreenKind.tv), 12);
      expect(await lookup.matchDouban('海边', '2014', ScreenKind.movie), 14);
      expect(await lookup.matchDouban('海边', '', ScreenKind.movie), isNull);
      expect(
        await lookup.matchDouban('coast', '2024', ScreenKind.movie),
        isNull,
      );
    },
  );

  test(
    'Douban ignores user reviews and rejects pages for another subject',
    () async {
      var body =
          '<meta property="og:url" content="https://m.douban.com/movie/subject/11/">'
          '<span class="rating-stars" data-rating="100"></span>';
      final lookup = PosterLookup(
        savedToken: 'fixture',
        request: (uri, _, {bearer}) async {
          expect(bearer, isNull);
          expect(uri.host, 'm.douban.com');
          return utf8.encode(body);
        },
      );
      expect((await lookup.doubanRating(11)).score, isNull);
      await expectLater(lookup.doubanRating(12), throwsFormatException);
      body += '<meta itemprop="ratingValue" content="11">';
      await expectLater(lookup.doubanRating(11), throwsFormatException);
    },
  );

  testWidgets(
    'cached TMDB guides gain an independent, offline Douban rating',
    (tester) async {
      final mobile = defaultTargetPlatform == TargetPlatform.android;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(390, 844)
          : const Size(960, 800);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = ScreenStore(library);
      final id = store.save(
        '海边',
        '',
        const ScreenInfo(kind: ScreenKind.tv, tmdbId: 20),
        null,
      );
      store.saveGuide(
        id,
        ScreenKind.tv,
        20,
        const ScreenGuide(
          title: '海边',
          facts: {'首播日期': '2024-02-01', 'TMDB 评分': '7.4 / 10'},
        ),
      );
      var calls = 0;
      var offline = false;
      final lookup = PosterLookup(
        request: (uri, _, {bearer}) async {
          calls++;
          if (offline) throw const SocketException('offline');
          if (uri.host == 'movie.douban.com') {
            return utf8.encode(
              '[{"id":"11","title":"海边 第一季","year":"2024","episode":"8",'
              '"type":"movie","img":"https://img1.doubanio.com/p.jpg"}]',
            );
          }
          expect(uri.toString(), 'https://m.douban.com/movie/subject/11/');
          return utf8.encode(
            '<meta property="og:url" content="$uri">'
            '<meta property="og:title" content="海边 第一季 - 电视剧">'
            '<meta itemprop="ratingValue" content="8.9">',
          );
        },
      );
      Future<void> open() async {
        await tester.pumpWidget(
          ArchiveApp(
            home: ScreenDetailPage(
              entry: library.all().single,
              store: store,
              posters: lookup,
              mobile: mobile,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      expect(calls, 2);
      expect(find.text('TMDB  7.4 / 10'), findsOneWidget);
      expect(find.text('豆瓣（第一季）  8.9 / 10'), findsOneWidget);
      expect(find.text('8.9 / 10 · 第一季'), findsOneWidget);
      offline = true;
      await tester.pumpWidget(const SizedBox());
      await open();
      expect(calls, 2);
      final update = find.text('更新资料');
      await Scrollable.ensureVisible(tester.element(update), alignment: .5);
      await tester.pumpAndSettle();
      if (mobile) {
        await tester.tap(update);
      } else {
        Focus.of(tester.element(update)).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      }
      await tester.pumpAndSettle();
      expect(calls, greaterThan(2));
      expect(store.catalog()[id]!.doubanScore, 8.9);
      expect(store.guide(id)!.facts['TMDB 评分'], '7.4 / 10');
      store.saveGuide(
        id,
        ScreenKind.movie,
        21,
        const ScreenGuide(title: '另一部'),
      );
      expect(store.catalog()[id]!.doubanId, isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
  testWidgets(
    'a selected Douban subject supplies its own season rating while TMDB is offline',
    (tester) async {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.close);
      final store = ScreenStore(library);
      final id = store.save(
        '海边 第二季',
        '',
        const ScreenInfo(kind: ScreenKind.tv, year: '2025', doubanId: 12),
        null,
      );
      final lookup = PosterLookup(
        request: (uri, _, {bearer}) async {
          if (uri.host == 'www.themoviedb.org') {
            throw const SocketException('offline');
          }
          expect(uri.toString(), 'https://m.douban.com/movie/subject/12/');
          return utf8.encode(
            '<meta property="og:url" content="$uri">'
            '<meta property="og:title" content="海边 第二季 - 电视剧">'
            '<meta itemprop="ratingValue" content="8.1">',
          );
        },
      );
      await tester.pumpWidget(
        ArchiveApp(
          home: ScreenDetailPage(
            entry: library.all().single,
            store: store,
            posters: lookup,
            mobile: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('豆瓣（第二季）  8.1 / 10'), findsOneWidget);
      final saved = store.catalog()[id]!;
      store.save('海边 第二季', '补一笔', saved, null, id: id);
      expect(store.catalog()[id]!.doubanScore, 8.1);
    },
  );

  test('public movie, cast credits and season pages preserve source numbers and roles', () {
    const header = '''<meta property="og:image" content="https://image.tmdb.org/t/p/original/coast.jpg"><header id="original_header"><div class="title"><h2><a>海边</a></h2></div>
      <span class="runtime">1h 42m</span><div class="overview">海岸的故事。</div>
      <ol class="people"><li class="profile"><a>许导</a><p class="character">Director</p></li></ol></header>
      <div id="cast_scroller"><li class="card"><p><a>周演员</a></p><p class="character">小田</p></li></div>''';
    final movie = guideFromPages([header]);
    expect(movie.backdrop, 'https://image.tmdb.org/t/p/w1280/coast.jpg');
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
    store.saveDoubanRating(id, 11, 8.9, '第二季');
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
      (info.doubanId, info.doubanSeason, info.doubanScore),
      (11, '第二季', 8.9),
    );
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
