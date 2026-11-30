import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'book_note_documents.dart';
import 'book_note_io.dart';
import 'book_note_store.dart';
import 'book_store.dart';

typedef NoteImportResult = ({int added, int duplicate});

Future<NoteImportResult?> showNoteImport(
  BuildContext context,
  BookNotes store, {
  int? bookId,
  BookStore? books,
}) => Navigator.push<NoteImportResult>(
  context,
  archiveRoute<NoteImportResult>(
    context,
    (_) => _ImportPage(store: store, bookId: bookId, books: books),
  ),
);

class _ImportPage extends StatefulWidget {
  const _ImportPage({
    required this.store,
    required this.bookId,
    required this.books,
  });
  final BookStore? books;
  final BookNotes store;
  final int? bookId;
  @override
  State<_ImportPage> createState() => _ImportState();
}

class _ImportState extends State<_ImportPage> {
  final input = TextEditingController();
  NoteImportFormat format = NoteImportFormat.wechat;
  String? error;
  List<ImportedNote> preview = [];
  Map<String, int?> mapping = {};
  final names = <String, String>{};
  final skip = <int>{};
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> file() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'md'],
      );
      if (files.isEmpty || !mounted) return;
      final picked = files.first;
      const limit = 16 * 1024 * 1024;
      if ((await picked.length() ?? 0) > limit) {
        if (mounted) setState(() => error = '笔记文件超过 16 MB 上限。');
        return;
      }
      final bytes = await picked.readAsBytes();
      if (bytes.length > limit) {
        if (mounted) setState(() => error = '笔记文件超过 16 MB 上限。');
        return;
      }
      final str = decodeNoteFile(bytes);
      if (!mounted) return;
      setState(() {
        input.text = str;
        if (RegExp(r'^={5,}\s*$', multiLine: true).hasMatch(str)) {
          format = NoteImportFormat.kindle;
        }
        preview = [];
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = '无法读取文件，请选择 UTF-8 或 UTF-16 文本，也可直接粘贴。');
      }
    }
  }

  void parse() {
    final data = parseBookNotes(input.text, format);
    final titles = widget.store.titles;
    final sources = data.map((n) => n.sourceTitle).toSet();
    setState(() {
      preview = data;
      skip.clear();
      names.clear();
      for (final name in sources) {
        names[name] = name
            .replaceFirst(RegExp(r'\s*[（(][^()（）]*[)）]\s*$'), '')
            .trim();
      }
      mapping = {
        for (final name in sources)
          name:
              matchSourceBook(name, titles) ??
              (sources.length == 1 && widget.bookId != null
                  ? widget.bookId
                  : null) ??
              (widget.books != null && names[name]!.isNotEmpty ? -1 : null),
      };
      error = data.isEmpty ? '没有识别到笔记。请检查来源及复制内容。' : null;
    });
  }

  bool included(int i) =>
      !skip.contains(i) && mapping[preview[i].sourceTitle] != null;

  void commit() {
    final now = DateTime.now();
    final books = widget.books;
    final destinations = Map<String, int?>.of(mapping);
    final chosen = [
      for (var i = 0; i < preview.length; i++)
        if (included(i)) preview[i],
    ];
    final newBooks = chosen
        .map((n) => n.sourceTitle)
        .where((s) => destinations[s] == -1)
        .toSet();
    if (newBooks.any((s) => names[s]!.trim().isEmpty)) {
      setState(() => error = '请填写要新建的书名。');
      return;
    }
    late NoteImportResult result;
    widget.store.db.execute('SAVEPOINT import_note_books');
    try {
      final created = <String, int>{};
      for (final source in newBooks) {
        final normalized = names[source]!.trim();
        final key = normalized.toLowerCase();
        destinations[source] = created[key] ??= books!.saveBook(
          title: normalized,
          status: BookStatus.idle,
        );
      }
      result = widget.store.importNotes([
        for (final item in chosen)
          item.forBook(destinations[item.sourceTitle]!, now),
      ]);
      widget.store.db.execute('RELEASE import_note_books');
    } catch (_) {
      widget.store.db.execute('ROLLBACK TO import_note_books');
      widget.store.db.execute('RELEASE import_note_books');
      setState(() => error = '导入失败。请检查图书及可用空间后重试。');
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final titles = widget.store.titles;
    final count = preview.indexed.where((pair) => included(pair.$1)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('导入读书笔记')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (preview.isEmpty) ...[
                          DropdownButtonFormField<NoteImportFormat>(
                            initialValue: format,
                            key: ValueKey(format),
                            decoration: const InputDecoration(labelText: '来源'),
                            items: const [
                              DropdownMenuItem(
                                value: NoteImportFormat.wechat,
                                child: Text('微信读书复制文本'),
                              ),
                              DropdownMenuItem(
                                value: NoteImportFormat.kindle,
                                child: Text('Kindle · My Clippings.txt'),
                              ),
                            ],
                            onChanged: (v) => setState(() => format = v!),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            format == NoteImportFormat.wechat
                                ? '从微信读书的笔记页复制包含章节和划线的文本。'
                                : '选取 Kindle 的 documents/My Clippings.txt，或粘贴其中的标注和笔记。',
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: input,
                            minLines: 5,
                            maxLines: 10,
                            decoration: const InputDecoration(
                              labelText: '笔记原文',
                              alignLabelWithHint: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: file,
                                icon: const Icon(Icons.folder_open),
                                label: const Text('选择文本文件'),
                              ),
                              FilledButton(
                                onPressed: parse,
                                child: const Text('预览导入'),
                              ),
                            ],
                          ),
                        ] else ...[
                          Text('已识别 ${preview.length} 条，选择要保存的笔记与目标书籍。'),
                          for (final source in mapping.keys) ...[
                            const SizedBox(height: 12),
                            DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: mapping[source] ?? 0,
                              decoration: InputDecoration(
                                labelText: source.isEmpty ? '目标书籍' : source,
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 0,
                                  child: Text('跳过这本书'),
                                ),
                                if (widget.books != null)
                                  const DropdownMenuItem(
                                    value: -1,
                                    child: Text('新建闲置书籍'),
                                  ),
                                for (final b in titles.entries)
                                  DropdownMenuItem(
                                    value: b.key,
                                    child: Text(
                                      b.value,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => setState(
                                () => mapping[source] = v == 0 ? null : v,
                              ),
                            ),
                            if (mapping[source] == -1)
                              TextFormField(
                                key: ValueKey('new-book-$source'),
                                initialValue: names[source],
                                decoration: const InputDecoration(
                                  labelText: '新建书名',
                                ),
                                onChanged: (v) => names[source] = v,
                              ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              TextButton(
                                onPressed: () => setState(() => preview = []),
                                child: const Text('返回修改'),
                              ),
                              FilledButton(
                                onPressed: count == 0 ? null : commit,
                                child: Text('导入 $count 条'),
                              ),
                            ],
                          ),
                        ],
                        if (error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: preview.length,
                  itemBuilder: (_, i) {
                    final n = preview[i];
                    return CheckboxListTile(
                      value: included(i),
                      onChanged: mapping[n.sourceTitle] == null
                          ? null
                          : (v) => setState(() {
                              if (v == true) {
                                skip.remove(i);
                              } else {
                                skip.add(i);
                              }
                            }),
                      title: Text(
                        n.body,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          n.kind.label,
                          if (n.chapter.isNotEmpty) n.chapter,
                          if (n.page != null) '第 ${n.page} 页',
                          if (n.date != null) noteDay(n.date!),
                          if (n.comment.isNotEmpty) n.comment,
                        ].join(' · '),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _NoteScope { current, book, selected, all }

Future<void> showNoteExport(
  BuildContext context,
  BookNotes store,
  List<BookNote> current, {
  int? bookId,
}) async {
  final titles = store.titles;
  var choice = NoteDocument.pdf;
  var scope = _NoteScope.current;
  var book = bookId ?? titles.keys.firstOrNull;
  final catalog = store.list();
  final selected = <int>{};
  final result =
      await showDialog<
        ({NoteDocument format, List<BookNote> notes, bool copy})
      >(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (_, setState) {
            final notes = switch (scope) {
              _NoteScope.current => current,
              _NoteScope.book =>
                book == null ? <BookNote>[] : store.list(bookId: book),
              _NoteScope.selected =>
                catalog.where((n) => selected.contains(n.id)).toList(),
              _NoteScope.all => catalog,
            };
            return AlertDialog(
              title: const Text('导出笔记'),
              scrollable: true,
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<_NoteScope>(
                      initialValue: scope,
                      decoration: const InputDecoration(labelText: '导出范围'),
                      items: const [
                        DropdownMenuItem(
                          value: _NoteScope.selected,
                          child: Text('逐条勾选'),
                        ),
                        DropdownMenuItem(
                          value: _NoteScope.current,
                          child: Text('当前筛选结果'),
                        ),
                        DropdownMenuItem(
                          value: _NoteScope.book,
                          child: Text('指定书籍'),
                        ),
                        DropdownMenuItem(
                          value: _NoteScope.all,
                          child: Text('全部书籍与笔记'),
                        ),
                      ],
                      onChanged: (v) => setState(() => scope = v!),
                    ),
                    if (scope == _NoteScope.book) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: book,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '要导出的书籍'),
                        items: [
                          for (final e in titles.entries)
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(
                                e.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => book = v),
                      ),
                    ],
                    if (scope == _NoteScope.selected) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 210,
                        child: ListView.builder(
                          itemCount: catalog.length,
                          itemBuilder: (_, i) {
                            final n = catalog[i];
                            return CheckboxListTile(
                              value: selected.contains(n.id),
                              onChanged: (checked) => setState(() {
                                if (checked == true) {
                                  selected.add(n.id!);
                                } else {
                                  selected.remove(n.id);
                                }
                              }),
                              title: Text(
                                n.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  n.bookTitle,
                                  n.location,
                                  noteDay(n.date),
                                ].where((s) => s.isNotEmpty).join(' · '),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<NoteDocument>(
                      initialValue: choice,
                      decoration: const InputDecoration(labelText: '文件格式'),
                      items: [
                        for (final doc in NoteDocument.values)
                          DropdownMenuItem(value: doc, child: Text(doc.label)),
                      ],
                      onChanged: (v) => setState(() => choice = v!),
                    ),
                    const SizedBox(height: 12),
                    Text('共 ${notes.length} 条笔记'),
                    if (choice == NoteDocument.enex)
                      const Text('可在支持 ENEX 的笔记应用中导入。'),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                if (choice == NoteDocument.markdown ||
                    choice == NoteDocument.text)
                  OutlinedButton(
                    onPressed: notes.isEmpty
                        ? null
                        : () => Navigator.pop(dialogContext, (
                            format: choice,
                            notes: notes,
                            copy: true,
                          )),
                    child: const Text('复制'),
                  ),
                FilledButton(
                  onPressed: notes.isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, (
                          format: choice,
                          notes: notes,
                          copy: false,
                        )),
                  child: const Text('保存文件'),
                ),
              ],
            );
          },
        ),
      );
  if (result == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final format = result.format;
    if (result.copy) {
      await Clipboard.setData(
        ClipboardData(
          text: exportBookNotes(
            result.notes,
            markdown: format == NoteDocument.markdown,
          ),
        ),
      );
    } else {
      late Uint8List bytes;
      if (format == NoteDocument.pdf) {
        final font = await rootBundle.load('assets/fonts/NotoSansSC.ttf');
        bytes = await compute(_pdfDocument, (notes: result.notes, font: font));
      } else {
        final text = switch (format) {
          NoteDocument.html => exportNotesHtml(result.notes),
          NoteDocument.enex => exportNotesEnex(result.notes),
          _ => exportBookNotes(
            result.notes,
            markdown: format == NoteDocument.markdown,
          ),
        };
        bytes = Uint8List.fromList(utf8.encode(text));
      }
      final file = await FilePicker.saveFile(
        fileName: '读书笔记.${format.extension}',
        bytes: bytes,
        mimeType: format.mime,
      );
      if (file == null) return;
    }
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.copy ? '笔记已复制。' : '笔记文件已保存。')),
      );
    }
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('导出失败，请重试。')));
    }
  }
}

Future<Uint8List> _pdfDocument(({List<BookNote> notes, ByteData font}) input) =>
    exportNotesPdf(input.notes, input.font);
