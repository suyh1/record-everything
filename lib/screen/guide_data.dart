typedef Json = Map<String, dynamic>;

class CastMember {
  const CastMember(this.name, this.role, this.photo);
  final String name, role, photo;
  Json toJson() => {'name': name, 'role': role, 'photo': photo};
  CastMember.fromJson(Json data)
    : this(data['name'], data['role'], data['photo']);
}

class SeasonGuide {
  const SeasonGuide(this.number, this.name, this.count);
  final int number, count;
  final String name;
  Json toJson() => {'number': number, 'name': name, 'count': count};
  SeasonGuide.fromJson(Json data)
    : this(data['number'], data['name'], data['count']);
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
        number: data['number'],
        title: data['title'],
        date: data['date'],
        runtime: data['runtime'],
        overview: data['overview'],
        image: data['image'],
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
        title: data['title'],
        overview: data['overview'],
        backdrop: data['backdrop'],
        facts: Map<String, String>.from(data['facts']),
        cast: [for (final row in data['cast']) CastMember.fromJson(row)],
        fullCast: data['fullCast'] == true,
        seasons: [for (final row in data['seasons']) SeasonGuide.fromJson(row)],
      );
}
