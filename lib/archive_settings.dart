import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'archive_style.dart';
import 'screen/poster_lookup.dart';

const archiveSettingsRoute = '/settings';
const _tmdbAccountUrl = 'https://www.themoviedb.org/settings/api';

Future<bool?> showArchiveSettings(
  BuildContext context,
  PosterLookup lookup, {
  required bool mobile,
}) {
  const route = RouteSettings(name: archiveSettingsRoute);
  final page = _Settings(lookup: lookup, mobile: mobile);
  final reduced = MediaQuery.disableAnimationsOf(context);
  if (!mobile) {
    return showDialog<bool>(
      context: context,
      routeSettings: route,
      animationStyle: reduced ? AnimationStyle.noAnimation : null,
      builder: (_) => page,
    );
  }
  return Navigator.of(context).push<bool>(
    reduced
        ? PageRouteBuilder<bool>(
            settings: route,
            pageBuilder: (_, _, _) => page,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
          )
        : MaterialPageRoute<bool>(settings: route, builder: (_) => page),
  );
}

class _Settings extends StatefulWidget {
  const _Settings({required this.lookup, required this.mobile});
  final PosterLookup lookup;
  final bool mobile;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _token = TextEditingController(text: widget.lookup.token);
  late bool _remember = widget.lookup.remembered;
  bool _obscure = true;
  String? _error;
  String? _linkMessage;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  void _save() {
    try {
      widget.lookup.configure(_token.text, remember: _remember);
      Navigator.pop(context, true);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = '设置保存失败，请重试。');
    }
  }

  Future<void> _copyAddress() async {
    try {
      await Clipboard.setData(const ClipboardData(text: _tmdbAccountUrl));
      if (mounted) setState(() => _linkMessage = '网址已复制');
    } catch (_) {
      if (mounted) setState(() => _linkMessage = _tmdbAccountUrl);
    }
  }

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'TMDB 影视资料',
        style: TextStyle(
          fontSize: widget.mobile ? 22 : 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        widget.lookup.token.isEmpty
            ? '当前使用 TMDB 公开页面'
            : widget.lookup.remembered
            ? '当前使用此设备保存的令牌'
            : '当前使用本次会话的令牌',
        style: const TextStyle(color: archiveMuted),
      ),
      const Divider(height: 28),
      const Text(
        '在 TMDB 账号的「设置 → API」复制 API Read Access Token，粘贴后点「应用」。海报、演员和分集将通过官方 API 获取。',
      ),
      TextButton.icon(
        onPressed: _copyAddress,
        icon: const Icon(Icons.copy_outlined, size: 16),
        label: Text(_linkMessage ?? '复制 TMDB 账号设置网址'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _token,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: 'API Read Access Token',
          helperText: '留空并应用可切回公开页面',
          suffixIcon: IconButton(
            tooltip: _obscure ? '显示令牌' : '隐藏令牌',
            onPressed: () => setState(() => _obscure = !_obscure),
            icon: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      CheckboxListTile(
        value: _remember,
        onChanged: (v) => setState(() => _remember = v ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('在此设备记住令牌'),
        subtitle: const Text('勾选后以明文保存在本机资料库。'),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      const Divider(height: 32),
      Image.asset('assets/art/tmdb.png', width: 96, semanticLabel: 'TMDB'),
      const SizedBox(height: 6),
      const Text(
        'This product uses the TMDB API but is not endorsed or certified by TMDB.',
        style: TextStyle(fontSize: 12, color: archiveMuted),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final apply = FilledButton(onPressed: _save, child: const Text('应用'));
    if (widget.mobile) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('设置'),
          actions: [
            Padding(padding: const EdgeInsets.only(right: 12), child: apply),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [_form()],
          ),
        ),
      );
    }
    return AlertDialog(
      backgroundColor: archivePaper,
      title: const Text('设置'),
      scrollable: true,
      content: SizedBox(width: 440, child: _form()),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        apply,
      ],
    );
  }
}
