import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:record_everything/games/game_lookup.dart';
import 'package:record_everything/games/game_store.dart';
import 'package:record_everything/library.dart';
import 'package:sqlite3/sqlite3.dart';

const subjectJson = {
  'type': 4,
  'id': 209250,
  'name': 'Hollow Knight',
  'name_cn': '空洞骑士',
  'date': '2017-02-24',
  'platform': '游戏',
  'summary': '探索地下王国。',
  'infobox': [
    {
      'key': '平台',
      'value': [
        {'k': 'Windows', 'v': 'PC'},
        {'v': 'Nintendo Switch'},
      ],
    },
    {'key': '开发', 'value': 'Team Cherry'},
  ],
  'images': {
    'large': 'https://lain.bgm.tv/pic/cover/l/poster.jpg',
    'small': 'http://lain.bgm.tv/pic/cover/s/poster.jpg',
  },
};
Uint8List bodyBytes(Object data) =>
    Uint8List.fromList(utf8.encode(jsonEncode(data)));

void main() {
  test('game search filters the type, preserves edition data and requests artwork only on demand', () async {
    final requests = <Uri>[];
    final lookup = GameLookup(
      request: (uri, limit, {body}) async {
        requests.add(uri);
        if (uri.path == '/v0/search/subjects') {
          expect(body, {
            'keyword': '空洞骑士',
            'filter': {
              'type': [4],
            },
          });
          return bodyBytes({
            'data': [
              subjectJson,
              {'type': 2, 'name': '动画', 'id': 1},
            ],
          });
        }
        expect(uri.path, '/v0/subjects/209250');
        return bodyBytes(subjectJson);
      },
    );
    final match = (await lookup.search(' 空洞骑士 ')).single;
    expect(match.thumb?.scheme, 'https');
    expect(match.caption, contains('Nintendo Switch'));
    expect((await lookup.detail(match.id)).field('开发'), ['Team Cherry']);
    expect(requests.length, 2);
  });

  test('experimental search failure falls back with encoded terms and handles zero hits', () async {
    final lookup = GameLookup(
      request: (uri, limit, {body}) async {
        if (body != null) throw const SocketException('offline');
        expect(uri.pathSegments, ['search', 'subject', '月 / Moon?']);
        expect(uri.queryParameters['type'], '4');
        return bodyBytes({
          'results': 1,
          'list': [subjectJson],
        });
      },
    );
    expect((await lookup.search('月 / Moon?')).single.id, 209250);
    final empty = GameLookup(
      request: (uri, limit, {body}) async =>
          bodyBytes(body == null ? {'results': 0} : {'unexpected': true}),
    );
    expect(await empty.search('未知'), isEmpty);
  });

  test('direct import accepts Bangumi subject links and rejects a non-game response', () async {
    for (final host in ['bgm.tv', 'bangumi.tv', 'chii.in']) {
      expect(
        bangumiLinkId('https://$host/subject/209250/?ref=library#info'),
        209250,
      );
    }
    expect(bangumiLinkId('https://bgm.tv.example/subject/209250'), isNull);
    expect(bangumiLinkId('https://bgm.tv/person/209250'), isNull);
    final lookup = GameLookup(
      request: (uri, limit, {body}) async =>
          bodyBytes({...subjectJson, 'type': 2}),
    );
    await expectLater(lookup.detail(209250), throwsFormatException);
  });

  test('enrichment, cover and independent runs survive database reopen and failed saves', () {
    final temp = Directory.systemTemp.createTempSync('game-store-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = '${temp.path}/games.sqlite';
    final library = Library(sqlite3.open(path));
    library.save(Medium.game, '我的骑士', '我的旧备注');
    final work = library.all().single;
    final store = GameStore(library);
    final detail = (
      subject: GameSubject.parse(subjectJson),
      cover: Uint8List.fromList([3, 7]),
      localCover: true,
    );
    store.save(work.title, work.note, detail, const GameRun(), id: work.id);
    expect(store.runs(work.id), isEmpty);
    expect(store.catalog()[work.id]?.status, isNull);
    store.save(
      work.title,
      work.note,
      detail,
      const GameRun(
        platform: 'Switch',
        status: PlayStatus.finished,
        minutes: 120,
        note: '第一遍',
      ),
      id: work.id,
    );
    store.save(
      work.title,
      work.note,
      detail,
      const GameRun(platform: 'PC', status: PlayStatus.playing, minutes: 20),
      id: work.id,
    );
    expect(
      () => store.save(
        '误改',
        '',
        detail,
        const GameRun(number: 1, minutes: -10),
        id: work.id,
      ),
      throwsA(isA<SqliteException>()),
    );
    library.db.close();
    final reopened = Library(sqlite3.open(path));
    addTearDown(reopened.db.close);
    final games = GameStore(reopened);
    expect(reopened.all().single, work);
    expect(games.detail(work.id).subject?.id, 209250);
    expect(games.detail(work.id).localCover, isTrue);
    expect(games.cover(work.id), [3, 7]);
    final runs = games.runs(work.id);
    expect(runs.map((r) => (r.number, r.platform, r.minutes, r.note)), [
      (2, 'PC', 20, ''),
      (1, 'Switch', 120, '第一遍'),
    ]);
    expect(games.catalog()[work.id]?.status, PlayStatus.playing);
    reopened.save(Medium.screen, work.title, work.note, id: work.id);
    expect(games.runs(work.id), isEmpty);
    expect(games.cover(work.id), isNull);
  });
}
