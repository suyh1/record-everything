import 'dart:typed_data';
import 'dart:convert';

import '../library.dart';
import 'guide_data.dart';

enum WatchStatus {
  planned('想看'),
  watching('在看'),
  watched('看过');

  const WatchStatus(this.label);
  final String label;
}

enum ScreenKind {
  movie('电影'),
  tv('剧集');

  const ScreenKind(this.label);
  final String label;
}

class ScreenInfo {
  const ScreenInfo({
    this.kind,
    this.status,
    this.year = '',
    this.source = '',
    this.tmdbId,
    this.doubanId,
    this.doubanScore,
    this.doubanSeason = '',
    this.seen = 0,
    this.total = 0,
  });
  final int? tmdbId;
  final int? doubanId;
  final double? doubanScore;
  final String doubanSeason;
  final int seen, total;
  final ScreenKind? kind;
  final WatchStatus? status;
  final String year;
  final String source;

  String get caption => [
    if (kind == ScreenKind.tv && total > 0) '已看 $seen/$total 集',
    if (year.isNotEmpty) year,
    if (kind != null) kind!.label,
    if (status != null) status!.label,
  ].join('  ·  ');
}

class ScreenStore {
  ScreenStore(this.library) {
    library.db.execute('PRAGMA foreign_keys = ON');
    library.db.execute('''
      CREATE TABLE IF NOT EXISTS screen_detail (
        work_id INTEGER PRIMARY KEY REFERENCES work(id) ON DELETE CASCADE,
        kind TEXT, status TEXT, year TEXT NOT NULL, source TEXT NOT NULL,
        poster BLOB
      );
      CREATE TABLE IF NOT EXISTS screen_source (
        provider TEXT PRIMARY KEY, token TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS screen_douban (
        work_id INTEGER PRIMARY KEY REFERENCES screen_detail(work_id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL, score REAL, season TEXT NOT NULL DEFAULT ''
      );
      CREATE TABLE IF NOT EXISTS screen_guide (
        work_id INTEGER PRIMARY KEY REFERENCES screen_detail(work_id) ON DELETE CASCADE,
        tmdb_id INTEGER NOT NULL, kind TEXT NOT NULL, body TEXT
      );
      CREATE TABLE IF NOT EXISTS screen_season (
        work_id INTEGER NOT NULL REFERENCES screen_guide(work_id) ON DELETE CASCADE,
        number INTEGER NOT NULL, total INTEGER NOT NULL, episodes TEXT,
        PRIMARY KEY(work_id,number)
      );
      CREATE TABLE IF NOT EXISTS screen_cast (
        work_id INTEGER PRIMARY KEY REFERENCES screen_guide(work_id) ON DELETE CASCADE,
        body TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS screen_seen (
        work_id INTEGER NOT NULL, season INTEGER NOT NULL, episode INTEGER NOT NULL,
        PRIMARY KEY(work_id,season,episode),
        FOREIGN KEY(work_id,season) REFERENCES screen_season(work_id,number) ON DELETE CASCADE
      );
      CREATE TRIGGER IF NOT EXISTS remove_screen_detail AFTER UPDATE OF medium ON work
        WHEN OLD.medium='screen' AND NEW.medium!='screen'
        BEGIN DELETE FROM screen_detail WHERE work_id=OLD.id; END;
    ''');
  }
  final Library library;

  Entry? work(int id) {
    final row = library.db.select(
      "SELECT title,note FROM work WHERE id=? AND medium='screen'",
      [id],
    ).firstOrNull;
    return row == null
        ? null
        : (
            id: id,
            medium: Medium.screen,
            title: row['title'] as String,
            note: row['note'] as String,
          );
  }

  void setStatus(int id, WatchStatus status) => library.db.execute(
    '''
    INSERT INTO screen_detail(work_id,year,source,status) SELECT id,'','',? FROM work WHERE id=? AND medium='screen'
    ON CONFLICT(work_id) DO UPDATE SET status=excluded.status''',
    [status.name, id],
  );

