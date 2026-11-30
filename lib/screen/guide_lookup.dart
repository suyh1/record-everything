import 'package:flutter/foundation.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'guide_data.dart';
import 'poster_lookup.dart';
import 'screen_store.dart';

class GuideLookup {
  const GuideLookup(this.posters);
  final PosterLookup posters;

  Future<ScreenGuide> details(ScreenKind kind, int id) async {
    final path = '/${kind.name}/$id';
    if (posters.token.isNotEmpty) {
      return guideFromApi(
        await posters.tmdbDetails(
          path,
          append: kind == ScreenKind.tv ? 'aggregate_credits' : 'credits',
        ),
        kind,
      );
    }
    final pages = await Future.wait([
      posters.tmdbPage(path),
      if (kind == ScreenKind.tv) posters.tmdbPage('$path/seasons'),
    ]);
    return compute(guideFromPages, pages);
  }

  Future<List<EpisodeGuide>> episodes(int id, int season) async {
    final path = '/tv/$id/season/$season';
    if (posters.token.isNotEmpty) {
      return episodesFromApi(await posters.tmdbDetails(path));
    }
    return compute(episodesFromPage, await posters.tmdbPage(path));
  }

  Future<List<CastMember>> cast(ScreenKind kind, int id) async {
    if (posters.token.isNotEmpty) return (await details(kind, id)).cast;
    final page = await posters.tmdbPage('/${kind.name}/$id/cast');
    return compute(castFromPage, page);
  }
}

String _text(Object? value) => value is String ? value.trim() : '';
Iterable<Json> _rows(Object? value) =>
    value is List ? value.whereType<Json>() : const [];
String _names(Object? rows, [String key = 'name']) =>
    _rows(rows).map((r) => _text(r[key])).where((s) => s.isNotEmpty).join('、');
String _minutes(Object? n) => n is num && n > 0 ? '${n.toInt()} 分钟' : '';
String _runtime(String? value) {
  final raw = value ?? '';
  final h =
      int.tryParse(RegExp(r'(\d+)\s*h').firstMatch(raw)?.group(1) ?? '') ?? 0;
  final m =
      int.tryParse(RegExp(r'(\d+)\s*m').firstMatch(raw)?.group(1) ?? '') ?? 0;
  return h + m == 0 ? raw.trim() : _minutes(h * 60 + m);
}

String _image(String? input, String size) {
  if (input == null || input.isEmpty) return '';
  final uri = Uri.tryParse(input);
  if (uri == null || uri.pathSegments.isEmpty) return '';
  if (uri.hasAuthority &&
      !{'image.tmdb.org', 'media.themoviedb.org'}.contains(uri.host)) {
    return '';
  }
  final file = uri.pathSegments.last;
  return RegExp(r'^[\w-]+\.(jpg|png|webp)$').hasMatch(file)
      ? 'https://image.tmdb.org/t/p/$size/$file'
      : '';
}

ScreenGuide guideFromApi(Json data, ScreenKind kind) {
  final movie = kind == ScreenKind.movie;
  final title = _text(data[movie ? 'title' : 'name']);
  if (title.isEmpty) throw const FormatException('作品资料缺少片名');
  final credits = data[movie ? 'credits' : 'aggregate_credits'] as Json? ?? {};
  final crew = _rows(credits['crew']);
  final score = data['vote_average'];
  final runtime = movie
      ? data['runtime']
      : (data['episode_run_time'] as List?)?.firstOrNull;
  final facts = <String, String>{
    '原名': _text(data[movie ? 'original_title' : 'original_name']),
    movie ? '上映日期' : '首播日期': _text(
      data[movie ? 'release_date' : 'first_air_date'],
    ),
    '类型': _names(data['genres']),
    '片长': _minutes(runtime),
    '国家或地区': _names(data['production_countries']),
    '语言': _names(data['spoken_languages'], 'english_name'),
    if (movie)
      '导演': crew
          .where((r) => r['job'] == 'Director')
          .map((r) => _text(r['name']))
          .where((s) => s.isNotEmpty)
          .toSet()
          .join('、'),
    if (movie)
      '编剧': crew
          .where((r) => {'Screenplay', 'Writer', 'Story'}.contains(r['job']))
          .map((r) => _text(r['name']))
          .where((s) => s.isNotEmpty)
          .toSet()
          .join('、'),
    if (!movie) '主创': _names(data['created_by']),
    if (!movie) '播出平台': _names(data['networks']),
    '状态':
        const {
          'Released': '已上映',
          'Ended': '已完结',
          'Returning Series': '播出中',
          'Canceled': '已取消',
        }[data['status']] ??
        _text(data['status']),
    if (score is num && score > 0)
      'TMDB 评分': '${score.toStringAsFixed(1)} / 10',
  }..removeWhere((_, v) => v.isEmpty);
  return ScreenGuide(
    title: title,
    overview: _text(data['overview']),
    fullCast: credits['cast'] is List,
    backdrop: _image(data['backdrop_path'] as String?, 'w1280'),
    facts: facts,
    cast: [
      for (final row in _rows(credits['cast']))
        if (_text(row['name']).isNotEmpty)
          CastMember(
            _text(row['name']),
            movie ? _text(row['character']) : _names(row['roles'], 'character'),
            _image(row['profile_path'] as String?, 'w185'),
          ),
    ],
    seasons: [
      for (final row in _rows(data['seasons']))
        if (row['season_number'] is int)
          SeasonGuide(
            row['season_number'],
            _text(row['name']),
            row['episode_count'] as int? ?? 0,
          ),
    ],
  );
}

