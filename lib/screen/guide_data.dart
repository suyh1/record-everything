typedef Json = Map<String, dynamic>;

String _string(Object? value) => value is String ? value : '';
int _integer(Object? value) => value is int ? value : (value is num ? value.toInt() : 0);

class CastMember {
  const CastMember(this.name, this.role, this.photo);
  final String name, role, photo;
  Json toJson() => {'name': name, 'role': role, 'photo': photo};
  CastMember.fromJson(Json data)
    : this(_string(data['name']), _string(data['role']), _string(data['photo']));
}

class SeasonGuide {
  const SeasonGuide(this.number, this.name, this.count);
  final int number, count;
  final String name;
  Json toJson() => {'number': number, 'name': name, 'count': count};
  SeasonGuide.fromJson(Json data)
    : this(
        _integer(data['number']),
        _string(data['name']),
        _integer(data['count']),
      );
}

class EpisodeGuide {
  const EpisodeGuide({
    required this.number,
    required this.title,
    this.date = '',
    this.runtime = '',
    this.overview = '',
    this.image = '',
  });
  final int number;
  final String title, date, runtime, overview, image;
  Json toJson() => {
    'number': number,
    'title': title,
    'date': date,
    'runtime': runtime,
    'overview': overview,
    'image': image,
  };
  EpisodeGuide.fromJson(Json data)
    : this(
        number: _integer(data['number']),
        title: _string(data['title']),
        date: _string(data['date']),
        runtime: _string(data['runtime']),
        overview: _string(data['overview']),
        image: _string(data['image']),
      );
}

class ScreenGuide {
  const ScreenGuide({
    required this.title,
    this.overview = '',
    this.backdrop = '',
    this.facts = const {},
    this.cast = const [],
    this.fullCast = false,
    this.seasons = const [],
  });
  final String title, overview, backdrop;
  final Map<String, String> facts;
  final List<CastMember> cast;
  final bool fullCast;
  final List<SeasonGuide> seasons;
  int get total =>
      seasons.where((s) => s.number > 0).fold(0, (n, s) => n + s.count);
  Json toJson() => {
    'title': title,
    'overview': overview,
    'backdrop': backdrop,
    'facts': facts,
    'cast': [for (final c in cast) c.toJson()],
    'fullCast': fullCast,
    'seasons': [for (final s in seasons) s.toJson()],
  };
  ScreenGuide.fromJson(Json data)
    : this(
        title: _string(data['title']),
        overview: _string(data['overview']),
        backdrop: _string(data['backdrop']),
        facts: data['facts'] is Map
            ? {
                for (final e in (data['facts'] as Map).entries)
                  if (e.key is String && e.value is String)
                    e.key as String: e.value as String,
              }
            : const {},
        cast: data['cast'] is List
            ? [
                for (final row in (data['cast'] as List).whereType<Json>())
                  CastMember.fromJson(row),
              ]
            : const [],
        fullCast: data['fullCast'] == true,
        seasons: data['seasons'] is List
            ? [
                for (final row in (data['seasons'] as List).whereType<Json>())
                  SeasonGuide.fromJson(row),
              ]
            : const [],
      );
}
