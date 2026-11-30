import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../archive_motion.dart';
import '../archive_style.dart';
import 'book_lookup.dart';

typedef BookSelection = ({BookMatch book, int? wordCount});

Future<BookSelection?> showBookLookup(
  BuildContext context, {
  String initial = '',
  bool searchNow = false,
  BookRequest? request,
}) => showDialog<BookSelection>(
  context: context,
  builder: (_) =>
      _LookupDialog(initial: initial, searchNow: searchNow, request: request),
);

class _LookupDialog extends StatefulWidget {
  const _LookupDialog({
    required this.initial,
    required this.searchNow,
    this.request,
  });
  final String initial;
  final bool searchNow;
  final BookRequest? request;
  @override
  State<_LookupDialog> createState() => _LookupDialogState();
}

class _LookupDialogState extends State<_LookupDialog> {
  late final _query = TextEditingController(text: widget.initial);
  bool _busy = false;
  List<BookMatch> _matches = [];
  String? _status;
  int _generation = 0;
  BookMatch? _selecting;

  @override
  void initState() {
    super.initState();
    if (widget.searchNow) _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty || _busy) return;
    final ticket = ++_generation;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _matches = [];
      _status = null;
    });
    try {
      final matches = await lookupBooks(
        query,
        request: widget.request,
        onResults: (rows) {
          if (mounted && ticket == _generation && _selecting == null) {
            setState(() => _matches = rows);
          }
        },
      );
      if (!mounted || ticket != _generation || _selecting != null) return;
      setState(() {
        _matches = matches;
        if (matches.isEmpty) _status = '没有找到书目。可以更换关键词，或返回手动填写。';
      });
    } on FormatException catch (e) {
      if (mounted && ticket == _generation) setState(() => _status = e.message);
    } finally {
      if (mounted && ticket == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _select(BookMatch match) async {
    if (_selecting != null) return;
    int? words;
    if (match.qidianId case final id?) {
      setState(() => _selecting = match);
      try {
        words = await qidianWordCount(id, request: widget.request);
      } on Exception {
        // The selected search result is usable without the exact word count.
      }
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, (book: match, wordCount: words));
    }
  }

  Widget _resultTile(BookMatch match) {
    final cover = match.cover;
    const fallback = Center(
      child: Icon(Icons.menu_book_outlined, color: archiveMuted),
    );
    return ListTile(
      key: ObjectKey(match),
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 40,
        height: 56,
        child: cover == null
            ? fallback
            : Image.network(
                cover.toString(),
                headers: bookCoverHeaders(cover),
                cacheWidth: 96,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
      title: Text(match.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              match.author,
              match.source.label,
              match.publisher,
              match.category,
              match.isbn,
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
          if (match.description.isNotEmpty)
            Text(
              match.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      trailing: _selecting == match
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _selecting == null ? () => _select(match) : null,
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 6, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '查找书目',
                    style: TextStyle(
                      fontSize: 22,
                      color: archiveInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '返回手动填写',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              itemCount: 1 + _matches.length,
              findChildIndexCallback: (key) {
                if (key is! ObjectKey) return null;
                final index = _matches.indexOf(key.value as BookMatch);
                return index < 0 ? null : index + 1;
              },
              itemBuilder: (_, i) {
                if (i > 0) return _resultTile(_matches[i - 1]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '按书名或作者搜索起点、微信读书、豆瓣和 Open Library。输入 ISBN 可查 Open Library 的对应版本。',
                      style: TextStyle(color: archiveMuted),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _query,
                      autofocus: !widget.searchNow,
                      enabled: _selecting == null,
                      onChanged: (_) {
                        if (_busy || _matches.isNotEmpty || _status != null) {
                          setState(() {
                            _generation++;
                            _busy = false;
                            _matches = [];
                            _status = null;
                          });
                        }
                      },
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        labelText: '书名、作者或 ISBN',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _busy || _selecting != null ? null : _search,
                      icon: const Icon(Icons.search),
                      label: Text(_busy ? '正在查询…' : '查询'),
                    ),
                    if (_busy && _matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          children: [
                            for (var row = 0; row < 3; row++)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    ArchiveSkeleton(
                                      width: 40,
                                      height: 56,
                                      radius: 2,
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          ArchiveSkeleton(
                                            width: 160,
                                            height: 15,
                                          ),
                                          SizedBox(height: 8),
                                          ArchiveSkeleton(
                                            width: 110,
                                            height: 12,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (_status != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(_status!),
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
  );
}

Future<String?> scanBookIsbn(BuildContext context) => Navigator.of(context)
    .push<String>(
      archiveRoute<String>(
        context,
        (_) => const _Scanner(),
        fullscreenDialog: true,
      ),
    );

class _Scanner extends StatefulWidget {
  const _Scanner();
  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  bool _done = false;
  bool _nonBook = false;

  void _detect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final code in capture.barcodes) {
      final isbn = code.rawValue ?? '';
      if (code.format == BarcodeFormat.ean13 && isValidIsbn(isbn)) {
        _done = true;
        Navigator.pop(context, normalizeIsbn(isbn));
        return;
      }
    }
    if (!_nonBook && capture.barcodes.isNotEmpty) {
      setState(() => _nonBook = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('扫描书籍 ISBN')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: MobileScanner(
              onDetect: _detect,
              tapToFocus: true,
              errorBuilder: (_, _) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('相机不可用。可在系统设置中允许相机，或返回输入 ISBN。'),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              _nonBook ? '请选择以 978 或 979 开头的图书条形码。' : '将书背的 ISBN 条形码对准相机。',
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('返回输入 ISBN'),
          ),
        ],
      ),
    ),
  );
}
