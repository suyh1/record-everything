import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'book_detail.dart';
import 'book_editor.dart';
import 'book_note_editor.dart';
import 'book_note_store.dart';
import 'book_store.dart';

const _channel = MethodChannel('record_everything/book_overlay');
bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class BookOverlayHost extends StatefulWidget {
  const BookOverlayHost({
    super.key,
    required this.store,
    required this.child,
    required this.onChange,
  });
  final BookStore store;
  final VoidCallback onChange;
  final Widget child;

  @override
  State<BookOverlayHost> createState() => _BookOverlayHostState();
}

class _BookOverlayHostState extends State<BookOverlayHost>
    with WidgetsBindingObserver {
  bool _draining = false;
  bool _again = false;
  final _timerPages = <int>{};
  late final bool _enabled = _android;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pending') unawaited(_drain());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_drain());
  }

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  Future<void> _drain() async {
    if (!mounted || !_foreground) return;
    if (_draining) {
      _again = true;
      return;
    }
    _draining = true;
    try {
      while (mounted && _foreground) {
        final next = await _channel.invokeMapMethod<String, dynamic>('take');
        if (!mounted || next == null) break;
        await _open(next);
      }
    } on MissingPluginException {
      // No bridge in the Flutter test host.
    } on PlatformException {
      if (mounted) _notice('无法接收阅读操作，请从书籍详情打开。');
    } finally {
      _draining = false;
      if (_again) {
        _again = false;
        unawaited(_drain());
      }
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(Map<String, dynamic> next) async {
    final action = next['action'];
    if (!{'share', 'timer', 'excerpt'}.contains(action)) return;
    final store = widget.store;
    final notes = BookNotes(store.db);
    var bookId = next['bookId'] as int?;
    if (!notes.titles.containsKey(bookId)) bookId = null;
    if (action == 'timer') {
      if (bookId == null) {
        _notice('这本书已从馆藏移除。');
        return;
      }
      try {
        final active = store.activeTimer;
        if (active == null || active.bookId == bookId) {
          store.startTimer(bookId);
          widget.onChange();
        } else {
          _notice('另一本书正在计时，请先结束该次阅读。');
        }
      } on StateError catch (e) {
        _notice(e.message);
      }
      if (_timerPages.add(bookId)) unawaited(_showTimer(bookId));
      return;
    }
    String? body = action == 'share'
        ? next['text'] as String?
        : await _askPaste();
    if (!mounted || body == null) return;
    if (notes.titles.isEmpty) {
      final create = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('先添加一本书'),
          content: const Text('书摘需要归到一本书。添加后可以继续编辑这段文字。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('添加书籍'),
            ),
          ],
        ),
      );
      if (create != true || !mounted) return;
      bookId = await showBookEditor(context, store);
      if (bookId == null || !mounted) return;
      widget.onChange();
    }
    await showBookNoteEditor(
      context,
      notes,
      bookId: bookId,
      lockBook: action == 'excerpt' && bookId != null,
      kind: BookNoteKind.excerpt,
      initialBody: body,
    );
    if (mounted) widget.onChange();
  }

  Future<void> _showTimer(int bookId) async {
    try {
      await showBookDetail(context, widget.store, bookId);
    } finally {
      _timerPages.remove(bookId);
      if (mounted) widget.onChange();
    }
  }

  Future<String?> _askPaste() async {
    final paste = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('记一条书摘'),
        content: const Text('可手动填写，也可以把刚复制的文本带入草稿。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('手动填写'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('粘贴并编辑'),
          ),
        ],
      ),
    );
    if (paste == null || !mounted) return null;
    if (!paste || !_foreground) return '';
    try {
      // The foreground dialog button is the sole clipboard read in this flow.
      return (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } on PlatformException {
      if (mounted) _notice('无法读取剪贴板，仍可手动填写。');
      return '';
    }
  }

  @override
  void dispose() {
    if (_enabled) {
      WidgetsBinding.instance.removeObserver(this);
      _channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class BookOverlayButton extends StatelessWidget {
  const BookOverlayButton({
    super.key,
    required this.bookId,
    required this.title,
  });
  final int bookId;
  final String title;

  @override
  Widget build(BuildContext context) => !_android
      ? const SizedBox.shrink()
      : OutlinedButton.icon(
          icon: const Icon(Icons.picture_in_picture_alt_outlined),
          label: const Text('阅读悬浮窗'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _OverlaySettings(bookId: bookId, title: title),
          ),
        );
}

class _OverlaySettings extends StatefulWidget {
  const _OverlaySettings({required this.bookId, required this.title});
  final int bookId;
  final String title;
  @override
  State<_OverlaySettings> createState() => _OverlaySettingsState();
}

class _OverlaySettingsState extends State<_OverlaySettings>
    with WidgetsBindingObserver {
  bool _allowed = false;
  int? _active;
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final state = await _channel.invokeMapMethod<String, dynamic>('state');
      if (mounted) {
        setState(() {
          _allowed = state?['allowed'] == true;
          _active = state?['bookId'] as int?;
          _ready = true;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '未能读取系统悬浮窗设置。');
    }
  }

  Future<void> _change(String command) async {
    try {
      if (command == 'show') {
        final shown = await _channel.invokeMethod<bool>('show', {
          'bookId': widget.bookId,
          'title': widget.title,
        });
        if (!mounted) return;
        if (shown != true) {
          await _refresh();
          return;
        }
      } else {
        await _channel.invokeMethod<void>(command);
      }
      if (mounted && command != 'permission') Navigator.pop(context);
    } on PlatformException {
      if (mounted) setState(() => _error = '系统未能执行操作，请检查「在其他应用上层显示」权限。');
    } on MissingPluginException {
      if (mounted) setState(() => _error = '当前设备无法使用阅读悬浮窗。');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('阅读悬浮窗'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('在其他应用上方显示《${widget.title}》的摘录和计时入口。拖动书名可移动，轻点书名可折叠。'),
        if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('返回'),
      ),
      if (_active != null)
        TextButton(
          onPressed: () => _change('close'),
          child: const Text('关闭悬浮窗'),
        ),
      if (_ready && !_allowed)
        FilledButton(
          onPressed: () => _change('permission'),
          child: const Text('前往系统授权'),
        )
      else if (_ready && _active != widget.bookId)
        FilledButton(
          onPressed: () => _change('show'),
          child: Text(_active == null ? '开启悬浮窗' : '切换到这本书'),
        ),
    ],
  );
}
