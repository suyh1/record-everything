import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Reads and writes the first worksheet of an Office Open XML workbook.
/// All exported cells are literal strings, including ISBNs and user notes.
class BookSpreadsheet {
  static const _sheetNamespace =
      'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _relationships =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  static const _office =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  static Uint8List encode(List<List<String>> rows) {
    final sheet = XmlBuilder();
    sheet.element(
      'worksheet',
      attributes: {'xmlns': _sheetNamespace},
      nest: () {
        sheet.element(
          'sheetData',
          nest: () {
            for (var i = 0; i < rows.length; i++) {
              sheet.element(
                'row',
                attributes: {'r': '${i + 1}'},
                nest: () {
                  for (var j = 0; j < rows[i].length; j++) {
                    final value = rows[i][j];
                    if (value.isEmpty) continue;
                    sheet.element(
                      'c',
                      attributes: {
                        'r': '${_columnName(j)}${i + 1}',
                        't': 'inlineStr',
                      },
                      nest: () {
                        sheet.element(
                          'is',
                          nest: () => sheet.element(
                            't',
                            attributes: {'xml:space': 'preserve'},
                            nest: value.replaceAll(
                              RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'),
                              '',
                            ),
                          ),
                        );
                      },
                    );
                  }
                },
              );
            }
          },
        );
      },
    );
    final archive = Archive();
    void add(String name, String content) =>
        archive.addFile(ArchiveFile.string(name, content));
    add(
      '[Content_Types].xml',
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    );
    add(
      '_rels/.rels',
      '<Relationships xmlns="$_relationships"><Relationship Id="rId1" Type="$_office/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    );
    add(
      'xl/workbook.xml',
      '<workbook xmlns="$_sheetNamespace" xmlns:r="$_office"><sheets><sheet name="书单" sheetId="1" r:id="rId1"/></sheets></workbook>',
    );
    add(
      'xl/_rels/workbook.xml.rels',
      '<Relationships xmlns="$_relationships"><Relationship Id="rId1" Type="$_office/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    );
    add('xl/worksheets/sheet1.xml', sheet.buildDocument().toXmlString());
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _columnName(int index) {
    var column = index + 1;
    var name = '';
    while (column > 0) {
      column--;
      name = String.fromCharCode(65 + column % 26) + name;
      column ~/= 26;
    }
    return name;
  }

  static List<List<String>> decode(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    XmlDocument xml(String path) {
      final file = archive.findFile(path);
      if (file == null) throw FormatException('Excel 文件缺少 $path。');
      if (file.size > 48 * 1024 * 1024) {
        throw const FormatException('Excel 工作表过大，请按书单拆分。');
      }
      return XmlDocument.parse(utf8.decode(file.content));
    }

    final book = xml('xl/workbook.xml');
    final sheet = book.findAllElements('sheet', namespaceUri: '*').firstOrNull;
    final relation = sheet?.attributes
        .where((a) => a.name.local == 'id')
        .firstOrNull
        ?.value;
    final rels = xml('xl/_rels/workbook.xml.rels')
        .findAllElements('Relationship', namespaceUri: '*');
    String pathFor(XmlElement relationship) {
      if (relationship.getAttribute('TargetMode') == 'External') {
        throw const FormatException('工作表必须保存在 Excel 文件内。');
      }
      final target = relationship.getAttribute('Target');
      if (target == null || target.isEmpty) {
        throw const FormatException('Excel 工作表路径缺失。');
      }
      final uri = Uri.parse('xl/workbook.xml').resolve(target);
      return uri.path.replaceFirst(RegExp(r'^/'), '');
    }

    final sheetRel = rels
        .where((e) => e.getAttribute('Id') == relation)
        .firstOrNull;
    if (sheetRel == null) throw const FormatException('未找到 Excel 工作表。');
    final stringsRel = rels
        .where(
          (e) => e.getAttribute('Type')?.endsWith('/sharedStrings') == true,
        )
        .firstOrNull;
    String richText(XmlElement node) => node
        .findAllElements('t', namespaceUri: '*')
        .where(
          (e) => !e.ancestors.whereType<XmlElement>().any(
            (p) => p.name.local == 'rPh',
          ),
        )
        .map((e) => e.innerText)
        .join();
    final strings = stringsRel == null
        ? <String>[]
        : xml(pathFor(stringsRel))
              .findAllElements('si', namespaceUri: '*')
              .map(richText)
              .toList();
    final rows = <List<String>>[];
    for (final row in xml(
      pathFor(sheetRel),
    ).findAllElements('row', namespaceUri: '*')) {
      final values = <String>[];
      for (final cell in row.findElements('c', namespaceUri: '*')) {
        final reference = cell.getAttribute('r');
        var index = values.length;
        if (reference != null) {
          final letters = RegExp(r'^[A-Z]+').firstMatch(reference)?.group(0);
          if (letters == null) throw const FormatException('Excel 单元格地址无效。');
          index = 0;
          for (final ch in letters.codeUnits) {
            index = index * 26 + ch - 64;
          }
          index--;
        }
        if (index > 16383) throw const FormatException('Excel 列超出范围。');
        while (values.length <= index) {
          values.add('');
        }
        final raw = cell.getElement('v', namespaceUri: '*')?.innerText ?? '';
        final type = cell.getAttribute('t');
        if (type == 's') {
          final i = int.tryParse(raw);
          if (i == null || i < 0 || i >= strings.length) {
            throw const FormatException('Excel 文本索引无效。');
          }
          values[index] = strings[i];
        } else {
          values[index] = type == 'inlineStr' ? richText(cell) : raw;
        }
      }
      rows.add(values);
    }
    return rows;
  }

  static String delimited(List<List<String>> rows, String separator) {
    String quote(String value) => '"${value.replaceAll('"', '""')}"';
    return rows.map((row) => row.map(quote).join(separator)).join('\r\n');
  }

  static List<List<String>> parseText(String text, {String? separator}) {
    final source = text.replaceFirst(RegExp(r'^\uFEFF'), '');
    final header = source
        .split(RegExp('[\n\r]+'))
        .map((line) => line.trim())
        .where((line) => line.contains('\t') || line.contains(','))
        .firstOrNull;
    final delimiter =
        separator ?? (header != null && header.contains('\t') ? '\t' : ',');
    final rows = <List<String>>[];
    var row = <String>[];
    var value = StringBuffer();
    var quoted = false;
    for (var i = 0; i < source.length; i++) {
      final c = source[i];
      if (c == '"' && (quoted || value.isEmpty)) {
        if (quoted && i + 1 < source.length && source[i + 1] == '"') {
          value.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (!quoted && c == delimiter) {
        row.add(value.toString());
        value = StringBuffer();
      } else if (!quoted && (c == '\n' || c == '\r')) {
        if (c == '\r' && i + 1 < source.length && source[i + 1] == '\n') i++;
        row.add(value.toString());
        rows.add(row);
        row = [];
        value = StringBuffer();
      } else {
        value.write(c);
      }
    }
    if (quoted) throw const FormatException('文本书单的双引号未闭合。');
    if (value.isNotEmpty || row.isNotEmpty) {
      row.add(value.toString());
      rows.add(row);
    }
    return rows;
  }
}
