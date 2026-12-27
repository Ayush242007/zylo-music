import 'track.dart';

class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.description = '',
    this.tracks = const [],
  });

  final String id;
  final String name;
  final String description;
  final DateTime createdAt;
  final List<Track> tracks;

  String get coverArtUrl {
    for (final track in tracks) {
      if (track.highResArtworkUrl.isNotEmpty) {
        return track.highResArtworkUrl;
      }
    }
    return '';
  }

  UserPlaylist copyWith({
    String? id,
    String? name,
    String? description,
    DateTime? createdAt,
    List<Track>? tracks,
  }) {
    return UserPlaylist(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      tracks: tracks ?? this.tracks,
    );
  }
}
