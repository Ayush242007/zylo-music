import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/constants/app_constants.dart';
import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// Local SQLite (sqflite) persistence for library, history, and API caches,
/// plus SharedPreferences for user settings (with optional .env defaults).
class LocalStorageService {
  Database? _db;
  SharedPreferences? _prefs;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (_db != null) return;

    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'pulse_music.db');

    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE liked_songs (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT,
            artwork_url TEXT,
            duration_ms INTEGER,
            artist_id TEXT,
            album_id TEXT,
            source TEXT,
            youtube_video_id TEXT,
            explicit INTEGER DEFAULT 0,
            liked_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT DEFAULT '',
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id TEXT NOT NULL,
            track_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT,
            artwork_url TEXT,
            duration_ms INTEGER,
            artist_id TEXT,
            album_id TEXT,
            source TEXT,
            youtube_video_id TEXT,
            explicit INTEGER DEFAULT 0,
            PRIMARY KEY (playlist_id, track_id),
            FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE recently_played (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT,
            artwork_url TEXT,
            duration_ms INTEGER,
            artist_id TEXT,
            album_id TEXT,
            source TEXT,
            youtube_video_id TEXT,
            explicit INTEGER DEFAULT 0,
            played_at INTEGER NOT NULL,
            play_count INTEGER DEFAULT 1
          )
        ''');

        await db.execute('''
          CREATE TABLE cache_entries (
            cache_key TEXT PRIMARY KEY,
            payload TEXT NOT NULL,
            expires_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('LocalStorageService.init() must be called before use.');
    }
    return db;
  }

  SharedPreferences get _preferences {
    final prefs = _prefs;
    if (prefs == null) {
      throw StateError('LocalStorageService.init() must be called before use.');
    }
    return prefs;
  }

  // ---------------------------------------------------------------------------
  // Settings (SharedPreferences, zero hardcoded keys)
  // ---------------------------------------------------------------------------

  AppSettings loadSettings() {
    return AppSettings(
      audioQuality: AudioQuality.fromKey(
        _preferences.getString(AppConstants.prefAudioQuality),
      ),
      smartAutoplay:
          _preferences.getBool(AppConstants.prefSmartAutoplay) ?? true,
      crossfadeEnabled:
          _preferences.getBool(AppConstants.prefCrossfadeEnabled) ?? true,
      crossfadeDurationSeconds:
          (_preferences.getInt(AppConstants.prefCrossfadeDurationSeconds) ?? 6)
              .clamp(1, 12),
      seamlessManualSkip:
          _preferences.getBool(AppConstants.prefSeamlessManualSkip) ?? true,
      preloadNextSongs:
          _preferences.getBool(AppConstants.prefPreloadNextSongs) ?? true,
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _preferences.setString(
      AppConstants.prefAudioQuality,
      settings.audioQuality.key,
    );
    await _preferences.setBool(
      AppConstants.prefSmartAutoplay,
      settings.smartAutoplay,
    );
    await _preferences.setBool(
      AppConstants.prefCrossfadeEnabled,
      settings.crossfadeEnabled,
    );
    await _preferences.setInt(
      AppConstants.prefCrossfadeDurationSeconds,
      settings.crossfadeDurationSeconds.clamp(1, 12),
    );
    await _preferences.setBool(
      AppConstants.prefSeamlessManualSkip,
      settings.seamlessManualSkip,
    );
    await _preferences.setBool(
      AppConstants.prefPreloadNextSongs,
      settings.preloadNextSongs,
    );
  }

  AudioQualitySettings loadQualitySettings() {
    final raw = _preferences.getString(AppConstants.prefQualitySettingsJson);
    if (raw == null || raw.isEmpty) {
      return const AudioQualitySettings();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AudioQualitySettings.fromJson(decoded);
      }
    } catch (_) {}
    return const AudioQualitySettings();
  }

  Future<void> saveQualitySettings(AudioQualitySettings settings) async {
    await _preferences.setString(
      AppConstants.prefQualitySettingsJson,
      jsonEncode(settings.toJson()),
    );
  }

  bool hasAcceptedMonitoringConsent() =>
      _preferences.getBool(AppConstants.prefMonitoringConsentAccepted) ?? false;

  Future<void> setMonitoringConsentAccepted(bool accepted) async {
    await _preferences.setBool(
      AppConstants.prefMonitoringConsentAccepted,
      accepted,
    );
  }

  // ---------------------------------------------------------------------------
  // Liked Songs
  // ---------------------------------------------------------------------------

  Future<List<Track>> getLikedSongs() async {
    final rows = await _database.query(
      'liked_songs',
      orderBy: 'liked_at DESC',
    );
    return rows.map((row) => Track.fromDbMap(row)).toList();
  }

  Future<void> likeSong(Track track) async {
    final data = track.toDbMap()
      ..['liked_at'] = DateTime.now().millisecondsSinceEpoch;
    await _database.insert(
      'liked_songs',
      data,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> unlikeSong(String trackId) async {
    await _database.delete(
      'liked_songs',
      where: 'id = ?',
      whereArgs: [trackId],
    );
  }

  // ---------------------------------------------------------------------------
  // Custom Playlists
  // ---------------------------------------------------------------------------

  Future<List<UserPlaylist>> getPlaylists() async {
    final playlistRows = await _database.query(
      'playlists',
      orderBy: 'created_at DESC',
    );
    final playlists = <UserPlaylist>[];
    for (final row in playlistRows) {
      final id = row['id'].toString();
      final tracks = await getPlaylistTracks(id);
      playlists.add(UserPlaylist(
        id: id,
        name: row['name'].toString(),
        description: (row['description'] ?? '').toString(),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (row['created_at'] as int?) ?? 0,
        ),
        tracks: tracks,
      ));
    }
    return playlists;
  }

  Future<List<Track>> getPlaylistTracks(String playlistId) async {
    final rows = await _database.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC',
    );
    return rows.map((row) {
      return Track(
        id: (row['track_id'] ?? '').toString(),
        title: (row['title'] ?? 'Unknown Track').toString(),
        artist: (row['artist'] ?? 'Unknown Artist').toString(),
        album: (row['album'] ?? '').toString(),
        artworkUrl: (row['artwork_url'] ?? '').toString(),
        duration: Duration(milliseconds: (row['duration_ms'] as int?) ?? 0),
        artistId: row['artist_id']?.toString(),
        albumId: row['album_id']?.toString(),
        source: (row['source'] ?? 'deezer').toString(),
        youtubeVideoId: row['youtube_video_id']?.toString(),
        explicit: ((row['explicit'] as int?) ?? 0) == 1,
      );
    }).toList();
  }

  Future<void> createPlaylist({
    required String id,
    required String name,
    String description = '',
  }) async {
    await _database.insert(
      'playlists',
      {
        'id': id,
        'name': name,
        'description': description,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> renamePlaylist(String id, String name, {String? description}) async {
    final updates = <String, Object?>{'name': name};
    if (description != null) updates['description'] = description;
    await _database.update(
      'playlists',
      updates,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePlaylist(String id) async {
    await _database.delete('playlist_tracks', where: 'playlist_id = ?', whereArgs: [id]);
    await _database.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    final countResult = await _database.rawQuery(
      'SELECT COALESCE(MAX(position), -1) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
      [playlistId],
    );
    final nextPos = ((countResult.first['max_pos'] as int?) ?? -1) + 1;
    await _database.insert(
      'playlist_tracks',
      {
        'playlist_id': playlistId,
        'track_id': track.id,
        'position': nextPos,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'artwork_url': track.artworkUrl,
        'duration_ms': track.duration.inMilliseconds,
        'artist_id': track.artistId,
        'album_id': track.albumId,
        'source': track.source,
        'youtube_video_id': track.youtubeVideoId,
        'explicit': track.explicit ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await _database.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND track_id = ?',
      whereArgs: [playlistId, trackId],
    );
  }

  Future<void> reorderPlaylistTracks(String playlistId, List<Track> tracks) async {
    final batch = _database.batch();
    for (var i = 0; i < tracks.length; i++) {
      batch.update(
        'playlist_tracks',
        {'position': i},
        where: 'playlist_id = ? AND track_id = ?',
        whereArgs: [playlistId, tracks[i].id],
      );
    }
    await batch.commit(noResult: true);
  }

  // ---------------------------------------------------------------------------
  // Recently Played & Listening History Weighting
  // ---------------------------------------------------------------------------

  Future<void> recordPlay(Track track) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await _database.query(
      'recently_played',
      columns: ['play_count'],
      where: 'id = ?',
      whereArgs: [track.id],
      limit: 1,
    );
    final nextCount = existing.isNotEmpty
        ? (((existing.first['play_count'] as int?) ?? 0) + 1)
        : 1;

    final data = track.toDbMap()
      ..['played_at'] = now
      ..['play_count'] = nextCount;

    await _database.insert(
      'recently_played',
      data,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Track>> getRecentlyPlayed({int limit = 40}) async {
    final rows = await _database.query(
      'recently_played',
      orderBy: 'played_at DESC',
      limit: limit,
    );
    return rows.map((row) {
      final ts = (row['played_at'] as int?) ?? 0;
      return Track.fromDbMap(
        row,
        playedAt: DateTime.fromMillisecondsSinceEpoch(ts),
      );
    }).toList();
  }

  /// Returns top artists weighted by play_count and recency.
  Future<List<String>> getTopArtists({int limit = 6}) async {
    final rows = await _database.rawQuery(
      '''
      SELECT artist, SUM(play_count) AS total_plays, MAX(played_at) AS last_played
      FROM recently_played
      GROUP BY artist
      ORDER BY total_plays DESC, last_played DESC
      LIMIT ?
      ''',
      [limit],
    );
    return rows
        .map((r) => (r['artist'] ?? '').toString())
        .where((a) => a.isNotEmpty)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Metadata / Lyrics JSON Cache
  // ---------------------------------------------------------------------------

  Future<String?> getCache(String key) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await _database.query(
      'cache_entries',
      where: 'cache_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final expiresAt = (rows.first['expires_at'] as int?) ?? 0;
    if (expiresAt < now) {
      await _database.delete(
        'cache_entries',
        where: 'cache_key = ?',
        whereArgs: [key],
      );
      return null;
    }
    return rows.first['payload']?.toString();
  }

  Future<void> setCache(String key, String payload, Duration ttl) async {
    final expiresAt = DateTime.now().add(ttl).millisecondsSinceEpoch;
    await _database.insert(
      'cache_entries',
      {
        'cache_key': key,
        'payload': payload,
        'expires_at': expiresAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setJsonCache(
    String key,
    Object value,
    Duration ttl,
  ) async {
    await setCache(key, jsonEncode(value), ttl);
  }

  Future<dynamic> getJsonCache(String key) async {
    final raw = await getCache(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearCache() async {
    await _database.delete('cache_entries');
  }
}
