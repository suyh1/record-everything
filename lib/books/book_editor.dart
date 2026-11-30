import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../archive_style.dart';
import 'book_cover.dart';
import 'book_lookup.dart';
import 'book_lookup_dialog.dart';
import 'book_store.dart';

Future<int?> showBookEditor(
  BuildContext context,
  BookStore store, {
  int? bookId,
  BookRequest? bookRequest,
}) {
  final mobile = switch (Theme.of(context).platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };
  final book = bookId == null ? null : store.book(bookId);
  final form = _BookEditor(
    store: store,
    book: book,
    mobile: mobile,
    bookRequest: bookRequest,
  );
  if (mobile) {
    return Navigator.of(context).push<int>(
      archiveRoute<int>(context, (_) => form, fullscreenDialog: true),
    );
  }
  return showDialog<int>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      backgroundColor: archivePaper,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 760),
        child: form,
      ),
    ),
  );
}

enum _Field {
  title('书名'),
  author('作者'),
  isbn('ISBN'),
  publisher('出版社'),
  totalPages('总页数或末页页码'),
  totalLocations('总位置数或末尾位置'),
  startPage('起始页码或位置'),
  wordCount('总字数'),
  category('分类'),
  shelf('书架'),
  tags('标签'),
  source('来源'),
  series('套装书名'),
  note('备注');

  const _Field(this.label);
  final String label;
}

class _BookEditor extends StatefulWidget {
  const _BookEditor({
    required this.store,
    required this.book,
    required this.mobile,
    this.bookRequest,
  });
  final BookStore store;
  final Book? book;
  final bool mobile;
  final BookRequest? bookRequest;
  @override
  State<_BookEditor> createState() => _BookEditorState();
}

class _BookEditorState extends State<_BookEditor> {
  final _formKey = GlobalKey<FormState>();
  final _titleKey = GlobalKey();
  late final Map<_Field, TextEditingController> _fields;
  late BookStatus _status;
  late BookUnit _unit;
  Uint8List? _cover;
  Uri? _remoteCover;
  Uri? _appliedCover;
  bool _loadingCover = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    final b = widget.book;
    final values = {
      _Field.title: b?.title,
      _Field.author: b?.author,
      _Field.isbn: b?.isbn,
      _Field.publisher: b?.publisher,
      _Field.totalPages: b?.totalPages?.toString(),
      _Field.totalLocations: b?.totalLocations?.toString(),
      _Field.startPage: b == null || b.startPage == 0
          ? ''
          : b.startPage.toString(),
      _Field.wordCount: b?.wordCount?.toString(),
      _Field.category: b?.category,
      _Field.shelf: b?.shelf,
      _Field.tags: b?.tags.join('、'),
      _Field.source: b?.source,
      _Field.series: b?.series,
      _Field.note: b?.note,
    };
    _fields = {
      for (final field in _Field.values)
        field: TextEditingController(text: values[field]),
    };
    _status = b?.status ?? BookStatus.reading;
    _unit = b?.unit ?? BookUnit.pages;
    _cover = b?.cover;
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  String _value(_Field field) => _fields[field]!.text.trim();
  int? _number(_Field field) => int.tryParse(_value(field));

  Future<void> _lookup({String? isbn}) async {
    if (_loadingCover) return;
    final initial =
        isbn ??
        [
          _value(_Field.isbn),
          _value(_Field.title),
          _value(_Field.author),
        ].where((s) => s.isNotEmpty).firstOrNull ??
        '';
    final selection = await showBookLookup(
      context,
      initial: initial,
      searchNow: isbn != null,
      request: widget.bookRequest,
    );
    if (selection == null || !mounted) return;
    final match = selection.book;
    final values = {
      _Field.title: match.title,
      _Field.author: match.author,
      _Field.publisher: match.publisher,
      _Field.isbn: match.isbn,
      _Field.totalPages: match.pages?.toString() ?? '',
      _Field.wordCount: selection.wordCount?.toString() ?? '',
      if (_value(_Field.category).isEmpty) _Field.category: match.category,
    };
    for (final entry in values.entries) {
      if (entry.value.isNotEmpty) _fields[entry.key]!.text = entry.value;
    }
    setState(() {
      if (_appliedCover != null && _appliedCover != match.cover) {
        _cover = null;
        _appliedCover = null;
      }
      _remoteCover = match.cover;
      _message = match.cover == null ? '书目已填入，此版本未提供封面。' : '书目已填入，可核对后保存。';
    });
    if (_cover == null && match.cover != null) await _loadCover(remote: true);
  }

