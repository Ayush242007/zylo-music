import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';

import '../../models/playlist.dart';
import '../../models/track.dart';

/// Raw row parsed from CSV/TSV/XLSX before mapping columns to track metadata.
class TabularPlaylistData {
  const TabularPlaylistData({
    required this.headers,
    required this.rows,
    required this.suggestedName,
    required this.sourceFormat,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final String suggestedName;
  final String sourceFormat;
}

/// Normalized track candidate extracted from any imported file or public link.
class ImportedTrackRow {
  const ImportedTrackRow({
    required this.title,
    this.artist = '',
    this.album = '',
    this.durationSeconds = 0,
    this.isrc = '',
    this.url = '',
    this.preMatchedTrack,
  });

  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String isrc;
  final String url;
  final Track? preMatchedTrack;

  String get dedupeKey =>
      '${title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '')}|'
      '${artist.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '')}|'
      '${durationSeconds > 0 ? (durationSeconds ~/ 5) : 0}';
}

class ParsedPlaylistImport {
  const ParsedPlaylistImport({
    required this.suggestedName,
    required this.sourceFormat,
    required this.tracks,
    this.tabular,
    this.backupPlaylists,
  });

  final String suggestedName;
  final String sourceFormat;
  final List<ImportedTrackRow> tracks;
  final TabularPlaylistData? tabular;
  final List<UserPlaylist>? backupPlaylists;
}

/// Column mapping indices for CSV / TXT / XLSX imports.
class ColumnMapping {
  const ColumnMapping({
    this.titleCol,
    this.artistCol,
    this.albumCol,
    this.durationCol,
    this.isrcCol,
    this.urlCol,
    this.youtubeIdCol,
    this.artworkCol,
  });

  final int? titleCol;
  final int? artistCol;
  final int? albumCol;
  final int? durationCol;
  final int? isrcCol;
  final int? urlCol;
  final int? youtubeIdCol;
  final int? artworkCol;

  ColumnMapping copyWith({
    int? titleCol,
    int? artistCol,
    int? albumCol,
    int? durationCol,
    int? isrcCol,
    int? urlCol,
    int? youtubeIdCol,
    int? artworkCol,
  }) =>
      ColumnMapping(
        titleCol: titleCol ?? this.titleCol,
        artistCol: artistCol ?? this.artistCol,
        albumCol: albumCol ?? this.albumCol,
        durationCol: durationCol ?? this.durationCol,
        isrcCol: isrcCol ?? this.isrcCol,
        urlCol: urlCol ?? this.urlCol,
        youtubeIdCol: youtubeIdCol ?? this.youtubeIdCol,
        artworkCol: artworkCol ?? this.artworkCol,
      );
}

/// Free, dependency-light playlist importer/exporter supporting:
/// - Import: `.xlsx`, `.csv` (UTF-8 BOM, quoted commas), Apple Music `.xml`,
///   tab-delimited `.txt`, `.json` (Zylo backup), `.m3u` / `.m3u8`.
/// - Export: `.csv` (UTF-8 with BOM for Excel Unicode/Hindi), `.json`, `.m3u8`, `.txt`.
class PlaylistIoService {
  const PlaylistIoService();

  static String stripBom(String input) =>
      input.startsWith('\uFEFF') ? input.substring(1) : input;

  /// Parses an imported file by extension from raw bytes.
  ParsedPlaylistImport parseFileBytes({
    required String fileName,
    required Uint8List bytes,
  }) {
    final lower = fileName.toLowerCase();
    final baseName = fileName
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    final suggestedName = baseName.isEmpty ? 'Imported Playlist' : baseName;

    if (lower.endsWith('.xls')) {
      throw const FormatException(
        'Legacy .xls format is not supported directly. Please re-save it as .xlsx or .csv and pick it again.',
      );
    }

    if (lower.endsWith('.xlsx')) {
      final tabular = parseXlsxBytes(bytes, suggestedName: suggestedName);
      final mapping = autoDetectColumns(tabular.headers);
      return ParsedPlaylistImport(
        suggestedName: suggestedName,
        sourceFormat: 'XLSX',
        tabular: tabular,
        tracks: rowsToTracks(tabular, mapping),
      );
    }

    final text = stripBom(utf8.decode(bytes, allowMalformed: true));

    if (lower.endsWith('.json')) {
      return parseJsonBackup(text, suggestedName: suggestedName);
    }

    if (lower.endsWith('.xml')) {
      return parseAppleMusicXml(text, suggestedName: suggestedName);
    }

    if (lower.endsWith('.m3u') || lower.endsWith('.m3u8')) {
      return parseM3u(text, suggestedName: suggestedName);
    }

    if (lower.endsWith('.tsv') || lower.endsWith('.txt')) {
      final hasTabs = text.split('\n').take(3).any((l) => l.contains('\t'));
      final delimiter = hasTabs ? '\t' : ',';
      final tabular = parseDelimited(
        text,
        delimiter: delimiter,
        suggestedName: suggestedName,
        sourceFormat: hasTabs ? 'TXT/TSV' : 'CSV',
      );
      final mapping = autoDetectColumns(tabular.headers);
      return ParsedPlaylistImport(
        suggestedName: suggestedName,
        sourceFormat: tabular.sourceFormat,
        tabular: tabular,
        tracks: rowsToTracks(tabular, mapping),
      );
    }

    // Default to CSV parsing.
    final tabular = parseDelimited(
      text,
      delimiter: ',',
      suggestedName: suggestedName,
      sourceFormat: 'CSV',
    );
    final mapping = autoDetectColumns(tabular.headers);
    return ParsedPlaylistImport(
      suggestedName: suggestedName,
      sourceFormat: 'CSV',
      tabular: tabular,
      tracks: rowsToTracks(tabular, mapping),
    );
  }

  // ---------------------------------------------------------------------------
  // XLSX Parser (lightweight ZIP + XML)
  // ---------------------------------------------------------------------------

  TabularPlaylistData parseXlsxBytes(
    Uint8List bytes, {
    required String suggestedName,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);

    final sharedStrings = <String>[];
    final sharedFile = archive.findFile('xl/sharedStrings.xml');
    if (sharedFile != null) {
      final doc = XmlDocument.parse(
        utf8.decode(sharedFile.content as List<int>, allowMalformed: true),
      );
      for (final si in doc.findAllElements('si')) {
        final buf = StringBuffer();
        for (final t in si.findAllElements('t')) {
          buf.write(t.innerText);
        }
        sharedStrings.add(buf.toString());
      }
    }

    ArchiveFile? sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
    if (sheetFile == null) {
      for (final f in archive.files) {
        if (f.name.startsWith('xl/worksheets/sheet') &&
            f.name.endsWith('.xml')) {
          sheetFile = f;
          break;
        }
      }
    }
    if (sheetFile == null) {
      throw const FormatException('No worksheet found inside .xlsx file.');
    }

    final sheetDoc = XmlDocument.parse(
      utf8.decode(sheetFile.content as List<int>, allowMalformed: true),
    );

    final allRows = <List<String>>[];
    for (final rowEl in sheetDoc.findAllElements('row')) {
      final cells = <int, String>{};
      var maxCol = -1;
      for (final c in rowEl.findElements('c')) {
        final ref = c.getAttribute('r') ?? '';
        final colIdx = _excelColRefToIndex(ref);
        final resolvedCol = colIdx >= 0 ? colIdx : (maxCol + 1);
        if (resolvedCol > maxCol) maxCol = resolvedCol;

        final type = c.getAttribute('t') ?? '';
        String value = '';
        if (type == 's') {
          final vText = c.getElement('v')?.innerText ?? '';
          final idx = int.tryParse(vText.trim());
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            value = sharedStrings[idx];
          }
        } else if (type == 'inlineStr') {
          value = c.findAllElements('t').map((e) => e.innerText).join();
        } else {
          value = c.getElement('v')?.innerText ?? '';
        }
        cells[resolvedCol] = value.trim();
      }
      if (maxCol < 0) continue;
      final row = List<String>.generate(maxCol + 1, (i) => cells[i] ?? '');
      if (row.any((v) => v.isNotEmpty)) {
        allRows.add(row);
      }
    }

    if (allRows.isEmpty) {
      return TabularPlaylistData(
        headers: const [],
        rows: const [],
        suggestedName: suggestedName,
        sourceFormat: 'XLSX',
      );
    }

    return TabularPlaylistData(
      headers: allRows.first,
      rows: allRows.skip(1).toList(),
      suggestedName: suggestedName,
      sourceFormat: 'XLSX',
    );
  }

  static int _excelColRefToIndex(String ref) {
    final letters = ref.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    if (letters.isEmpty) return -1;
    var index = 0;
    for (var i = 0; i < letters.length; i++) {
      index = index * 26 + (letters.codeUnitAt(i) - 64);
    }
    return index - 1;
  }

  // ---------------------------------------------------------------------------
  // RFC 4180 CSV / TSV Parser
  // ---------------------------------------------------------------------------

  TabularPlaylistData parseDelimited(
    String rawText, {
    required String delimiter,
    required String suggestedName,
    required String sourceFormat,
  }) {
    final text = stripBom(rawText);
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i += 1;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delimiter) {
          currentRow.add(field.toString().trim());
          field.clear();
        } else if (ch == '\r') {
          continue;
        } else if (ch == '\n') {
          currentRow.add(field.toString().trim());
          field.clear();
          if (currentRow.any((c) => c.isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString().trim());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(currentRow);
      }
    }

    if (rows.isEmpty) {
      return TabularPlaylistData(
        headers: const [],
        rows: const [],
        suggestedName: suggestedName,
        sourceFormat: sourceFormat,
      );
    }

    return TabularPlaylistData(
      headers: rows.first,
      rows: rows.skip(1).toList(),
      suggestedName: suggestedName,
      sourceFormat: sourceFormat,
    );
  }