List<EpisodeGuide> episodesFromApi(Json data) {
  if (data['episodes'] is! List) throw const FormatException('缺少分集目录');
  return [
    for (final row in _rows(data['episodes']))
      if (row['episode_number'] is int)
        EpisodeGuide(
          number: row['episode_number'],
          title: _text(row['name']),
          date: _text(row['air_date']),
          runtime: _minutes(row['runtime']),
          overview: _text(row['overview']),
          image: _image(row['still_path'] as String?, 'w500'),
        ),
  ];
}

String _select(Element? root, String selector) =>
    root?.querySelector(selector)?.text.trim() ?? '';

List<CastMember> castFromPage(String body) {
  final cast = html.parse(body).querySelector('#cast ol.people');
  if (cast == null) throw const FormatException('无法识别演员名单');
  return [
    for (final row in cast.querySelectorAll('li'))
      if (_select(row, '.info p a').isNotEmpty)
        CastMember(
          _select(row, '.info p a'),
          _select(row, '.character').replaceAll(RegExp(r'\s+'), ' '),
          _image(row.querySelector('img')?.attributes['src'], 'w185'),
        ),
  ];
}

ScreenGuide guideFromPages(List<String> pages) {
  final doc = html.parse(pages.first);
  final header = doc.querySelector('#original_header');
  final title = _select(header, '.title h2 a');
  if (title.isEmpty) throw const FormatException('无法识别 TMDB 详情页');
  final people = <String, List<String>>{};
  for (final row in header!.querySelectorAll('.people li.profile')) {
    for (final job in _select(
      row,
      '.character',
    ).split(',').map((v) => v.trim())) {
      final role =
          const {
            'Director': '导演',
            'Writer': '编剧',
            'Screenplay': '编剧',
            'Creator': '主创',
            '原创作者': '主创',
          }[job] ??
          job;
      final name = _select(row, 'a');
      if (role.isNotEmpty && name.isNotEmpty) (people[role] ??= []).add(name);
    }
  }
  final score = double.tryParse(
    header.querySelector('.user_score_chart')?.attributes['data-percent'] ?? '',
  );
  final facts = <String, String>{
    pages.length == 1 ? '上映日期' : '首播年份': pages.length == 1
        ? _select(header, '.facts .release')
        : _select(header, '.release_date').replaceAll(RegExp(r'[()]'), ''),
    '类型': header
        .querySelectorAll('.genres a')
        .map((e) => e.text.trim())
        .join('、'),
    '片长': _runtime(_select(header, '.runtime')),
    '分级': _select(header, '.certification'),
    if (score != null && score > 0)
      'TMDB 评分': '${(score / 10).toStringAsFixed(1)} / 10',
    for (final item in people.entries) item.key: item.value.toSet().join('、'),
  };
  for (final row in doc.querySelectorAll('section.facts p')) {
    final label = _select(row, 'strong');
    final key = const {
      '原名': '原名',
      '原始片名': '原名',
      '默认语言': '语言',
      '状态': '状态',
      '预算': '预算',
      '票房': '票房',
    }[label];
    if (key != null) {
      facts[key] = row.text.trim().replaceFirst(label, '').trim();
    }
  }
  facts['播出平台'] = doc
      .querySelectorAll('ul.networks img')
      .map(
        (e) =>
            _text(e.attributes['alt'])
                .replaceFirst('查看更多 ', '')
                .replaceFirst(RegExp(r' 的节目.*'), ''),
      )
      .join('、');
  facts.removeWhere((_, v) => v.isEmpty || v == '-');
  final images = doc.querySelectorAll('meta[property="og:image"]');
  return ScreenGuide(
    title: title,
    overview: _select(header, '.overview'),
    facts: facts,
    backdrop: _image(images.lastOrNull?.attributes['content'], 'w1280'),
    cast: [
      for (final row in doc.querySelectorAll('#cast_scroller li.card'))
        if (_select(row, 'p a').isNotEmpty)
          CastMember(
            _select(row, 'p a'),
            _select(row, '.character'),
            _image(row.querySelector('img')?.attributes['src'], 'w185'),
          ),
    ],
    seasons: pages.length > 1 ? _seasons(html.parse(pages[1])) : const [],
  );
}

List<SeasonGuide> _seasons(Document page) {
  if (page.querySelector('.season_wrapper, .seasons, #seasons') == null) {
    throw const FormatException('无法识别季目录');
  }
  final seasons = <SeasonGuide>[];
  for (final row in page.querySelectorAll('.season_wrapper .season')) {
    final a = row.querySelector('h2 a');
    final n = int.tryParse(
      RegExp(r'/season/(\d+)')
              .firstMatch(a?.attributes['href'] ?? '')
              ?.group(1) ??
          '',
    );
    final count = RegExp(
      r'(\d+)\s*(?:集|Episodes?)',
      caseSensitive: false,
    ).firstMatch(_select(row, 'h4'));
    if (n != null) {
      seasons.add(
        SeasonGuide(
          n,
          a!.text.trim(),
          int.tryParse(count?.group(1) ?? '') ?? 0,
        ),
      );
    }
  }
  return seasons;
}

List<EpisodeGuide> episodesFromPage(String body) {
  final root = html.parse(body).querySelector('.episode_list');
  if (root == null) throw const FormatException('无法识别分集目录');
  final episodes = <EpisodeGuide>[];
  for (final row in root.querySelectorAll('.episode')) {
    final a = row.querySelector('h3 a');
    final number = int.tryParse(a?.attributes['data-episode-number'] ?? '');
    if (number != null) {
      episodes.add(
        EpisodeGuide(
          number: number,
          title: a!.text.trim(),
          date: _select(row, 'span.date'),
          runtime: _runtime(_select(row, '.runtime')),
          overview: _select(row, '.overview p'),
          image: _image(
            row.querySelector('img.backdrop')?.attributes['src'],
            'w500',
          ),
        ),
      );
    }
  }
  return episodes;
}
