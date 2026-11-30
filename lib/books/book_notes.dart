import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'book_note_editor.dart';
import 'book_note_exchange.dart';
import 'book_note_review.dart';
import 'book_note_store.dart';
import 'book_store.dart';

export 'book_note_store.dart' show BookNoteKind;

Future<void> showBookNotes(
  BuildContext context,
  BookStore store, {
  int? bookId,
  BookNoteKind? initialKind,
}) async {
  await Navigator.of(context).push(
    archiveRoute<void>(
      context,
      (_) => _NotesPage(
        books: store,
        notes: BookNotes(store.db),
        bookId: bookId,
        initialKind: initialKind,
      ),
      settings: RouteSettings(
        name: bookId == null ? 'books/notes' : 'books/$bookId/notes',
      ),
    ),
  );
}

class _NotesPage extends StatefulWidget {
  const _NotesPage({
    required this.books,
    required this.notes,
    this.bookId,
    this.initialKind,
  });
  final BookStore books;
  final BookNotes notes;
  final int? bookId;
  final BookNoteKind? initialKind;
  @override
  State<_NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<_NotesPage> {
  late int? bookId = widget.bookId;
  late BookNoteKind? kind = widget.initialKind;
  bool favorites = false;
  String query = '';

  Future<void> edit([BookNote? note]) async {
    final changed = await showBookNoteEditor(
      context,
      widget.notes,
      note: note,
      bookId: bookId,
      kind: kind ?? BookNoteKind.excerpt,
      lockBook: widget.bookId != null,
    );
    if (changed == true && mounted) setState(() {});
  }

  Future<void> remove(BookNote note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除这条${note.kind.label}？'),
        content: Text(note.body, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      widget.notes.remove(note.id!);
      setState(() {});
    } catch (_) {
      _message('删除失败，请重试。');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> handle(String action, List<BookNote> records) async {
    switch (action) {
      case 'import':
        final result = await showNoteImport(
          context,
          widget.notes,
          bookId: bookId,
          books: widget.books,
        );
        if (result != null && mounted) {
          setState(() {});
          _message('已导入 ${result.added} 条，重复 ${result.duplicate} 条。');
        }
      case 'export':
        await showNoteExport(context, widget.notes, records, bookId: bookId);
      case 'daily':
        await showNoteReview(
          context,
          widget.notes,
          bookId: bookId,
          quiz: false,
        );
      case 'quiz':
        await showNoteReview(context, widget.notes, bookId: bookId, quiz: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = widget.notes.titles;
    final records = widget.notes.list(
      bookId: bookId,
      kind: kind,
      query: query,
      favorites: favorites,
    );
    final scope = widget.bookId == null
        ? '读书笔记'
        : titles[widget.bookId] ?? '读书笔记';
    final heading = widget.initialKind == BookNoteKind.review ? '书评' : '笔记';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.bookId == null ? scope : '《$scope》$heading'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '笔记工具',
            onSelected: (value) => handle(value, records),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'import', child: const Text('导入笔记')),
              PopupMenuItem(
                value: 'export',
                enabled: titles.isNotEmpty,
                child: const Text('导出笔记'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: titles.isEmpty
          ? null
          : FloatingActionButton.extended(
              backgroundColor: archiveAccent,
              foregroundColor: Colors.white,
              onPressed: edit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('写笔记'),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: titles.isEmpty
                                  ? null
                                  : () => handle('daily', records),
                              icon: const Icon(Icons.today_outlined),
                              label: const Text('每日回顾'),
                            ),
                            OutlinedButton.icon(
                              onPressed: titles.isEmpty
                                  ? null
                                  : () => handle('quiz', records),
                              icon: const Icon(Icons.quiz_outlined),
                              label: const Text('答题回顾'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          onChanged: (value) => setState(() => query = value),
                          decoration: const InputDecoration(
                            labelText: '搜索笔记',
                            hintText: '书名、正文、章节、日期或标签',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                        if (widget.bookId == null && titles.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          DropdownButtonFormField<int>(
                            initialValue: bookId ?? 0,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: '书籍'),
                            items: [
                              const DropdownMenuItem(
                                value: 0,
                                child: Text('全部书籍'),
                              ),
                              for (final entry in titles.entries)
                                DropdownMenuItem(
                                  value: entry.key,
                                  child: Text(
                                    entry.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) =>
                                setState(() => bookId = v == 0 ? null : v),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final choice in <BookNoteKind?>[
                              null,
                              ...BookNoteKind.values,
                            ])
                              ChoiceChip(
                                label: Text(choice?.label ?? '全部笔记'),
                                selected: kind == choice,
                                onSelected: (_) =>
                                    setState(() => kind = choice),
                              ),
                            FilterChip(
                              label: const Text('仅收藏'),
                              selected: favorites,
                              onSelected: (v) => setState(() => favorites = v),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (records.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        titles.isEmpty
                            ? '先将一本书加入资料库，即可写下第一条笔记。'
                            : query.isNotEmpty || favorites
                            ? '没有符合条件的笔记。'
                            : '这里还没有${kind?.label ?? '笔记'}。',
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                  sliver: SliverList.builder(
                    itemCount: records.length,
                    itemBuilder: (_, i) {
                      final n = records[i];
                      return Column(
                        key: ValueKey(n.id),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Divider(),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.bookId == null
                                          ? '《${n.bookTitle}》'
                                          : n.location.isEmpty
                                          ? n.kind.label
                                          : n.location,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: archiveInk,
                                      ),
                                    ),
                                    Text(
                                      [
                                        n.kind.label,
                                        if (widget.bookId == null &&
                                            n.location.isNotEmpty)
                                          n.location,
                                        noteDay(n.date),
                                      ].join(' · '),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: archiveMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: n.favorite ? '取消收藏' : '收藏',
                                icon: Icon(
                                  n.favorite ? Icons.star : Icons.star_border,
                                ),
                                color: n.favorite ? archiveAccent : null,
                                onPressed: () {
                                  try {
                                    widget.notes.toggleFavorite(n.id!);
                                    setState(() {});
                                  } catch (_) {
                                    _message('收藏状态保存失败，请重试。');
                                  }
                                },
                              ),
                              PopupMenuButton<String>(
                                tooltip: '笔记操作',
                                onSelected: (v) =>
                                    v == 'edit' ? edit(n) : remove(n),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('编辑'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('删除'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          InkWell(
                            onTap: () => edit(n),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: n.kind == BookNoteKind.excerpt
                                          ? const Border(
                                              left: BorderSide(
                                                width: 3,
                                                color: archiveAccent,
                                              ),
                                            )
                                          : null,
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        left: n.kind == BookNoteKind.excerpt
                                            ? 12
                                            : 0,
                                      ),
                                      child: Text(
                                        n.body,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          height: 1.6,
                                          color: archiveInk,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (n.comment.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            '我的想法',
                                            style: TextStyle(
                                              color: archiveMuted,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            n.comment,
                                            style: const TextStyle(
                                              height: 1.55,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (n.tags.isNotEmpty || n.rating != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        [
                                          if (n.rating != null)
                                            '${n.rating! / 2} 星',
                                          ...n.tags.map((s) => '#$s'),
                                        ].join(' · '),
                                        style: const TextStyle(
                                          color: archiveMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
