import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../books/book_cover.dart';
import 'game_lookup.dart';
import 'game_picker.dart';
import 'game_store.dart';

class GameDraft {
  GameDraft(this.detail, GameRun run)
    : number = run.number,
      status = run.status,
      platform = TextEditingController(text: run.platform),
      minutes = TextEditingController(text: run.minutes?.toString()),
      runNote = TextEditingController(text: run.note);
  GameDetail detail;
  final int? number;
  PlayStatus? status;
  final TextEditingController platform, minutes, runNote;
  GameRun get run => GameRun(
    number: number,
    status: status,
    platform: platform.text,
    minutes: int.tryParse(minutes.text.trim()),
    note: runNote.text,
  );
  void dispose() {
    platform.dispose();
    minutes.dispose();
    runNote.dispose();
  }
}

class GameEditorFields extends StatefulWidget {
  const GameEditorFields({
    super.key,
    required this.draft,
    required this.lookup,
    required this.title,
    required this.mobile,
    required this.existing,
    required this.onBusy,
    this.findOnOpen = false,
  });
  final GameDraft draft;
  final GameLookup lookup;
  final TextEditingController title;
  final bool mobile, existing, findOnOpen;
  final ValueChanged<bool> onBusy;
  @override
  State<GameEditorFields> createState() => GameEditorFieldsState();
}

class GameEditorFieldsState extends State<GameEditorFields> {
  bool _busy = false, _downloading = false, _invalidMinutes = false;
  String? _message;
  final _minutesFocus = FocusNode();
  GameDraft get draft => widget.draft;

  @override
  void initState() {
    super.initState();
    if (widget.findOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _select();
      });
    }
  }

  @override
  void dispose() {
    _minutesFocus.dispose();
    super.dispose();
  }

  bool validate() {
    final text = draft.minutes.text.trim();
    final value = int.tryParse(text);
    if (text.isEmpty || (value != null && value >= 0)) return true;
    setState(() => _invalidMinutes = true);
    _minutesFocus.requestFocus();
    return false;
  }

  Future<void> _select({bool local = false, bool retryCover = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    widget.onBusy(true);
    try {
      if (local) {
        final bytes = await chooseBookCover();
        if (mounted && bytes != null) {
          draft.detail = (
            subject: draft.detail.subject,
            cover: bytes,
            localCover: true,
          );
        }
        return;
      }
      final previous = draft.detail;
      final subject = retryCover
          ? previous.subject
          : await pickGame(
              context,
              widget.lookup,
              previous.subject == null
                  ? widget.title.text
                  : 'https://bgm.tv/subject/${previous.subject!.id}',
              mobile: widget.mobile,
            );
      if (subject == null || !mounted) return;
      if (!widget.existing || widget.title.text.trim().isEmpty) {
        widget.title.text = subject.title;
      }
      final keep = previous.localCover || subject.id == previous.subject?.id;
      draft.detail = (
        subject: subject,
        cover: keep ? previous.cover : null,
        localCover: previous.localCover,
      );
      if (!retryCover && previous.localCover) return;
      if (subject.cover != null) {
        setState(() => _downloading = true);
        try {
          final bytes = await widget.lookup.cover(subject);
          if (mounted) {
            draft.detail = (subject: subject, cover: bytes, localCover: false);
          }
        } catch (_) {
          if (mounted) _message = '封面下载失败，资料可以先保存，稍后可重新获取封面。';
        }
      }
    } catch (e) {
      if (mounted) {
        _message = e is FormatException ? e.message : '无法读取图片，请重新选择。';
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloading = false;
        });
        widget.onBusy(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = draft.detail;
    final platforms = detail.subject?.field('平台') ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 70,
              height: 105,
              child: ColoredBox(
                color: archiveLine,
                child: detail.cover == null
                    ? const Icon(
                        Icons.sports_esports_outlined,
                        color: archiveMuted,
                      )
                    : Image.memory(
                        detail.cover!,
                        fit: BoxFit.contain,
                        cacheWidth: 180,
                        semanticLabel: '游戏封面',
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _select,
                    icon: const Icon(Icons.search),
                    label: Text(detail.subject == null ? '查找游戏' : '重新匹配游戏'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _select(local: true),
                    child: const Text('选择本地图片'),
                  ),
                  if (detail.subject?.cover != null &&
                      (detail.cover == null || detail.localCover))
                    TextButton(
                      onPressed: _busy ? null : () => _select(retryCover: true),
                      child: const Text('使用条目封面'),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_downloading) const LinearProgressIndicator(),
        if (_message != null)
          Semantics(liveRegion: true, child: Text(_message!)),
        if (detail.subject case final subject?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Bangumi · ${subject.title}${subject.date.isEmpty ? '' : ' · ${subject.date}'}',
              style: const TextStyle(color: archiveMuted),
            ),
          ),
        const SizedBox(height: 14),
        DropdownButtonFormField<PlayStatus>(
          initialValue: draft.status,
          decoration: const InputDecoration(labelText: '游玩状态'),
          items: [
            for (final s in PlayStatus.values)
              DropdownMenuItem(value: s, child: Text(s.label)),
          ],
          onChanged: (value) => setState(() => draft.status = value),
        ),
        TextField(
          controller: draft.platform,
          decoration: const InputDecoration(labelText: '我玩的平台'),
        ),
        if (platforms.isNotEmpty)
          Wrap(
            spacing: 4,
            children: [
              for (final p in platforms)
                ActionChip(
                  label: Text(p),
                  onPressed: () => draft.platform.text = p,
                ),
            ],
          ),
        TextField(
          controller: draft.minutes,
          focusNode: _minutesFocus,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: '本周目时长（分钟）',
            errorText: _invalidMinutes ? '请输入非负整数。' : null,
          ),
          onChanged: (_) {
            if (_invalidMinutes) setState(() => _invalidMinutes = false);
          },
        ),
        TextField(
          controller: draft.runNote,
          maxLines: null,
          decoration: const InputDecoration(labelText: '本周目心得'),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
