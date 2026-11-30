import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'book_backup.dart';
import 'book_list_transfer.dart';
import 'book_spreadsheet.dart';
import 'book_store.dart';

Future<void> showBookTransfer(BuildContext context, BookStore store) async {
  final mobile = switch (Theme.of(context).platform) {
    TargetPlatform.iOS ||
    TargetPlatform.android ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };
  if (mobile) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .88,
        child: _Transfer(store: store),
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
          child: _Transfer(store: store),
        ),
      ),
    );
  }
}

enum _Format {
  excel(
    'Excel (.xlsx)',
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  csv('CSV (.csv)', 'csv', 'text/csv'),
  tsv('制表符 (.tsv)', 'tsv', 'text/tab-separated-values');

  const _Format(this.label, this.extension, this.mime);
  final String label, extension, mime;
}

class _Transfer extends StatefulWidget {
  const _Transfer({required this.store});
  final BookStore store;
  @override
  State<_Transfer> createState() => _TransferState();
}

class _TransferState extends State<_Transfer> {
  static const _prefix = 'record-everything:books:1:';
  _Format format = _Format.excel;
  bool busy = false;
  bool error = false;
  String message = '';
  final controls = ScrollController();
  late final lists = BookListTransfer(widget.store);

  @override
  void dispose() {
    controls.dispose();
    super.dispose();
  }

