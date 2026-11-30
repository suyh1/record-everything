import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'book_note_store.dart';

Future<bool?> showBookNoteEditor(
  BuildContext context,
  BookNotes store, {
  required int? bookId,
  required bool lockBook,
  required BookNoteKind kind,
  BookNote? note,
  String initialBody = '',
}) {
  final platform = Theme.of(context).platform;
  final mobile =
      platform == TargetPlatform.iOS || platform == TargetPlatform.android;
  final editor = _Editor(
    store: store,
    bookId: bookId,
    lockBook: lockBook,
    kind: kind,
    note: note,
    initialBody: initialBody,
    mobile: mobile,
  );
  if (mobile) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => editor,
    );
  }
  return showDialog<bool>(context: context, builder: (_) => editor);
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.store,
    required this.bookId,
    required this.lockBook,
    required this.kind,
    required this.note,
    required this.initialBody,
    required this.mobile,
  });
  final BookNotes store;
  final int? bookId;
  final bool lockBook;
  final BookNoteKind kind;
  final BookNote? note;
  final String initialBody;
  final bool mobile;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final body = TextEditingController(
    text: widget.note?.body ?? widget.initialBody,
  );
  late final comment = TextEditingController(text: widget.note?.comment);
  late final page = TextEditingController(text: widget.note?.page?.toString());
  late final chapter = TextEditingController(text: widget.note?.chapter);
  late final tags = TextEditingController(text: widget.note?.tags.join('，'));
  late int? bookId =
      widget.note?.bookId ??
      widget.bookId ??
      widget.store.titles.keys.firstOrNull;
  late BookNoteKind kind = widget.note?.kind ?? widget.kind;
  late DateTime date = widget.note?.date ?? DateTime.now();
  late int? rating = widget.note?.rating;
  late bool favorite = widget.note?.favorite ?? false;
  String? error;

  @override
  void dispose() {
    for (final c in [body, comment, page, chapter, tags]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    if (bookId == null) {
      setState(() => error = '请先选择一本书。');
      return;
    }
    final p = int.tryParse(page.text.trim());
    if (page.text.trim().isNotEmpty && (p == null || p < 1)) {
      setState(() => error = '页码须为正整数。');
      return;
    }
    try {
      widget.store.save(
        BookNote(
          id: widget.note?.id,
          bookId: bookId!,
          kind: kind,
          body: body.text,
          comment: comment.text,
          page: p,
          chapter: chapter.text,
          date: date,
          tags: tags.text.split(RegExp(r'[,，、\n]')),
          rating: kind == BookNoteKind.review ? rating : null,
          favorite: favorite,
        ),
      );
      Navigator.pop(context, true);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = '保存失败，请检查所选书籍与可用空间后重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = widget.store.titles;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.lockBook)
          DropdownButtonFormField<int>(
            initialValue: bookId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '书籍'),
            items: [
              for (final e in choices.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(
                    e.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => bookId = v),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final choice in BookNoteKind.values)
              ChoiceChip(
                label: Text(choice.label),
                selected: kind == choice,
                onSelected: (_) => setState(() => kind = choice),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: body,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(
            labelText: kind.label,
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        if (kind == BookNoteKind.review) ...[
          DropdownButtonFormField<int>(
            initialValue: rating ?? 0,
            decoration: const InputDecoration(labelText: '评分'),
            items: [
              const DropdownMenuItem(value: 0, child: Text('未评分')),
              for (var i = 1; i <= 10; i++)
                DropdownMenuItem(value: i, child: Text('${i / 2} 星')),
            ],
            onChanged: (v) => setState(() => rating = v == 0 ? null : v),
          ),
          const SizedBox(height: 12),
        ],
        if (kind == BookNoteKind.excerpt || comment.text.isNotEmpty) ...[
          TextField(
            controller: comment,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '附加想法'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: chapter,
          decoration: const InputDecoration(labelText: '章节或位置'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: page,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: '页码'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: tags,
          decoration: const InputDecoration(
            labelText: '标签',
            hintText: '多个标签用逗号分开',
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(noteDay(date)),
              onPressed: () async {
                final today = DateTime.now();
                final selected = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(date.year < 1000 ? date.year : 1000),
                  lastDate: date.isAfter(today) ? date : today,
                );
                if (selected != null && mounted) {
                  setState(() => date = selected);
                }
              },
            ),
            FilterChip(
              selected: favorite,
              onSelected: (v) => setState(() => favorite = v),
              label: const Text('收藏'),
            ),
          ],
        ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
    final title = Text(widget.note == null ? '写笔记' : '编辑笔记');
    final actions = <Widget>[
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ];
    if (widget.mobile) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DefaultTextStyle(
                  style: Theme.of(context).textTheme.headlineSmall!,
                  child: title,
                ),
                content,
                const SizedBox(height: 12),
                OverflowBar(children: actions),
              ],
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      scrollable: true,
      title: title,
      content: SizedBox(width: 480, child: content),
      actions: actions,
    );
  }
}
