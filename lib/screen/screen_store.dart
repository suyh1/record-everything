import 'dart:typed_data';

import '../library.dart';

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
  const ScreenInfo({this.kind, this.status, this.year = '', this.source = ''});
  final ScreenKind? kind;
  final WatchStatus? status;
  final String year;
  final String source;

  String get caption => [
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
      CREATE TRIGGER IF NOT EXISTS remove_screen_detail AFTER UPDATE OF medium ON work
        WHEN OLD.medium='screen' AND NEW.medium!='screen'
        BEGIN DELETE FROM screen_detail WHERE work_id=OLD.id; END;
    ''');
  }
  final Library library;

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

  Map<int, ScreenInfo> catalog() => {
    for (final row in library.db.select(
      'SELECT work_id, kind, status, year, source FROM screen_detail',
    ))
      row['work_id'] as int: ScreenInfo(
        kind: ScreenKind.values.asNameMap()[row['kind']],
        status: WatchStatus.values.asNameMap()[row['status']],
        year: row['year'] as String,
        source: row['source'] as String,
      ),
  };

  Uint8List? poster(int id) =>
      library.db.select('SELECT poster FROM screen_detail WHERE work_id=?', [
            id,
          ]).firstOrNull?['poster']
          as Uint8List?;

  void save(
    String title,
    String note,
    ScreenInfo info,
    Uint8List? poster, {
    int? id,
  }) {
    final db = library.db;
    db.execute('BEGIN IMMEDIATE');
    try {
      library.save(Medium.screen, title, note, id: id);
      db.execute(
        '''
        INSERT INTO screen_detail(work_id, kind, status, year, source, poster)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(work_id) DO UPDATE SET kind=excluded.kind, status=excluded.status,
          year=excluded.year, source=excluded.source, poster=excluded.poster
      ''',
        [
          id ?? db.lastInsertRowId,
          info.kind?.name,
          info.status?.name,
          info.year,
          info.source,
          poster,
        ],
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}
