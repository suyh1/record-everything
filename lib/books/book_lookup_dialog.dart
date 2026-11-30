import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../archive_style.dart';
import 'book_lookup.dart';

Future<BookMatch?> showBookLookup(
  BuildContext context, {
  String initial = '',
  bool searchNow = false,
}) => showDialog<BookMatch>(
  context: context,
  builder: (_) => _LookupDialog(initial: initial, searchNow: searchNow),
);

class _LookupDialog extends StatefulWidget {
  const _LookupDialog({required this.initial, required this.searchNow});
  final String initial;
  final bool searchNow;
  @override
  State<_LookupDialog> createState() => _LookupDialogState();
}

class _LookupDialogState extends State<_LookupDialog> {
  late final _query = TextEditingController(text: widget.initial);
  bool _busy = false;
  List<BookMatch> _matches = [];
  String? _status;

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
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _matches = [];
      _status = null;
    });
    try {
      final matches = await lookupBooks(query);
      if (!mounted) return;
      setState(() {
        _matches = matches;
        if (matches.isEmpty) _status = '没有找到书目。可以更换关键词，或返回手动填写。';
      });
    } catch (_) {
      if (mounted) setState(() => _status = '无法连接 Open Library。可以重试，或返回手动填写。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '通过 Open Library 查询书名、作者或 ISBN。',
                    style: TextStyle(color: archiveMuted),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _query,
                    autofocus: !widget.searchNow,
                    enabled: !_busy,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      labelText: '书名、作者或 ISBN',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy ? null : _search,
                    icon: const Icon(Icons.search),
                    label: Text(_busy ? '正在查询…' : '查询'),
                  ),
                  if (_status != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_status!),
                      ),
                    ),
                  for (final match in _matches)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(match.title),
                      subtitle: Text(
                        [
                          match.author,
                          match.publisher,
                          match.isbn,
                        ].where((s) => s.isNotEmpty).join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(context, match),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<String?> scanBookIsbn(BuildContext context) => Navigator.of(context)
    .push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _Scanner(),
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
