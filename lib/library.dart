import 'package:sqlite3/sqlite3.dart';

enum Medium {
  book('书籍'),
  screen('影视'),
  game('游戏');

  const Medium(this.label);
  final String label;
}

typedef Entry = ({int id, Medium medium, String title, String note});

class Library {
  Library(this.db) {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE IF NOT EXISTS work (
        id INTEGER PRIMARY KEY,
        medium TEXT NOT NULL CHECK (medium IN ('book', 'screen', 'game')),
        title TEXT NOT NULL CHECK (length(trim(title)) > 0),
        note TEXT NOT NULL DEFAULT ''
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS preference (
        key TEXT PRIMARY KEY,
        value INTEGER NOT NULL
      )
    ''');
  }

  final Database db;

  bool get reduceMotion =>
      db
          .select("SELECT value FROM preference WHERE key = 'reduce_motion'")
          .firstOrNull?['value'] ==
      1;

  set reduceMotion(bool value) => db.execute(
    "INSERT INTO preference (key, value) VALUES ('reduce_motion', ?) "
    "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
    [value ? 1 : 0],
  );

  Entry? find(int id) {
    final row = db.select('SELECT * FROM work WHERE id=?', [id]).firstOrNull;
    return row == null ? null : _entry(row);
  }

  Entry _entry(Row row) => (
    id: row['id'] as int,
    medium: Medium.values.byName(row['medium'] as String),
    title: row['title'] as String,
    note: row['note'] as String,
  );

  List<Entry> all() => [
    for (final row in db.select('SELECT * FROM work ORDER BY id DESC'))
      _entry(row),
  ];

  void save(Medium medium, String title, String note, {int? id}) {
    final fields = [medium.name, title.trim(), note.trim()];
    if (id == null) {
      db.execute(
        'INSERT INTO work (medium, title, note) VALUES (?, ?, ?)',
        fields,
      );
    } else {
      db.execute(
        'UPDATE work SET medium = ?, title = ?, note = ? WHERE id = ?',
        [...fields, id],
      );
      if (db.updatedRows == 0) {
        throw StateError('作品不存在。');
      }
    }
  }
}
