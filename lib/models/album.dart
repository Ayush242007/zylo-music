class Album {
  const Album({
    required this.id,
    required this.title,
    required this.artist,
    this.artworkUrl = '',
    this.year,
    this.trackCount,
    this.source = 'deezer',
  });

  final String id;
  final String title;
  final String artist;
  final String artworkUrl;
  final String? year;
  final int? trackCount;
  final String source;

  String get highResArtworkUrl {
    if (artworkUrl.isEmpty) return '';
    if (artworkUrl.contains('mzstatic.com')) {
      return artworkUrl.replaceAll(
        RegExp(r'\d+x\d+bb\.(jpg|png|webp)'),
        '1000x1000bb.jpg',
      );
    }
    if (artworkUrl.contains('dzcdn.net')) {
      return artworkUrl
          .replaceAll('250x250', '1000x1000')
          .replaceAll('500x500', '1000x1000');
    }
    return artworkUrl;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'artworkUrl': artworkUrl,
        'year': year,
        'trackCount': trackCount,
        'source': source,
      };

  factory Album.fromJson(Map<String, dynamic> json) => Album(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        artist: (json['artist'] ?? '').toString(),
        artworkUrl: (json['artworkUrl'] ?? '').toString(),
        year: json['year']?.toString(),
        trackCount: json['trackCount'] as int?,
        source: (json['source'] ?? 'deezer').toString(),
      );
}
