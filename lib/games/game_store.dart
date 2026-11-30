import 'dart:convert';
import 'dart:typed_data';

import '../library.dart';
import 'game_lookup.dart';

enum PlayStatus {
  planned('待玩'),
  playing('在玩'),
  paused('暂停'),
  dropped('弃玩'),
  finished('通关');

  const PlayStatus(this.label);
  final String label;
}

class GameRun {
  const GameRun({
    this.number,
    this.platform = '',
    this.status,
    this.minutes,
    this.note = '',
  });
  final int? number;
  final String platform;
  final PlayStatus? status;
  final int? minutes;
  final String note;

  String get caption => [
    if (status != null) status!.label,
    if (platform.isNotEmpty) platform,
    if (number != null && number! > 1) '第 $number 周目',
  ].join(' · ');
}

typedef GameDetail = ({
  GameSubject? subject,
  Uint8List? cover,
  bool localCover,
});

class GameStore {
  GameStore(this.library) {
    library.db.execute('PRAGMA foreign_keys = ON');
    library.db.execute('''
      CREATE TABLE IF NOT EXISTS game_detail (
        work_id INTEGER PRIMARY KEY REFERENCES work(id) ON DELETE CASCADE,
        subject TEXT, cover BLOB, local_cover INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS game_run (
        work_id INTEGER NOT NULL REFERENCES game_detail(work_id) ON DELETE CASCADE,
        number INTEGER NOT NULL CHECK(number >= 1), platform TEXT NOT NULL,
        status TEXT, minutes INTEGER CHECK(minutes >= 0), note TEXT NOT NULL,
        PRIMARY KEY(work_id,number)
      );
      CREATE TRIGGER IF NOT EXISTS remove_game_detail AFTER UPDATE OF medium ON work
        WHEN OLD.medium='game' AND NEW.medium!='game'
        BEGIN DELETE FROM game_detail WHERE work_id=OLD.id; END;
    ''');
  }
  final Library library;

  Map<int, GameRun> catalog() => {
    for (final row in library.db.select('''
      SELECT d.work_id,r.number,r.status,r.platform FROM game_detail d
      LEFT JOIN game_run r ON r.work_id=d.work_id AND r.number=(
        SELECT MAX(number) FROM game_run WHERE work_id=d.work_id
      )
    '''))
      row['work_id'] as int: GameRun(
        number: row['number'] as int?,
        status: PlayStatus.values.asNameMap()[row['status']],
        platform: row['platform'] as String? ?? '',
      ),
  };

  List<GameRun> runs(int id) => [
    for (final row in library.db.select(
      'SELECT * FROM game_run WHERE work_id=? ORDER BY number DESC',
      [id],
    ))
      GameRun(
        number: row['number'] as int,
        platform: row['platform'] as String,
        status: PlayStatus.values.asNameMap()[row['status']],
        minutes: row['minutes'] as int?,
        note: row['note'] as String,
      ),
  ];

  Uint8List? cover(int id) =>
      library.db.select('SELECT cover FROM game_detail WHERE work_id=?', [
            id,
          ]).firstOrNull?['cover']
          as Uint8List?;

  GameDetail detail(int id) {
    final row = library.db.select(
      'SELECT subject,cover,local_cover FROM game_detail WHERE work_id=?',
      [id],
    ).firstOrNull;
    final raw = row?['subject'] as String?;
    return (
      subject: raw == null ? null : GameSubject.parse(jsonDecode(raw)),
      cover: row?['cover'] as Uint8List?,
      localCover: row?['local_cover'] == 1,
    );
  }

  int save(
    String title,
    String note,
    GameDetail detail,
    GameRun run, {
    int? id,
  }) {
    final db = library.db;
    db.execute('SAVEPOINT save_game');
    try {
      library.save(Medium.game, title, note, id: id);
      final workId = id ?? db.lastInsertRowId;
      db.execute(
        '''
        INSERT INTO game_detail(work_id,subject,cover,local_cover) VALUES(?,?,?,?)
        ON CONFLICT(work_id) DO UPDATE SET subject=excluded.subject,cover=excluded.cover,local_cover=excluded.local_cover
      ''',
        [
          workId,
          detail.subject == null ? null : jsonEncode(detail.subject!.data),
          detail.cover,
          detail.localCover ? 1 : 0,
        ],
      );
      if (run.number != null ||
          run.status != null ||
          run.platform.trim().isNotEmpty ||
          run.minutes != null ||
          run.note.trim().isNotEmpty) {
        final number =
            run.number ??
            db.select(
                  'SELECT coalesce(max(number),0)+1 n FROM game_run WHERE work_id=?',
                  [workId],
                ).single['n']
                as int;
        db.execute(
          '''
        INSERT INTO game_run(work_id,number,platform,status,minutes,note) VALUES(?,?,?,?,?,?)
        ON CONFLICT(work_id,number) DO UPDATE SET platform=excluded.platform,status=excluded.status,minutes=excluded.minutes,note=excluded.note
      ''',
          [
            workId,
            number,
            run.platform.trim(),
            run.status?.name,
            run.minutes,
            run.note.trim(),
          ],
        );
      }
      db.execute('RELEASE save_game');
      return workId;
    } catch (_) {
      db.execute('ROLLBACK TO save_game');
      db.execute('RELEASE save_game');
      rethrow;
    }
  }
}