  ColumnMapping autoDetectColumns(List<String> headers) {
    int? findCol(List<String> patterns) {
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        for (final p in patterns) {
          if (h == p) return i;
        }
      }
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        for (final p in patterns) {
          if (h.contains(p)) return i;
        }
      }
      return null;
    }

    return ColumnMapping(
      titleCol: findCol([
        'track name',
        'song name',
        'title',
        'song',
        'track',
        'name',
      ]),
      artistCol: findCol([
        'artist name(s)',
        'artist names',
        'artist name',
        'artists',
        'artist',
        'singer',
        'performer',
      ]),
      albumCol: findCol([
        'album name',
        'album',
        'release',
      ]),
      durationCol: findCol([
        'duration (ms)',
        'duration_ms',
        'duration',
        'length',
        'total time',
        'time',
      ]),
      isrcCol: findCol(['isrc']),
      urlCol: findCol([
        'track uri',
        'spotify url',
        'youtube music url',
        'youtube url',
        'url',
        'uri',
        'link',
      ]),
      youtubeIdCol: findCol([
        'youtube id',
        'video id',
        'yt id',
        'videoid',
      ]),
      artworkCol: findCol([
        'image url',
        'artwork url',
        'thumbnail url',
        'thumbnail',
        'cover url',
        'cover',
        'artwork',
        'image',
      ]),
    );
  }

  static String _extractYouTubeVideoId(String rawId, String rawUrl) {
    final trimmedId = rawId.trim();
    if (RegExp(r'^[a-zA-Z0-9_-]{8,15}$').hasMatch(trimmedId)) {
      return trimmedId;
    }
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri != null) {
      final v = uri.queryParameters['v']?.trim() ?? '';
      if (RegExp(r'^[a-zA-Z0-9_-]{8,15}$').hasMatch(v)) return v;
      if (uri.host.contains('youtu.be') && uri.pathSegments.isNotEmpty) {
        final seg = uri.pathSegments.first.trim();
        if (RegExp(r'^[a-zA-Z0-9_-]{8,15}$').hasMatch(seg)) return seg;
      }
    }
    return '';
  }

  List<ImportedTrackRow> rowsToTracks(
    TabularPlaylistData data,
    ColumnMapping mapping,
  ) {
    final titleIdx = mapping.titleCol ?? 0;
    final out = <ImportedTrackRow>[];
    for (final row in data.rows) {
      String cell(int? idx) =>
          (idx != null && idx >= 0 && idx < row.length) ? row[idx].trim() : '';

      final title = cell(titleIdx);
      if (title.isEmpty) continue;
      final artist = cell(mapping.artistCol);
      final album = cell(mapping.albumCol);
      final rawDur = cell(mapping.durationCol);
      final durHeader = mapping.durationCol != null &&
              mapping.durationCol! < data.headers.length
          ? data.headers[mapping.durationCol!].toLowerCase()
          : '';
      final isrc = cell(mapping.isrcCol);
      final url = cell(mapping.urlCol);
      final rawYtId = cell(mapping.youtubeIdCol);
      final artworkUrl = cell(mapping.artworkCol);
      final durationSeconds =
          _parseDurationSeconds(rawDur, isMsHeader: durHeader.contains('ms'));
      final ytId = _extractYouTubeVideoId(rawYtId, url);

      // When the file already provides a YouTube video ID (e.g. YouTube Music
      // CSV exports like Favorite-mcwitz.csv), preserve it as a preMatchedTrack
      // so 100% of rows import instantly with zero missing songs or wrong artists.
      final Track? preMatched = ytId.isNotEmpty
          ? Track(
              id: 'yt_$ytId',
              title: title,
              artist: artist.isEmpty ? 'Unknown Artist' : artist,
              album: album.isEmpty ? data.suggestedName : album,
              artworkUrl: artworkUrl,
              duration: Duration(seconds: durationSeconds),
              source: 'youtube',
              youtubeVideoId: ytId,
            )
          : null;

      out.add(
        ImportedTrackRow(
          title: title,
          artist: artist,
          album: album,
          durationSeconds: durationSeconds,
          isrc: isrc,
          url: url,
          preMatchedTrack: preMatched,
        ),
      );
    }
    return out;
  }

  static int _parseDurationSeconds(String raw, {bool isMsHeader = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    if (trimmed.contains(':')) {
      final parts = trimmed.split(':').map((p) => int.tryParse(p.trim())).toList();
      if (parts.any((p) => p == null)) return 0;
      if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
      if (parts.length == 3) return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
      return 0;
    }
    final numVal = num.tryParse(trimmed);
    if (numVal == null || numVal <= 0) return 0;
    if (isMsHeader || numVal > 1200) {
      return (numVal / 1000).round();
    }
    return numVal.round();
  }

  // ---------------------------------------------------------------------------
  // Apple Music XML (plist)
  // ---------------------------------------------------------------------------

  ParsedPlaylistImport parseAppleMusicXml(
    String rawXml, {
    required String suggestedName,
  }) {
    final doc = XmlDocument.parse(stripBom(rawXml));
    final rootDict = doc.findAllElements('plist').firstOrNull?.getElement('dict');
    if (rootDict == null) {
      throw const FormatException('Invalid Apple Music XML plist file.');
    }

    final tracksDict = _findPlistDictValue(rootDict, 'Tracks');
    final out = <ImportedTrackRow>[];
    if (tracksDict is XmlElement && tracksDict.name.local == 'dict') {
      final children = tracksDict.childElements.toList();
      for (var i = 0; i + 1 < children.length; i += 2) {
        final trackDict = children[i + 1];
        if (trackDict.name.local != 'dict') continue;
        final map = _plistDictToMap(trackDict);
        final title = (map['Name'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final artist = (map['Artist'] ?? map['Album Artist'] ?? '').toString().trim();
        final album = (map['Album'] ?? '').toString().trim();
        final totalTimeMs = int.tryParse((map['Total Time'] ?? '0').toString()) ?? 0;
        out.add(
          ImportedTrackRow(
            title: title,
            artist: artist,
            album: album,
            durationSeconds: (totalTimeMs / 1000).round(),
          ),
        );
      }
    }

    var playlistName = suggestedName;
    final playlistsArr = _findPlistDictValue(rootDict, 'Playlists');
    if (playlistsArr is XmlElement && playlistsArr.name.local == 'array') {
      final firstDict = playlistsArr.findElements('dict').firstOrNull;
      if (firstDict != null) {
        final pMap = _plistDictToMap(firstDict);
        final name = (pMap['Name'] ?? '').toString().trim();
        if (name.isNotEmpty) playlistName = name;
      }
    }

    return ParsedPlaylistImport(
      suggestedName: playlistName,
      sourceFormat: 'Apple Music XML',
      tracks: out,
    );
  }

  XmlElement? _findPlistDictValue(XmlElement dict, String key) {
    final children = dict.childElements.toList();
    for (var i = 0; i + 1 < children.length; i += 2) {
      if (children[i].name.local == 'key' && children[i].innerText.trim() == key) {
        return children[i + 1];
      }
    }
    return null;
  }

  Map<String, String> _plistDictToMap(XmlElement dict) {
    final map = <String, String>{};
    final children = dict.childElements.toList();
    for (var i = 0; i + 1 < children.length; i += 2) {
      if (children[i].name.local == 'key') {
        map[children[i].innerText.trim()] = children[i + 1].innerText.trim();
      }
    }
    return map;
  }

  // ---------------------------------------------------------------------------
  // M3U / M3U8 Parser
  // ---------------------------------------------------------------------------

  ParsedPlaylistImport parseM3u(
    String rawText, {
    required String suggestedName,
  }) {
    final lines = stripBom(rawText)
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final tracks = <ImportedTrackRow>[];
    var pendingDuration = 0;
    String? pendingTitle;
    String? pendingArtist;

    for (final line in lines) {
      if (line.startsWith('#EXTINF:')) {
        final afterColon = line.substring('#EXTINF:'.length);
        final commaIdx = afterColon.indexOf(',');
        if (commaIdx >= 0) {
          final durPart = afterColon.substring(0, commaIdx).trim();
          pendingDuration = int.tryParse(durPart) ?? 0;
          final label = afterColon.substring(commaIdx + 1).trim();
          final dashIdx = label.indexOf(' - ');
          if (dashIdx > 0) {
            pendingArtist = label.substring(0, dashIdx).trim();
            pendingTitle = label.substring(dashIdx + 3).trim();
          } else {
            pendingTitle = label;
            pendingArtist = '';
          }
        }
      } else if (line.startsWith('#')) {
        continue;
      } else {
        if (pendingTitle != null && pendingTitle.isNotEmpty) {
          tracks.add(
            ImportedTrackRow(
              title: pendingTitle,
              artist: pendingArtist ?? '',
              durationSeconds: pendingDuration > 0 ? pendingDuration : 0,
              url: line.startsWith('http') ? line : '',
            ),
          );
          pendingTitle = null;
          pendingArtist = null;
          pendingDuration = 0;
        } else {
          final fileTitle = line
              .split(RegExp(r'[/\\]'))
              .last
              .replaceAll(RegExp(r'\.[^.]+$'), '')
              .trim();
          if (fileTitle.isNotEmpty) {
            tracks.add(ImportedTrackRow(title: fileTitle));
          }
        }
      }
    }

    return ParsedPlaylistImport(
      suggestedName: suggestedName,
      sourceFormat: 'M3U/M3U8',
      tracks: tracks,
    );
  }

  // ---------------------------------------------------------------------------
  // Zylo JSON Backup Parser
  // ---------------------------------------------------------------------------

  ParsedPlaylistImport parseJsonBackup(
    String rawText, {
    required String suggestedName,
  }) {
    final decoded = jsonDecode(stripBom(rawText));
    final playlists = <UserPlaylist>[];
    final rows = <ImportedTrackRow>[];

    List<dynamic> rawPlaylists = const [];
    if (decoded is Map<String, dynamic>) {
      if (decoded['playlists'] is List) {
        rawPlaylists = decoded['playlists'] as List;
      } else if (decoded['tracks'] is List) {
        rawPlaylists = [decoded];
      }
    } else if (decoded is List) {
      rawPlaylists = decoded;
    }

    for (final pItem in rawPlaylists.whereType<Map<String, dynamic>>()) {
      final pName = (pItem['name'] ?? suggestedName).toString().trim();
      final pTracks = <Track>[];
      final rawTracks = (pItem['tracks'] as List?) ?? const [];
      for (final tItem in rawTracks.whereType<Map<String, dynamic>>()) {
        try {
          final t = Track.fromJson(tItem);
          pTracks.add(t);
          rows.add(
            ImportedTrackRow(
              title: t.title,
              artist: t.artist,
              album: t.album,
              durationSeconds: t.duration.inSeconds,
              isrc: t.isrc ?? '',
              preMatchedTrack: t,
            ),
          );
        } catch (_) {}
      }
      playlists.add(
        UserPlaylist(
          id: (pItem['id'] ?? '').toString(),
          name: pName.isEmpty ? suggestedName : pName,
          description: (pItem['description'] ?? '').toString(),
          createdAt: DateTime.now(),
          tracks: pTracks,
        ),
      );
    }

    return ParsedPlaylistImport(
      suggestedName:
          playlists.isNotEmpty ? playlists.first.name : suggestedName,
      sourceFormat: 'Zylo JSON',
      tracks: rows,
      backupPlaylists: playlists,
    );
  }

  // ---------------------------------------------------------------------------
  // Exporters (CSV UTF-8 w/ BOM, JSON backup, M3U8, TXT)
  // ---------------------------------------------------------------------------

  String exportPlaylistsToCsv(List<UserPlaylist> playlists) {
    final buf = StringBuffer('\uFEFF'); // UTF-8 BOM for Excel Unicode/Hindi
    buf.writeln('Playlist,Title,Artist,Album,Duration,ISRC');
    for (final pl in playlists) {
      for (final t in pl.tracks) {
        buf.writeln([
          _csvCell(pl.name),
          _csvCell(t.title),
          _csvCell(t.artist),
          _csvCell(t.album),
          _csvCell('${t.duration.inSeconds}'),
          _csvCell(t.isrc ?? ''),
        ].join(','));
      }
    }
    return buf.toString();
  }

  String exportUnmatchedToCsv(List<ImportedTrackRow> rows) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Title,Artist,Album,Duration,ISRC');
    for (final r in rows) {
      buf.writeln([
        _csvCell(r.title),
        _csvCell(r.artist),
        _csvCell(r.album),
        _csvCell('${r.durationSeconds}'),
        _csvCell(r.isrc),
      ].join(','));
    }
    return buf.toString();
  }

  String exportPlaylistsToJson(List<UserPlaylist> playlists) {
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'Zylo',
      'exported_at': DateTime.now().toIso8601String(),
      'playlists': playlists
          .map((p) => {
                'id': p.id,
                'name': p.name,
                'description': p.description,
                'tracks': p.tracks.map((t) => t.toJson()).toList(),
              })
          .toList(),
    });
  }

  String exportPlaylistsToM3u8(List<UserPlaylist> playlists) {
    final buf = StringBuffer('#EXTM3U\n');
    for (final pl in playlists) {
      buf.writeln('#PLAYLIST:${pl.name}');
      for (final t in pl.tracks) {
        buf.writeln('#EXTINF:${t.duration.inSeconds},${t.artist} - ${t.title}');
        buf.writeln(
          t.youtubeVideoId != null && t.youtubeVideoId!.isNotEmpty
              ? 'https://www.youtube.com/watch?v=${t.youtubeVideoId}'
              : '${t.artist} - ${t.title}',
        );
      }
    }
    return buf.toString();
  }

  String exportPlaylistsToTxt(List<UserPlaylist> playlists) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Playlist\tTitle\tArtist\tAlbum\tDuration');
    for (final pl in playlists) {
      for (final t in pl.tracks) {
        buf.writeln(
          '${pl.name}\t${t.title}\t${t.artist}\t${t.album}\t${t.duration.inSeconds}',
        );
      }
    }
    return buf.toString();
  }

  String _csvCell(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  Future<void> shareExportedText({
    required String fileName,
    required String content,
    required String mimeType,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(utf8.encode(content));
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType, name: fileName)],
        text: 'Zylo Playlist Export: $fileName',
      ),
    );
  }
}