  Future<void> _scan() async {
    final isbn = await scanBookIsbn(context);
    if (isbn == null || !mounted) return;
    _fields[_Field.isbn]!.text = isbn;
    await _lookup(isbn: isbn);
  }

  Future<void> _loadCover({bool remote = false}) async {
    if (_loadingCover) return;
    final url = remote ? _remoteCover : null;
    setState(() {
      _loadingCover = true;
      _message = remote ? '正在获取书目封面…' : null;
    });
    try {
      final bytes = url != null
          ? await resizeBookCover(
              await fetchBookCover(url, request: widget.bookRequest),
            )
          : await chooseBookCover();
      if (mounted && bytes != null) {
        setState(() {
          _cover = bytes;
          _appliedCover = url;
          _message = remote ? '书目封面已就绪，保存后可离线查看。' : null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _message = remote
              ? '书目封面获取失败，可重试或先保存书目。'
              : e is FormatException
              ? e.message
              : '无法读取图片，请重新选择。',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingCover = false);
    }
  }

  void _save() {
    if (_loadingCover) return;
    if (!_formKey.currentState!.validate()) {
      setState(() => _message = '请检查标记的字段。');
      if (_value(_Field.title).isEmpty && _titleKey.currentContext != null) {
        Scrollable.ensureVisible(_titleKey.currentContext!);
      }
      return;
    }
    try {
      final id = widget.store.saveBook(
        id: widget.book?.id,
        title: _value(_Field.title),
        author: _value(_Field.author),
        note: _value(_Field.note),
        isbn: normalizeIsbn(_value(_Field.isbn)),
        publisher: _value(_Field.publisher),
        totalPages: _number(_Field.totalPages),
        totalLocations: _number(_Field.totalLocations),
        startPage: _number(_Field.startPage) ?? 0,
        wordCount: _number(_Field.wordCount),
        status: _status,
        unit: _unit,
        category: _value(_Field.category),
        shelf: _value(_Field.shelf),
        tags: _value(_Field.tags)
            .split(RegExp(r'[、,，;；\n]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList(),
        source: _value(_Field.source),
        series: _value(_Field.series),
        cover: _cover,
      );
      Navigator.of(context).pop(id);
    } on SqliteException {
      setState(() => _message = '保存失败，请检查本机可用空间后重试。');
    } on FormatException catch (e) {
      setState(() => _message = e.message);
    } on ArgumentError catch (e) {
      setState(() => _message = e.message?.toString() ?? '请检查阅读进度参数。');
    } on StateError catch (e) {
      setState(() => _message = e.message);
    }
  }

  Widget _input(
    _Field field, {
    String? hint,
    bool number = false,
    bool multiline = false,
  }) => Padding(
    key: field == _Field.title ? _titleKey : null,
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey('book-${field.name}'),
      controller: _fields[field],
      autofocus: !widget.mobile && field == _Field.title,
      minLines: multiline ? 2 : 1,
      maxLines: multiline ? 5 : 1,
      keyboardType: number ? TextInputType.number : null,
      textInputAction: field == _Field.isbn
          ? TextInputAction.search
          : multiline
          ? TextInputAction.newline
          : TextInputAction.next,
      onFieldSubmitted: field != _Field.isbn
          ? null
          : (value) {
              if (isValidIsbn(value)) {
                _lookup(isbn: normalizeIsbn(value));
              } else if (value.trim().isNotEmpty) {
                setState(() => _message = '请核对 10 位或 13 位 ISBN。');
              }
            },
      decoration: InputDecoration(
        labelText: field.label,
        hintText: hint,
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: archiveSurface,
      ),
      validator: (raw) {
        final value = raw?.trim() ?? '';
        if (field == _Field.title && value.isEmpty) return '请输入书名。';
        if (value.isEmpty) return null;
        if (field == _Field.isbn &&
            value != widget.book?.isbn &&
            !isValidIsbn(value)) {
          return '请核对 10 位或 13 位 ISBN。';
        }
        if (number) {
          final n = int.tryParse(value);
          if (n == null || n < (field == _Field.startPage ? 0 : 1)) {
            return '请输入有效整数。';
          }
          if (field == _Field.startPage && _unit != BookUnit.percent) {
            final end = _number(
              _unit == BookUnit.pages
                  ? _Field.totalPages
                  : _Field.totalLocations,
            );
            if (end != null && n >= end) return '起始位置必须小于结束位置。';
          }
        }
        return null;
      },
    ),
  );

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 12),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: archiveInk,
        ),
      ),
    ),
  );

  Widget _pair(Widget left, Widget right) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < 490 ||
          MediaQuery.textScalerOf(context).scale(16) > 24) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, right],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      );
    },
  );

  Widget _choices<T>(
    String label,
    List<T> values,
    T current,
    String Function(T) name,
    ValueChanged<T> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: archiveMuted)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(name(v)),
                selected: current == v,
                onSelected: (_) => change(v),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = widget.book == null ? '添加书籍' : '编辑书籍';
    final content = Material(
      color: archivePaper,
      child: Column(
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: archiveLine)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(widget.mobile ? 2 : 14, 5, 8, 5),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '取消',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(widget.mobile ? Icons.arrow_back : Icons.close),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: widget.mobile ? 22 : 24,
                        fontWeight: FontWeight.w700,
                        color: archiveInk,
                      ),
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('save-book'),
                    onPressed: _loadingCover ? null : _save,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ),
          ),
          if (_message != null)
            Semantics(
              liveRegion: true,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(_message!),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                widget.mobile ? 16 : 24,
                8,
                widget.mobile ? 16 : 24,
                24,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _loadingCover ? null : _lookup,
                          icon: const Icon(Icons.search),
                          label: const Text('查找书目'),
                        ),
                        if (Theme.of(context).platform ==
                            TargetPlatform.android)
                          OutlinedButton.icon(
                            onPressed: _loadingCover ? null : _scan,
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('扫描 ISBN'),
                          ),
                      ],
                    ),
                    _heading('书目资料'),
                    _input(_Field.title),
                    _pair(_input(_Field.author), _input(_Field.publisher)),
                    _input(_Field.isbn, hint: '可用扫码枪录入，回车在线查询'),
                    _pair(
                      _input(_Field.totalPages, number: true),
                      _input(_Field.wordCount, number: true),
                    ),
                    _heading('封面'),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_cover case final bytes?)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image.memory(
                              bytes,
                              width: 64,
                              height: 84,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        TextButton.icon(
                          onPressed: _loadingCover ? null : () => _loadCover(),
                          icon: const Icon(Icons.image_outlined),
                          label: Text(
                            _loadingCover
                                ? '读取中…'
                                : _cover == null
                                ? '选择本地图片'
                                : '更换图片',
                          ),
                        ),
                        if (_cover != null)
                          TextButton(
                            onPressed: _loadingCover
                                ? null
                                : () => setState(() {
                                    _cover = null;
                                    _appliedCover = null;
                                    _message = null;
                                  }),
                            child: const Text('移除封面'),
                          ),
                        if (_remoteCover != null &&
                            _remoteCover != _appliedCover)
                          TextButton(
                            onPressed: _loadingCover
                                ? null
                                : () => _loadCover(remote: true),
                            child: const Text('使用书目封面'),
                          ),
                      ],
                    ),
                    _heading('阅读信息'),
                    _choices(
                      '阅读状态',
                      BookStatus.values,
                      _status,
                      (v) => v.label,
                      (v) => setState(() => _status = v),
                    ),
                    _choices(
                      '进度单位',
                      BookUnit.values,
                      _unit,
                      (v) => v.label,
                      (v) => setState(() => _unit = v),
                    ),
                    if (_unit != BookUnit.percent)
                      _input(_Field.startPage, number: true, hint: '默认从 0 开始'),
                    if (_unit == BookUnit.location)
                      _input(_Field.totalLocations, number: true),
                    _heading('整理'),
                    _pair(_input(_Field.category), _input(_Field.shelf)),
                    _input(_Field.tags, hint: '多个标签用顿号或逗号分隔'),
                    _pair(_input(_Field.source), _input(_Field.series)),
                    _input(_Field.note, multiline: true),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: widget.mobile ? Scaffold(body: SafeArea(child: content)) : content,
    );
  }
}
