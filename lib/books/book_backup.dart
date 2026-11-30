import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/sqlite3.dart';

import '../library.dart';
import 'book_catalog.dart';
import 'book_note_store.dart';
import 'book_stats_data.dart';
import 'book_store.dart';

typedef _Rows = List<Map<String, Object?>>;

/// The manifest describes a book-only snapshot. Covers are independent ZIP
/// members so importing a catalogue never interprets a path from the device.
class BookBackup {
  BookBackup._(this._tables);
  final Map<String, _Rows> _tables;
  static const _names = [
    'work',
    'book_detail',
    'book_round',
    'book_record',
    'book_note',
    'book_timer',
    'book_reading_goal',
    'book_group',
    'book_note_review_state',
  ];
  int get bookCount => _tables['work']!.length;
  int get recordCount => _tables['book_record']!.length;
  int get noteCount => _tables['book_note']!.length;

  static void _prepare(BookStore store) {
    BookCatalog(store);
    ReadingGoals(store);
  }

  static Uint8List export(BookStore store) {
    _prepare(store);
    final tables = <String, _Rows>{};
    final archive = Archive();
    final db = store.db;
    db.execute('SAVEPOINT export_reading_snapshot');
    try {
      for (final table in _names) {
        final where = table == 'work' ? " WHERE medium='book'" : '';
        tables[table] = [
          for (final row in db.select('SELECT * FROM $table$where'))
            Map<String, Object?>.from(row),
        ];
      }
    } finally {
      db.execute('RELEASE export_reading_snapshot');
    }
    for (final detail in tables['book_detail']!) {
      final cover = detail['cover'];
      if (cover is Uint8List) {
        final path = 'covers/${detail['book_id']}.bin';
        archive.addFile(ArchiveFile.bytes(path, cover));
        detail['cover'] = path;
      }
    }
    archive.addFile(
      ArchiveFile.string(
        'manifest.json',
        jsonEncode({
          'format': 'record-everything/books',
          'version': 1,
          'tables': tables,
        }),
      ),
    );
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static const _maxManifestBytes = 64 * 1024 * 1024;
  static const _maxCoverBytes = 16 * 1024 * 1024;
  static const _maxTotalBytes = 256 * 1024 * 1024;

  static BookBackup read(Uint8List bytes) {
    if (bytes.length > _maxTotalBytes) {
      throw const FormatException('备份文件体积过大。');
    }
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final manifest = archive.findFile('manifest.json');
    if (manifest == null) throw const FormatException('ZIP 中缺少本应用的书籍备份清单。');
    if (manifest.size > _maxManifestBytes) {
      throw const FormatException('备份清单体积过大，无法读取。');
    }
    var unpacked = manifest.size;
    final data = jsonDecode(utf8.decode(manifest.content));
    if (data is! Map ||
        data['format'] != 'record-everything/books' ||
        data['version'] != 1 ||
        data['tables'] is! Map) {
      throw const FormatException('无法识别的备份格式或版本。');
    }
    final tables = <String, _Rows>{};
    for (final name in _names) {
      final input = name == 'book_note_review_state'
          ? data['tables'][name] ?? []
          : data['tables'][name];
      if (input is! List) throw FormatException('备份缺少数据表 $name。');
      tables[name] = [];
      for (final row in input) {
        if (row is! Map<String, dynamic>) {
          throw FormatException('$name 中的记录损坏。');
        }
        tables[name]!.add(Map<String, Object?>.from(row));
      }
    }
    for (final detail in tables['book_detail']!) {
      final path = detail['cover'];
      if (path == null) continue;
      if (path != 'covers/${detail['book_id']}.bin') {
        throw const FormatException('封面索引无效。');
      }
      final file = archive.findFile(path as String);
      if (file == null) throw const FormatException('备份的封面文件不完整。');
      if (file.size > _maxCoverBytes ||
          (unpacked += file.size) > _maxTotalBytes) {
        throw const FormatException('备份中的封面体积超出安全上限。');
      }
      detail['cover'] = file.content;
    }
    final result = BookBackup._(tables);
    // Exercise all constraints and the application readers before a restore
    // can be confirmed. Nothing in the user's open library changes in preview.
    final staging = sqlite3.openInMemory();
    try {
      result.restore(BookStore(Library(staging)));
    } finally {
      staging.close();
    }
    return result;
  }

  void restore(BookStore store) {
    _prepare(store);
    final db = store.db;
    db.execute('SAVEPOINT restore_reading_snapshot');
    try {
      final allowed = {
        for (final name in _names)
          name: db
              .select('PRAGMA table_info($name)')
              .map((r) => r['name'] as String)
              .toSet(),
      };
      void insert(String table, Map<String, Object?> row) {
        // Later revisions of version 1 added these nullable or defaulted
        // fields. SQLite supplies their original defaults for older snapshots.
        final added = switch (table) {
          'book_round' => const {'finished_override', 'reverted_finish'},
          'book_record' => const {
            'start_fraction',
            'end_fraction',
            'reverted',
            'estimated',
          },
          _ => const <String>{},
        };
        final expected = allowed[table]!;
        if (!expected.containsAll(row.keys) ||
            !row.keys.toSet().containsAll(expected.difference(added))) {
          throw FormatException('$table 的字段与备份版本不一致。');
        }
        db.execute(
          'INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length, '?').join(',')})',
          row.values.toList(),
        );
      }

      db.execute("DELETE FROM work WHERE medium='book'");
      db.execute('DELETE FROM book_reading_goal');
      db.execute('DELETE FROM book_group');
      db.execute('DELETE FROM book_note_review_state');
      final retained = db
          .select('SELECT id FROM work')
          .map((e) => e['id'] as int)
          .toSet();
      final originals = <int>{};
      for (final row in _tables['work']!) {
        final id = row['id'];
        if (row['medium'] != 'book' ||
            id is! int ||
            id <= 0 ||
            !originals.add(id)) {
          throw const FormatException('备份中存在无效或重复的书籍编号。');
        }
      }
      var next = [...retained, ...originals].fold(0, math.max);
      final ids = {
        for (final id in originals) id: retained.contains(id) ? ++next : id,
      };
      int mapId(Object? id) =>
          ids[id] ?? (throw const FormatException('备份中包含没有对应书籍的记录。'));
      for (final row in _tables['work']!) {
        insert('work', {...row, 'id': mapId(row['id'])});
      }
      // The normal 'new work' triggers created default details and first
      // rounds. Replace just those defaults before inserting the exact snapshot.
      db.execute('DELETE FROM book_detail');
      for (final row in _tables['book_detail']!) {
        insert('book_detail', {...row, 'book_id': mapId(row['book_id'])});
      }
      db.execute('DELETE FROM book_round');
      for (final table in _names.skip(2)) {
        for (final row in _tables[table]!) {
          if (table == 'book_note_review_state') {
            final scope = row['scope'];
            final rawPayload = row['payload'];
            if (scope is! int || rawPayload is! String) {
              throw const FormatException('书摘回顾进度记录损坏。');
            }
            if (scope != 0 && !ids.containsKey(scope)) continue;
            final payload = BookNotes.decodeReviewPayload(rawPayload);
            final bookIds = payload['bookIds'];
            if (bookIds is List) {
              payload['bookIds'] = [
                for (final id in bookIds)
                  if (ids.containsKey(id)) ids[id],
              ];
            }
            insert(table, {
              ...row,
              'scope': scope == 0 ? 0 : mapId(scope),
              'payload': jsonEncode(payload),
            });
            continue;
          }
          insert(table, {
            ...row,
            if (row.containsKey('book_id')) 'book_id': mapId(row['book_id']),
            if (row.containsKey('work_id')) 'work_id': mapId(row['work_id']),
          });
        }
      }
      final restored = store.books(includeCovers: false);
      if (restored.length != bookCount ||
          db
              .select(
                'SELECT 1 FROM book_detail d WHERE NOT EXISTS (SELECT 1 FROM book_round r WHERE r.book_id=d.book_id AND r.number=1) LIMIT 1',
              )
              .isNotEmpty) {
        throw const FormatException('书籍资料或阅读轮次不完整。');
      }
      // Check dates, durations and structured fields consumed by the UI, in
      // addition to the relationships and CHECK constraints enforced by SQLite.
      for (final book in restored) {
        if (book.lastPosition != null &&
            book.lastPosition! <= book.firstPosition) {
          throw const FormatException('书籍的起止位置范围无效。');
        }
        store.rounds(book.id);
        store.progress(book.id);
      }
      for (final record in store.records()) {
        record.spans;
      }
      BookNotes(db).list();
      store.activeTimer;
      db.execute('RELEASE restore_reading_snapshot');
    } catch (_) {
      db.execute('ROLLBACK TO restore_reading_snapshot');
      db.execute('RELEASE restore_reading_snapshot');
      rethrow;
    }
  }
}