  String get savedToken =>
      library.db
              .select("SELECT token FROM screen_source WHERE provider='tmdb'")
              .firstOrNull?['token']
          as String? ??
      '';

  void rememberToken(String token) {
    if (token.isEmpty) {
      library.db.execute("DELETE FROM screen_source WHERE provider='tmdb'");
    } else {
      library.db.execute(
        "INSERT OR REPLACE INTO screen_source VALUES ('tmdb', ?)",
        [token],
      );
    }
  }

  Map<int, ScreenInfo> catalog({int? id}) => {
    for (final row in library.db.select(
      '''SELECT d.*, g.tmdb_id, b.subject_id, b.score, b.season,
        (SELECT count(*) FROM screen_seen v WHERE v.work_id=d.work_id AND season>0) seen,
        (SELECT coalesce(sum(total),0) FROM screen_season s WHERE s.work_id=d.work_id AND number>0) total
        FROM (SELECT work_id,kind,status,year,source FROM screen_detail) d
        LEFT JOIN screen_guide g ON g.work_id=d.work_id
        LEFT JOIN screen_douban b ON b.work_id=d.work_id ${id == null ? '' : 'WHERE d.work_id=?'}''',
      [?id],
    ))
      row['work_id'] as int: ScreenInfo(
        kind: ScreenKind.values.asNameMap()[row['kind']],
        status: WatchStatus.values.asNameMap()[row['status']],
        year: row['year'] as String,
        source: row['source'] as String,
        tmdbId: row['tmdb_id'] as int?,
        doubanId: row['subject_id'] as int?,
        doubanScore: row['score'] as double?,
        doubanSeason: row['season'] as String? ?? '',
        seen: row['seen'] as int,
        total: row['total'] as int,
      ),
  };

  Uint8List? poster(int id) =>
      library.db.select('SELECT poster FROM screen_detail WHERE work_id=?', [
            id,
          ]).firstOrNull?['poster']
          as Uint8List?;

  int save(
    String title,
    String note,
    ScreenInfo info,
    Uint8List? poster, {
    int? id,
  }) {
    final db = library.db;
    late final int workId;
    _transaction(() {
      library.save(Medium.screen, title, note, id: id);
      workId = id ?? db.lastInsertRowId;
      db.execute(
        '''
        INSERT INTO screen_detail(work_id, kind, status, year, source, poster)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(work_id) DO UPDATE SET kind=excluded.kind, status=excluded.status,
          year=excluded.year, source=excluded.source, poster=excluded.poster
      ''',
        [
          workId,
          info.kind?.name,
          info.status?.name,
          info.year,
          info.source,
          poster,
        ],
      );
      _bind(workId, info.kind, info.tmdbId);
      db.execute(
        'DELETE FROM screen_douban WHERE work_id=? AND subject_id IS NOT ?',
        [workId, info.doubanId],
      );
      if (info.doubanId != null) {
        db.execute(
          'INSERT OR IGNORE INTO screen_douban(work_id,subject_id) VALUES (?,?)',
          [workId, info.doubanId],
        );
      }
    });
    return workId;
  }

  int _txDepth = 0;

  void _transaction(void Function() action) {
    final db = library.db;
    final savepoint = 'screen_tx_${_txDepth++}';
    db.execute('SAVEPOINT $savepoint');
    try {
      action();
      db.execute('RELEASE $savepoint');
    } catch (_) {
      try {
        db.execute('ROLLBACK TO $savepoint');
        db.execute('RELEASE $savepoint');
      } catch (_) {
        // SQLite may have already rolled back on fatal I/O errors.
      }
      rethrow;
    } finally {
      _txDepth--;
    }
  }

