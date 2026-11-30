import 'dart:convert';
import 'dart:typed_data';

import 'book_note_store.dart';

enum NoteImportFormat { kindle, wechat }

class ImportedNote {
  const ImportedNote(
    this.sourceTitle,
    this.kind,
    this.body, {
    this.comment = '',
    this.page,
    this.chapter = '',
    this.date,
  });

  final String sourceTitle;
  final BookNoteKind kind;
  final String body;
  final String comment;
  final int? page;
  final String chapter;
  final DateTime? date;

  BookNote forBook(int id, DateTime fallbackDate) => BookNote(
    bookId: id,
    kind: kind,
    body: body,
    comment: comment,
    page: page,
    chapter: chapter,
    date: date ?? fallbackDate,
  );
}

String decodeNoteFile(Uint8List data) {
  if (data.length >= 2 &&
      (data[0] == 0xff && data[1] == 0xfe ||
          data[0] == 0xfe && data[1] == 0xff)) {
    if (data.length.isOdd) throw const FormatException('UTF-16 文件不完整。');
    final endian = data[0] == 0xff ? Endian.little : Endian.big;
    final bytes = ByteData.sublistView(data);
    return String.fromCharCodes([
      for (var i = 2; i < data.length; i += 2) bytes.getUint16(i, endian),
    ]);
  }
  return utf8.decode(data);
}

List<ImportedNote> parseBookNotes(String input, NoteImportFormat format) {
  final text = input
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\uFEFF', '')
      .trim();
  if (text.isEmpty) return [];
  return format == NoteImportFormat.kindle ? _kindle(text) : _wechat(text);
}

List<ImportedNote> _kindle(String input) {
  final result = <ImportedNote>[];
  for (final block in input.split(RegExp(r'^={5,}[ \t]*$', multiLine: true))) {
    final lines = block.trim().split('\n');
    if (lines.length < 3) continue;
    final header = lines[1].trim();
    final thought = RegExp(
      r'笔记|筆記|\bnote\b',
      caseSensitive: false,
    ).hasMatch(header);
    if (!thought &&
        !RegExp(
          r'标注|標註|标记|標記|高亮|画线|划线|螢光標示|\bhighlight\b',
          caseSensitive: false,
        ).hasMatch(header)) {
      continue;
    }
    final body = lines.skip(2).join('\n').trim();
    if (body.isEmpty) continue;
    final page = RegExp(
      r'(?:page\s*|第\s*)(\d+)(?:\s*页|\s*頁)?',
      caseSensitive: false,
    ).firstMatch(header);
    final loc = RegExp(
      r'(?:location|loc\.|位置)[\s：:#]*(\d+(?:\s*[-–]\s*\d+)?)',
      caseSensitive: false,
    ).firstMatch(header);
    final parsedPage = page == null ? null : int.tryParse(page.group(1)!);
    final title = lines.first.trim();
    result.add(
      ImportedNote(
        title,
        thought ? BookNoteKind.thought : BookNoteKind.excerpt,
        body,
        page: parsedPage != null && parsedPage > 0 ? parsedPage : null,
        chapter: loc == null ? '' : '位置 ${loc.group(1)}',
        date: _parseDate(header),
      ),
    );
  }
  return result;
}

DateTime? _parseDate(String text) {
  final digits = RegExp(r'(\d{4})[-/年.](\d{1,2})[-/月.](\d{1,2})')
      .firstMatch(text);
  int? year;
  int? month;
  int? day;
  if (digits != null) {
    year = int.parse(digits.group(1)!);
    month = int.parse(digits.group(2)!);
    day = int.parse(digits.group(3)!);
  } else {
    const names = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
    ];
    final mdy = RegExp(
      r'\b([a-z]+)\s+(\d{1,2}),?\s+(\d{4})\b',
      caseSensitive: false,
    ).firstMatch(text);
    final dmy = mdy != null
        ? null
        : RegExp(
            r'\b(\d{1,2})\s+([a-z]+),?\s+(\d{4})\b',
            caseSensitive: false,
          ).firstMatch(text);
    if (mdy != null) {
      month = names.indexOf(mdy.group(1)!.toLowerCase()) + 1;
      day = int.parse(mdy.group(2)!);
      year = int.parse(mdy.group(3)!);
    } else if (dmy != null) {
      day = int.parse(dmy.group(1)!);
      month = names.indexOf(dmy.group(2)!.toLowerCase()) + 1;
      year = int.parse(dmy.group(3)!);
    }
  }
  if (year == null || month == null || day == null) return null;
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

