class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.pictureUrl = '',
    this.fanCount,
    this.source = 'deezer',
  });

  final String id;
  final String name;
  final String pictureUrl;
  final int? fanCount;
  final String source;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'pictureUrl': pictureUrl,
        'fanCount': fanCount,
        'source': source,
      };

  factory Artist.fromJson(Map<String, dynamic> json) => Artist(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        pictureUrl: (json['pictureUrl'] ?? '').toString(),
        fanCount: json['fanCount'] as int?,
        source: (json['source'] ?? 'deezer').toString(),
      );
}