  void _syncTvStatus(int id) {
    final db = library.db;
    final counts = db.select(
      'SELECT (SELECT count(*) FROM screen_seen WHERE work_id=? AND season>0) seen, (SELECT coalesce(sum(total),0) FROM screen_season WHERE work_id=? AND number>0) total',
      [id, id],
    ).single;
    final seen = counts['seen'] as int;
    final total = counts['total'] as int;
    if (seen == 0 || total <= 0) return;
    final status = seen >= total ? WatchStatus.watched : WatchStatus.watching;
    db.execute('UPDATE screen_detail SET status=? WHERE work_id=?', [
      status.name,
      id,
    ]);
  }

  void _bind(int id, ScreenKind? kind, int? tmdbId) {
    final db = library.db;
    db.execute(
      'DELETE FROM screen_guide WHERE work_id=? AND (kind IS NOT ? OR tmdb_id IS NOT ?)',
      [id, kind?.name, tmdbId],
    );
    if (kind != null && tmdbId != null) {
      db.execute(
        'INSERT OR IGNORE INTO screen_guide(work_id,kind,tmdb_id) VALUES (?,?,?)',
        [id, kind.name, tmdbId],
      );
    }
  }

  ScreenGuide? guide(int id) {
    final body =
        library.db.select('SELECT body FROM screen_guide WHERE work_id=?', [
              id,
            ]).firstOrNull?['body']
            as String?;
    if (body == null) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic>
          ? ScreenGuide.fromJson(decoded)
          : null;
    } catch (_) {
      return null;
    }
  }

  void saveDoubanRating(int id, int subjectId, double? score, String season) {
    library.db.execute(
      '''INSERT INTO screen_douban(work_id,subject_id,score,season) VALUES (?,?,?,?)
         ON CONFLICT(work_id) DO UPDATE SET subject_id=excluded.subject_id,
           score=excluded.score, season=excluded.season''',
      [id, subjectId, score, season],
    );
  }

  void saveGuide(
    int id,
    ScreenKind kind,
    int tmdbId,
    ScreenGuide data, {
    bool rematched = false,
  }) => _transaction(() {
    final db = library.db;
    db.execute(
      "INSERT OR IGNORE INTO screen_detail(work_id,year,source) SELECT id,'','' FROM work WHERE id=? AND medium='screen'",
      [id],
    );
    db.execute(
      '''DELETE FROM screen_douban WHERE work_id=? AND
            (? OR EXISTS (SELECT 1 FROM screen_guide WHERE work_id=? AND (kind!=? OR tmdb_id!=?)))''',
      [id, rematched ? 1 : 0, id, kind.name, tmdbId],
    );
    _bind(id, kind, tmdbId);
    if (kind == ScreenKind.tv &&
        data.seasons.isEmpty &&
        db.select('SELECT 1 FROM screen_season WHERE work_id=? LIMIT 1', [
          id,
        ]).isNotEmpty) {
      throw const FormatException('本次未读取到已收藏剧集的季目录');
    }
    db.execute('UPDATE screen_detail SET kind=? WHERE work_id=?', [
      kind.name,
      id,
    ]);
    db.execute('UPDATE screen_guide SET body=? WHERE work_id=?', [
      jsonEncode(data.toJson()),
      id,
    ]);
    final numbers = data.seasons.map((s) => s.number).toSet();
    for (final row in db.select(
      'SELECT number FROM screen_season WHERE work_id=?',
      [id],
    )) {
      if (!numbers.contains(row['number'])) {
        db.execute('DELETE FROM screen_season WHERE work_id=? AND number=?', [
          id,
          row['number'],
        ]);
      }
    }
    for (final season in data.seasons) {
      db.execute(
        '''INSERT INTO screen_season(work_id,number,total) VALUES (?,?,?)
        ON CONFLICT(work_id,number) DO UPDATE SET total=max(excluded.total,
          (SELECT count(*) FROM screen_seen v WHERE v.work_id=excluded.work_id AND v.season=excluded.number))''',
        [id, season.number, season.count],
      );
    }
    if (kind == ScreenKind.tv) _syncTvStatus(id);
  });

  List<EpisodeGuide>? episodes(int id, int season) {
    final body =
        library.db.select(
              'SELECT episodes FROM screen_season WHERE work_id=? AND number=?',
              [id, season],
            ).firstOrNull?['episodes']
            as String?;
    if (body == null) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is! List) return null;
      return [
        for (final row in decoded.whereType<Map<String, dynamic>>())
          EpisodeGuide.fromJson(row),
      ];
    } catch (_) {
      return null;
    }
  }

  List<CastMember>? cast(int id) {
    final rows = library.db.select(
      'SELECT body FROM screen_cast WHERE work_id=?',
      [id],
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode(rows.single['body'] as String);
      if (decoded is! List) return null;
      return [
        for (final actor in decoded.whereType<Map<String, dynamic>>())
          CastMember.fromJson(actor),
      ];
    } catch (_) {
      return null;
    }
  }

  void saveCast(int id, ScreenKind kind, int tmdbId, List<CastMember> actors) {
    library.db.execute(
      '''INSERT OR REPLACE INTO screen_cast(work_id,body)
      SELECT work_id,? FROM screen_guide WHERE work_id=? AND kind=? AND tmdb_id=?''',
      [
        jsonEncode([for (final actor in actors) actor.toJson()]),
        id,
        kind.name,
        tmdbId,
      ],
    );
  }

  void saveEpisodes(
    int id,
    int tmdbId,
    int season,
    List<EpisodeGuide> episodes,
  ) => _transaction(() {
    final db = library.db;
    final stored = db.select(
      'SELECT total FROM screen_season s JOIN screen_guide g USING(work_id) WHERE work_id=? AND g.tmdb_id=? AND number=?',
      [id, tmdbId, season],
    ).firstOrNull;
    if (stored == null) throw StateError('作品资料已变更');
    if (episodes.isEmpty && stored['total'] != 0) {
      throw const FormatException('分集目录暂时不可用');
    }
    final numbers = episodes.map((e) => e.number).toSet();
    if (numbers.length != episodes.length) {
      throw const FormatException('分集编号重复');
    }
    db.execute(
      'UPDATE screen_season SET total=?,episodes=? WHERE work_id=? AND number=?',
      [
        numbers.length,
        jsonEncode([for (final e in episodes) e.toJson()]),
        id,
        season,
      ],
    );
    for (final e in seenEpisodes(id, season).difference(numbers)) {
      db.execute(
        'DELETE FROM screen_seen WHERE work_id=? AND season=? AND episode=?',
        [id, season, e],
      );
    }
    if (season > 0) _syncTvStatus(id);
  });

  Set<int> seenEpisodes(int id, int season) => {
    for (final r in library.db.select(
      'SELECT episode FROM screen_seen WHERE work_id=? AND season=?',
      [id, season],
    ))
      r['episode'] as int,
  };

  void markEpisodes(
    int id,
    int season,
    Iterable<int> numbers, {
    required bool watched,
  }) => _transaction(() {
    final db = library.db;
    final valid = episodes(id, season)?.map((e) => e.number).toSet() ?? {};
    for (final n in numbers.toSet()) {
      if (!valid.contains(n)) throw StateError('分集不存在');
      db.execute(
        watched ? 'INSERT OR IGNORE INTO screen_seen VALUES (?,?,?)' : 'DELETE FROM screen_seen WHERE work_id=? AND season=? AND episode=?',
        [id, season, n],
      );
    }
    if (season > 0) {
      final counts = db.select(
        'SELECT (SELECT count(*) FROM screen_seen WHERE work_id=? AND season>0) seen, (SELECT sum(total) FROM screen_season WHERE work_id=? AND number>0) total',
        [id, id],
      ).single;
      final status = counts['seen'] == 0
          ? WatchStatus.planned
          : counts['seen'] == counts['total']
          ? WatchStatus.watched
          : WatchStatus.watching;
      db.execute('UPDATE screen_detail SET status=? WHERE work_id=?', [
        status.name,
        id,
      ]);
    }
  });
}