List<ImportedNote> _wechat(String text) {
  final lines = text.split('\n');
  final result = <ImportedNote>[];
  var title = '';
  // Some WeRead versions omit the book-title brackets but include the author
  // and the number of notes before the first chapter.
  final header = lines
      .takeWhile((s) => !s.trimLeft().startsWith('◆'))
      .take(6)
      .toList();
  if (header.any((s) => RegExp(r'^\s*\d+\s*(?:个|条)\s*笔记').hasMatch(s)) &&
      header.isNotEmpty &&
      !header.first.startsWith('《')) {
    title = header.first.trim();
  }
  var chapter = '';
  DateTime? date;
  var kind = BookNoteKind.excerpt;
  var pendingThought = false;
  var collecting = false;
  var previousMarkdownQuote = false;
  final body = <String>[];
  final thoughts = <String>[];
  void flush() {
    final excerpt = body.join('\n').trim();
    final comment = thoughts.join('\n').trim();
    if (excerpt.isNotEmpty || comment.isNotEmpty) {
      result.add(
        ImportedNote(
          title,
          kind,
          excerpt.isEmpty ? comment : excerpt,
          comment: excerpt.isEmpty ? '' : comment,
          chapter: chapter,
          date: date,
        ),
      );
    }
    body.clear();
    thoughts.clear();
    collecting = false;
    previousMarkdownQuote = false;
    pendingThought = false;
    date = null;
    kind = BookNoteKind.excerpt;
  }

  for (final line in lines) {
    final content = line.trim();
    final markdownQuote = content == '>' || content.startsWith('> ');
    if (!markdownQuote) previousMarkdownQuote = false;
    final name = RegExp(r'^《(.+?)》$').firstMatch(content);
    if (name != null && !collecting) {
      title = name.group(1)!;
      continue;
    }
    if (RegExp(r'^(?:--\s*)?(?:来自)?微信读书\s*$').hasMatch(content)) {
      flush();
      continue;
    }
    if (content.startsWith('◆') || content.startsWith('## ')) {
      flush();
      final heading = content.replaceFirst(RegExp(r'^(?:◆|##)\s*'), '');
      if (heading.contains('发表想法') || heading.contains('发表了想法')) {
        date = _parseDate(heading);
        collecting = true;
        pendingThought = true;
        kind = BookNoteKind.thought;
      } else {
        chapter = heading;
      }
      continue;
    }
    if (pendingThought &&
        (content.startsWith('原文：') || content.startsWith('原文:'))) {
      pendingThought = false;
      kind = BookNoteKind.excerpt;
      body.add(content.substring(3).trim());
      continue;
    }
    if (content.startsWith('>>') || markdownQuote) {
      if (!markdownQuote || !previousMarkdownQuote) flush();
      collecting = true;
      body.add(content.replaceFirst(RegExp(r'^>+\s*'), ''));
      previousMarkdownQuote = markdownQuote;
      continue;
    }
    if (collecting) (pendingThought ? thoughts : body).add(line.trimRight());
  }
  flush();
  return result;
}

int? matchSourceBook(String title, Map<int, String> books) {
  String key(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[《》\s]'), '').trim();
  final full = key(title);
  final exact = books.entries.where((b) => key(b.value) == full).toList();
  if (exact.length == 1) return exact.single.key;
  final plain = key(title.replaceFirst(RegExp(r'\s*[（(][^()（）]*[)）]\s*$'), ''));
  final matches = books.entries.where((b) => key(b.value) == plain).toList();
  return matches.length == 1 ? matches.single.key : null;
}

String exportBookNotes(Iterable<BookNote> notes, {required bool markdown}) {
  final groups = <int, List<BookNote>>{};
  for (final note in notes) {
    (groups[note.bookId] ??= []).add(note);
  }
  final out = StringBuffer();
  for (final group in groups.values) {
    out.writeln('${markdown ? '# ' : ''}《${group.first.bookTitle}》');
    for (final note in group) {
      out.writeln();
      out.writeln(
        '${markdown ? '## ' : ''}${note.kind.label} · ${noteDay(note.date)}',
      );
      if (note.location.isNotEmpty) out.writeln(note.location);
      if (note.rating != null) out.writeln('评分 ${note.rating! / 2} / 5');
      if (note.favorite) out.writeln('已收藏');
      if (note.tags.isNotEmpty) {
        out.writeln(note.tags.map((s) => '#$s').join(' '));
      }
      out.writeln();
      out.writeln(
        markdown && note.kind == BookNoteKind.excerpt
            ? note.body.split('\n').map((s) => '> $s').join('\n')
            : note.body,
      );
      if (note.comment.isNotEmpty) {
        out.writeln();
        out.writeln('想法：${note.comment}');
      }
    }
    out.writeln();
  }
  return out.toString();
}
