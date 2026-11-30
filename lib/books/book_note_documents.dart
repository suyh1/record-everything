import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'book_note_store.dart';

enum NoteDocument {
  pdf('PDF', 'pdf', 'application/pdf'),
  markdown('Markdown', 'md', 'text/markdown'),
  text('纯文本', 'txt', 'text/plain'),
  html('HTML', 'html', 'text/html'),
  enex('印象笔记 ENEX', 'enex', 'application/xml');

  const NoteDocument(this.label, this.extension, this.mime);
  final String label, extension, mime;
}

String _meta(BookNote n) => [
  n.kind.label,
  noteDay(n.date),
  if (n.location.isNotEmpty) n.location,
  if (n.rating != null) '${n.rating! / 2} / 5 星',
  if (n.favorite) '已收藏',
  ...n.tags.map((s) => '#$s'),
].join(' · ');

String _xml(String s) => const HtmlEscape().convert(
  s.replaceAll(RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f]'), ''),
);
String _lines(String s) => _xml(s).replaceAll('\n', '<br/>');

String exportNotesHtml(List<BookNote> notes) {
  return '''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>读书笔记</title>
<style>body{max-width:44em;margin:auto;padding:2em;background:#faf9f6;color:#202124;font:17px/1.65 system-ui,sans-serif}article{padding:1em 0;border-top:1px solid #bbb}h2{font-size:1.2em}small{color:#56534d}blockquote{margin:1em 0;padding-left:1em;border-left:3px solid #b84024}</style></head>
<body><h1>读书笔记</h1>${notes.map((n) => '<article><h2>《${_xml(n.bookTitle)}》</h2><small>${_xml(_meta(n))}</small><blockquote>${_lines(n.body)}</blockquote>${n.comment.isEmpty ? '' : '<p>想法 · ${_lines(n.comment)}</p>'}</article>').join('\n')}</body></html>''';
}

String _timestamp(DateTime d) =>
    '${d.toUtc().toIso8601String().split('.').first.replaceAll('-', '').replaceAll(':', '')}Z';

String exportNotesEnex(List<BookNote> notes, {DateTime? now}) {
  final out = StringBuffer(
    '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE en-export SYSTEM "http://xml.evernote.com/pub/evernote-export3.dtd">
<en-export export-date="${_timestamp(now ?? DateTime.now())}" application="Record Everything" version="1">''',
  );
  for (final note in notes) {
    final text = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE en-note SYSTEM "http://xml.evernote.com/pub/enml2.dtd">
<en-note><div>${_xml(_meta(note))}</div><div>${_lines(note.body)}</div>${note.comment.isEmpty ? '' : '<div>想法 · ${_lines(note.comment)}</div>'}</en-note>''';
    out.write(
      '<note><title>${_xml('《${note.bookTitle}》 · ${note.kind.label}')}</title>'
      '<content><![CDATA[${text.replaceAll(']]>', ']]]]><![CDATA[>')}]]></content>'
      '<created>${_timestamp(note.date)}</created>',
    );
    for (final tag in note.tags) {
      out.write('<tag>${_xml(tag)}</tag>');
    }
    out.write('</note>');
  }
  out.write('</en-export>');
  return out.toString();
}

// The bundled variable font's default master is Thin. PDF viewers render that
// master directly. A small stroke restores readable print weight while keeping
// real, selectable text and its embedded Unicode map.
class _PrintText extends pw.Text {
  _PrintText(super.value, pw.Font font, this.size, this.ink)
    : super(
        style: pw.TextStyle(
          font: font,
          fontSize: size,
          color: ink,
          renderingMode: PdfTextRenderingMode.fillAndStroke,
          lineSpacing: 3,
        ),
        overflow: pw.TextOverflow.span,
      );

  final double size;
  final PdfColor ink;

  @override
  void paint(pw.Context context) {
    context.canvas
      ..saveContext()
      ..setStrokeColor(ink)
      ..setLineWidth(size * .025);
    super.paint(context);
    context.canvas.restoreContext();
  }
}

Future<Uint8List> exportNotesPdf(
  List<BookNote> notes,
  ByteData fontBytes,
) async {
  final font = pw.Font.ttf(fontBytes);
  final doc = pw.Document(
    title: '读书笔记',
    creator: 'Record Everything',
    theme: pw.ThemeData.withFont(base: font, bold: font),
  );
  final ink = PdfColor.fromInt(0xff202124);
  final accent = PdfColor.fromInt(0xffb84024);
  pw.Text paragraph(String text, double size, {PdfColor? color}) =>
      _PrintText(text, font, size, color ?? ink);
  doc.addPage(
    pw.MultiPage(
      margin: const pw.EdgeInsets.all(46),
      maxPages: 10000,
      pageFormat: PdfPageFormat.a4,
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${c.pageNumber} / ${c.pagesCount}',
          style: pw.TextStyle(font: font, fontSize: 9),
        ),
      ),
      build: (_) => [
        paragraph('读书笔记', 26),
        pw.SizedBox(height: 15),
        for (final n in notes) ...[
          pw.Divider(color: PdfColors.grey500),
          pw.SizedBox(height: 5),
          paragraph('《${n.bookTitle}》', 16),
          paragraph(_meta(n), 9, color: accent),
          pw.SizedBox(height: 8),
          paragraph(n.body, 12),
          if (n.comment.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            paragraph('想法 · ${n.comment}', 11),
          ],
          pw.SizedBox(height: 15),
        ],
      ],
    ),
  );
  return doc.save();
}