  Future<void> run(Future<String?> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = false;
      message = '';
    });
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final result = await action();
      if (mounted) setState(() => message = result ?? '');
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          error = true;
          message = e.message;
        });
      }
    } on StateError catch (e) {
      if (mounted) {
        setState(() {
          error = true;
          message = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = true;
          message = '操作未能完成，请检查文件格式与可用空间后重试。';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String body, String button) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;

  Future<String?> restore(Uint8List bytes) async {
    final backup = BookBackup.read(bytes);
    if (!mounted) return null;
    final accepted = await confirm(
      '恢复书籍备份',
      '将用备份中的 ${backup.bookCount} 本书、${backup.recordCount} 条打卡和 ${backup.noteCount} 条笔记，替换本机的 ${widget.store.books(includeCovers: false).length} 本书及全部阅读数据。书架、目标和计时器也会恢复。影视、游戏及应用设置会保留。',
      '替换书籍数据',
    );
    if (!accepted || !mounted) return null;
    backup.restore(widget.store);
    return '已恢复 ${backup.bookCount} 本书。';
  }

  Future<String?> importTable(List<List<String>> rows) async {
    final preview = lists.preview(rows);
    if (preview.errors.isNotEmpty) {
      throw FormatException(
        '请修正以下内容后重新导入。\n${preview.errors.take(8).join('\n')}${preview.errors.length > 8 ? '\n共 ${preview.errors.length} 处错误' : ''}',
      );
    }
    if (preview.rows.isEmpty) return '没有新书可导入。重复 ${preview.duplicates} 本。';
    final sample = preview.rows.take(6).map((r) => '• ${r['书名']}').join('\n');
    final accepted = await confirm(
      '预览书单',
      '新增 ${preview.rows.length} 本，跳过重复 ${preview.duplicates} 本。\n\n$sample',
      '导入 ${preview.rows.length} 本',
    );
    if (!accepted || !mounted) return null;
    return '已导入 ${lists.importRows(rows)} 本书。';
  }

  String decodeText(Uint8List bytes) {
    if (bytes.length >= 2 &&
        (bytes[0] == 0xff && bytes[1] == 0xfe ||
            bytes[0] == 0xfe && bytes[1] == 0xff)) {
      if (bytes.length.isOdd) throw const FormatException('UTF-16 文本不完整。');
      final view = ByteData.sublistView(bytes);
      return String.fromCharCodes([
        for (var i = 2; i < bytes.length; i += 2)
          view.getUint16(i, bytes[0] == 0xff ? Endian.little : Endian.big),
      ]);
    }
    return utf8.decode(bytes);
  }

  Future<String?> importFile({bool backup = false}) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: backup ? ['zip'] : ['xlsx', 'csv', 'tsv', 'txt'],
    );
    if (files.isEmpty || !mounted) return null;
    final file = files.first;
    final limit = backup ? 128 * 1024 * 1024 : 32 * 1024 * 1024;
    if ((await file.length() ?? 0) > limit) {
      throw FormatException(backup ? '备份文件超过 128 MB 上限。' : '书单文件超过 32 MB 上限。');
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return null;
    if (bytes.length > limit) {
      throw FormatException(backup ? '备份文件超过 128 MB 上限。' : '书单文件超过 32 MB 上限。');
    }
    if (backup) return restore(bytes);
    if (file.extension?.toLowerCase() == 'xlsx') {
      return importTable(BookSpreadsheet.decode(bytes));
    }
    return importTable(BookSpreadsheet.parseText(decodeText(bytes)));
  }

  Future<String?> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return null;
    final text = data?.text?.trimLeft() ?? '';
    if (text.isEmpty) throw const FormatException('剪贴板中没有书单或备份文本。');
    if (text.startsWith(_prefix)) {
      final Uint8List decoded;
      try {
        decoded = base64Decode(text.substring(_prefix.length).trim());
      } on FormatException {
        throw const FormatException('剪贴板中的备份文本不完整或已损坏。');
      }
      return restore(decoded);
    }
    return importTable(BookSpreadsheet.parseText(text));
  }

  Future<String?> export({bool backup = false, bool copy = false}) async {
    final date = DateTime.now().toIso8601String().split('T').first;
    if (copy) {
      final text = backup
          ? '$_prefix${base64Encode(BookBackup.export(widget.store))}'
          : BookSpreadsheet.delimited(lists.exportRows(), '\t');
      if (backup && text.length > 750 * 1024) {
        throw const FormatException('完整备份含封面，体积超出剪贴板上限，请改用「保存备份文件」。');
      }
      await Clipboard.setData(ClipboardData(text: text));
      return backup ? '完整书籍备份已复制。' : '书单已复制，可粘贴到电子表格。';
    }
    final extension = backup ? 'zip' : format.extension;
    final name = '${backup ? '书籍备份' : '书单'}-$date.$extension';
    final bytes = backup
        ? BookBackup.export(widget.store)
        : format == _Format.excel
        ? BookSpreadsheet.encode(lists.exportRows())
        : Uint8List.fromList(
            utf8.encode(
              '\uFEFF${BookSpreadsheet.delimited(lists.exportRows(), format == _Format.csv ? ',' : '\t')}',
            ),
          );
    final uri = await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      mimeType: backup ? 'application/zip' : format.mime,
    );
    return uri == null ? null : '已保存 $name。';
  }

  Widget action(
    IconData icon,
    String text,
    Future<String?> Function() perform,
  ) => ListTile(
    leading: Icon(icon, color: archiveAccent),
    title: Text(text),
    enabled: !busy,
    onTap: () => run(perform),
  );

  @override
  Widget build(BuildContext context) => Material(
    color: archivePaper,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '数据交换',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if (busy && ModalRoute.isCurrentOf(context) == true)
            const LinearProgressIndicator(minHeight: 2),
          if (message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        color: error
                            ? Theme.of(context).colorScheme.error
                            : archiveAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              controller: controls,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Text(
                    '书单',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    '交换书名、作者、ISBN 和阅读状态等资料。支持带中文表头的 Excel、CSV、TSV 及豆瓣书单。',
                  ),
                ),
                action(Icons.file_open_outlined, '选择书单文件', () => importFile()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: DropdownButton<_Format>(
                    value: format,
                    isExpanded: true,
                    items: [
                      for (final f in _Format.values)
                        DropdownMenuItem(value: f, child: Text(f.label)),
                    ],
                    onChanged: busy ? null : (v) => setState(() => format = v!),
                  ),
                ),
                action(Icons.file_download_outlined, '导出书单', () => export()),
                action(Icons.copy_outlined, '复制书单', () => export(copy: true)),
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Text(
                    '完整书籍备份',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text('包括封面、书架、阅读轮次、打卡、书摘、书评、目标和计时器。'),
                ),
                action(
                  Icons.archive_outlined,
                  '保存备份文件',
                  () => export(backup: true),
                ),
                action(
                  Icons.restore,
                  '从文件恢复备份',
                  () => importFile(backup: true),
                ),
                action(
                  Icons.copy_outlined,
                  '复制备份',
                  () => export(backup: true, copy: true),
                ),
                const Divider(),
                action(Icons.content_paste, '从剪贴板导入书单或备份', paste),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
