import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../models/album.dart';
import '../models/app_settings.dart';
import '../models/artist.dart';
import '../models/audio_quality_settings.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../services/metadata/metadata_service.dart';
import '../services/recommendations/recommendations_service.dart';
import '../services/storage/local_storage_service.dart';
import '../services/stream_resolver/audio_source_resolver.dart';
import '../services/stream_resolver/preload_cache_service.dart';

/// Holds library data (liked songs, playlists, recently played), settings,
/// home/discover feeds, and debounced search state.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required this._storage,
    required this._metadata,
    required this._recommendations,
    required this._streamResolver,
    this._preloadCache,
  });

  final LocalStorageService _storage;
  final MetadataService _metadata;
  final RecommendationsService _recommendations;
  final AudioSourceResolver _streamResolver;
  final PreloadCacheService? _preloadCache;
  final Uuid _uuid = const Uuid();

  AppSettings _settings = const AppSettings();
  AudioQualitySettings _qualitySettings = const AudioQualitySettings();
  bool _monitoringConsentAccepted = false;
  List<Track> _likedSongs = [];
  Set<String> _likedIds = {};
  List<UserPlaylist> _playlists = [];
  List<Track> _recentlyPlayed = [];

  // Home & Discover feeds
  List<Track> _topPicks = [];
  List<Track> _trendingCharts = [];
  MoodPreset _selectedMood = AppConstants.moodPresets.first;
  List<Track> _moodTracks = [];
  bool _isHomeLoading = false;
  bool _isMoodLoading = false;

  // Search state
  String _searchQuery = '';
  SearchResults _searchResults = const SearchResults();
  bool _isSearching = false;
  Timer? _searchDebounce;

  // Getters
  AppSettings get settings => _settings;
  AudioQualitySettings get qualitySettings => _qualitySettings;
  bool get hasAcceptedMonitoringConsent => _monitoringConsentAccepted;
  List<Track> get likedSongs => _likedSongs;
  List<UserPlaylist> get playlists => _playlists;
  List<Track> get recentlyPlayed => _recentlyPlayed;

  List<Track> get topPicks => _topPicks;
  List<Track> get trendingCharts => _trendingCharts;
  MoodPreset get selectedMood => _selectedMood;
  List<Track> get moodTracks => _moodTracks;
  bool get isHomeLoading => _isHomeLoading;
  bool get isMoodLoading => _isMoodLoading;

  String get searchQuery => _searchQuery;
  SearchResults get searchResults => _searchResults;
  bool get isSearching => _isSearching;

  bool isLiked(String trackId) => _likedIds.contains(trackId);

  Future<void> initialize() async {
    _settings = _storage.loadSettings();
    _qualitySettings = _storage.loadQualitySettings();
    _monitoringConsentAccepted = _storage.hasAcceptedMonitoringConsent();
    notifyListeners();
    await refreshLibrary();
    await loadHomeFeeds();
  }

  Future<void> refreshLibrary() async {
    final results = await Future.wait([
      _storage.getLikedSongs(),
      _storage.getPlaylists(),
      _storage.getRecentlyPlayed(limit: 40),
    ]);

    _likedSongs = results[0] as List<Track>;
    _likedIds = _likedSongs.map((t) => t.id).toSet();
    _playlists = results[1] as List<UserPlaylist>;
    _recentlyPlayed = results[2] as List<Track>;
    notifyListeners();
  }

  Future<void> refreshRecentlyPlayed() async {
    _recentlyPlayed = await _storage.getRecentlyPlayed(limit: 40);
    notifyListeners();
  }

  Future<void> loadHomeFeeds() async {
    _isHomeLoading = true;
    notifyListeners();

    try {
      final results = await Future.wait([
        _recommendations.getTopPicksForYou(limit: 16),
        _metadata.getTrendingCharts(limit: 20),
        _recommendations.getMoodTracks(_selectedMood, limit: 16),
      ]);
      _topPicks = results[0];
      _trendingCharts = results[1];
      _moodTracks = results[2];
    } finally {
      _isHomeLoading = false;
      notifyListeners();
    }
  }

  Future<void> selectMood(MoodPreset preset) async {
    _selectedMood = preset;
    _isMoodLoading = true;
    notifyListeners();

    try {
      _moodTracks = await _recommendations.getMoodTracks(preset, limit: 16);
    } finally {
      _isMoodLoading = false;
      notifyListeners();
    }
  }

  Future<List<Track>> getAlbumTracks(Album album) =>
      _metadata.getAlbumTracks(album);

  Future<List<Track>> getArtistTopTracks(Artist artist) =>
      _metadata.getArtistTopTracks(artist);

  // ---------------------------------------------------------------------------
  // Likes & Playlists
  // ---------------------------------------------------------------------------

  Future<void> toggleLike(Track track) async {
    final wasLiked = isLiked(track.id);
    if (wasLiked) {
      await _storage.unlikeSong(track.id);
    } else {
      await _storage.likeSong(track);
    }
    unawaited(_recommendations.recordLike(track, liked: !wasLiked));
    _likedSongs = await _storage.getLikedSongs();
    _likedIds = _likedSongs.map((t) => t.id).toSet();
    notifyListeners();
  }

  Future<UserPlaylist> createPlaylist(String name, {String description = ''}) async {
    final cleanName = name.trim();
    final id = 'pl_${_uuid.v4()}';
    await _storage.createPlaylist(
      id: id,
      name: cleanName.isEmpty ? 'Untitled Playlist' : cleanName,
      description: description.trim(),
    );
    _playlists = await _storage.getPlaylists();
    notifyListeners();
    return _playlists.firstWhere((p) => p.id == id);
  }

  Future<void> renamePlaylist(String id, String name) async {
    await _storage.renamePlaylist(id, name.trim());
    _playlists = await _storage.getPlaylists();
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    await _storage.deletePlaylist(id);
    _playlists = await _storage.getPlaylists();
    notifyListeners();
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    await _storage.addTrackToPlaylist(playlistId, track);
    _playlists = await _storage.getPlaylists();
    notifyListeners();
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await _storage.removeTrackFromPlaylist(playlistId, trackId);
    _playlists = await _storage.getPlaylists();
    notifyListeners();
  }

  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final plIndex = _playlists.indexWhere((p) => p.id == playlistId);
    if (plIndex == -1) return;
    final tracks = List<Track>.from(_playlists[plIndex].tracks);
    final moved = tracks.removeAt(oldIndex);
    tracks.insert(newIndex, moved);
    _playlists[plIndex] = _playlists[plIndex].copyWith(tracks: tracks);
    notifyListeners();
    await _storage.reorderPlaylistTracks(playlistId, tracks);
  }

  // ---------------------------------------------------------------------------
  // Debounced Search
  // ---------------------------------------------------------------------------

  void onSearchChanged(String query) {
    _searchQuery = query;
    _searchDebounce?.cancel();

    if (query.trim().isEmpty) {
      _searchResults = const SearchResults();
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    notifyListeners();

    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      final results = await _metadata.searchAll(query, limit: 16);
      if (_searchQuery != query) return;
      _searchResults = results;
      _isSearching = false;
      notifyListeners();
    });
  }

  void clearSearch() {
    _searchDebounce?.cancel();
    _searchQuery = '';
    _searchResults = const SearchResults();
    _isSearching = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Settings & Cache
  // ---------------------------------------------------------------------------

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated;
    await _storage.saveSettings(updated);
    notifyListeners();
  }

  Future<void> updateQualitySettings(AudioQualitySettings updated) async {
    _qualitySettings = updated;
    await _storage.saveQualitySettings(updated);
    notifyListeners();
  }

  Future<void> applyServerQualityCap(QualityTier? cap) async {
    final updated = _qualitySettings.copyWith(
      serverQualityCap: cap,
      clearServerQualityCap: cap == null,
    );
    _qualitySettings = updated;
    await _storage.saveQualitySettings(updated);
    notifyListeners();
  }

  Future<void> acceptMonitoringConsent() async {
    _monitoringConsentAccepted = true;
    await _storage.setMonitoringConsentAccepted(true);
    notifyListeners();
  }

  Future<void> clearAllCaches() async {
    await _storage.clearCache();
    _streamResolver.clearCache();
    await _preloadCache?.clearCache(keepActiveTrack: true);
    notifyListeners();
  }

  Future<String> runStreamDiagnostics() async {
    const probe = Track(
      id: 'diag_blinding_lights',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      duration: Duration(seconds: 200),
    );
    final sw = Stopwatch()..start();
    try {
      final tier = _qualitySettings.effectiveStreamingQuality(onWifi: true);
      await _streamResolver.resolveStream(
        probe,
        quality: tier == QualityTier.dataSaver
            ? AudioQuality.normal
            : AudioQuality.high,
        qualityTier: tier,
        forceRefresh: true,
      );
      return 'Audio connection OK (${sw.elapsedMilliseconds} ms)';
    } catch (_) {
      return 'Audio check failed (${sw.elapsedMilliseconds} ms)';
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }
}
