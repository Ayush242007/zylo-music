import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../services/metadata/metadata_service.dart';
import '../../services/playlist_io/playlist_io_service.dart';
import '../../services/stream_resolver/youtube_audio_resolver.dart';
import '../../state/library_controller.dart';

/// Playlists Import / Export screen supporting:
/// - Excel `.xlsx` (with inline `.xls` re-save prompt), `.csv`, Apple Music `.xml` / `.txt`,
///   `.json` (Zylo backup), and `.m3u` / `.m3u8`.
/// - Public YouTube / YouTube Music playlist URL import (best-effort, free).
/// - Column mapping preview, background track matching progress, duplicate skip,
///   and unmatched CSV export.
class PlaylistImportExportScreen extends StatefulWidget {
  const PlaylistImportExportScreen({super.key});

  @override
  State<PlaylistImportExportScreen> createState() =>
      _PlaylistImportExportScreenState();
}

class _PlaylistImportExportScreenState
    extends State<PlaylistImportExportScreen> {
  final PlaylistIoService _io = const PlaylistIoService();
  final TextEditingController _linkCtrl = TextEditingController();
  final TextEditingController _playlistNameCtrl = TextEditingController();

  ParsedPlaylistImport? _pending;
  ColumnMapping? _mapping;
  String? _statusMessage;
  String? _hintMessage;

  bool _isMatching = false;
  int _matchedCount = 0;
  int _totalToMatch = 0;
  List<ImportedTrackRow> _unmatched = const [];

  @override
  void dispose() {
    _linkCtrl.dispose();
    _playlistNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() {
      _statusMessage = null;
      _hintMessage = null;
      _unmatched = const [];
    });

    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final picked = files.first;
      final name = picked.name;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _hintMessage = 'Could not read the selected file.');
        return;
      }

      final parsed = _io.parseFileBytes(fileName: name, bytes: bytes);
      setState(() {
        _pending = parsed;
        _playlistNameCtrl.text = parsed.suggestedName;
        _mapping = parsed.tabular != null
            ? _io.autoDetectColumns(parsed.tabular!.headers)
            : null;
        _statusMessage =
            'Loaded ${parsed.tracks.length} tracks from ${parsed.sourceFormat}.';
      });
    } on FormatException catch (e) {
      setState(() => _hintMessage = e.message);
    } catch (e) {
      setState(() => _hintMessage = 'Could not open file. Try .xlsx, .csv, .xml, .json, or .m3u8.');
    }
  }

  Future<void> _importPublicLink() async {
    final raw = _linkCtrl.text.trim();
    if (raw.isEmpty) return;
    final lower = raw.toLowerCase();

    if (lower.contains('spotify.com') || lower.contains('music.apple.com')) {
      setState(() {
        _hintMessage = lower.contains('spotify.com')
            ? 'Spotify links require no-login export: export your playlist as .csv or .xlsx (e.g., Exportify) and tap Pick Playlist File above.'
            : 'Apple Music links require no-login export: export your playlist as .xml or .txt from Apple Music/iTunes and tap Pick Playlist File above.';
      });
      return;
    }

    setState(() {
      _hintMessage = null;
      _statusMessage = 'Loading public playlist…';
      _isMatching = true;
    });

    try {
      final yt = YouTubeAudioResolver();
      final res = await yt.fetchPublicPlaylist(raw);
      yt.dispose();
      final rows = res.tracks
          .map(
            (t) => ImportedTrackRow(
              title: t.title,
              artist: t.artist,
              album: t.album,
              durationSeconds: t.duration.inSeconds,
              preMatchedTrack: t,
            ),
          )
          .toList();
      if (!mounted) return;
      setState(() {
        _isMatching = false;
        _pending = ParsedPlaylistImport(
          suggestedName: res.title,
          sourceFormat: 'Public Link',
          tracks: rows,
        );
        _playlistNameCtrl.text = res.title;
        _mapping = null;
        _statusMessage = 'Loaded ${rows.length} tracks from link.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isMatching = false;
        _statusMessage = null;
        _hintMessage = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _runImport() async {
    final pending = _pending;
    if (pending == null || _isMatching) return;

    final lib = context.read<LibraryController>();
    final metadata = context.read<MetadataService>();

    final rows = (pending.tabular != null && _mapping != null)
        ? _io.rowsToTracks(pending.tabular!, _mapping!)
        : pending.tracks;

    if (rows.isEmpty) {
      setState(() => _hintMessage = 'No tracks found to import.');
      return;
    }

    final playlistName = _playlistNameCtrl.text.trim().isEmpty
        ? pending.suggestedName
        : _playlistNameCtrl.text.trim();

    setState(() {
      _isMatching = true;
      _matchedCount = 0;
      _totalToMatch = rows.length;
      _unmatched = const [];
      _hintMessage = null;
    });

    final created = await lib.createPlaylist(playlistName);
    final seen = <String>{};
    final unmatched = <ImportedTrackRow>[];
    var added = 0;

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (!seen.add(row.dedupeKey)) {
        if (mounted) {
          setState(() => _matchedCount = i + 1);
        }
        continue;
      }

      Track? matched = row.preMatchedTrack;
      if (matched == null) {
        try {
          matched = await metadata.matchImportedTrack(
            title: row.title,
            artist: row.artist,
            album: row.album,
            durationSeconds: row.durationSeconds,
          );
          // Gentle pacing avoids rate-limiting public APIs on large playlists.
          if (i + 1 < rows.length) {
            await Future<void>.delayed(const Duration(milliseconds: 45));
          }
        } catch (_) {}
      }

      if (matched != null) {
        await lib.addTrackToPlaylist(created.id, matched);
        added += 1;
      } else {
        unmatched.add(row);
      }

      if (mounted) {
        setState(() => _matchedCount = i + 1);
      }
    }

    if (!mounted) return;
    setState(() {
      _isMatching = false;
      _unmatched = unmatched;
      _pending = null;
      _statusMessage =
          'Imported $added tracks into "$playlistName"${unmatched.isNotEmpty ? ' • ${unmatched.length} unmatched' : ''}.';
    });
  }

  Future<void> _export(List<UserPlaylist> playlists, String format) async {
    if (playlists.isEmpty) {
      setState(() => _hintMessage = 'No playlists to export yet.');
      return;
    }
    final safeName = playlists.length == 1
        ? playlists.first.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        : 'zylo_all_playlists';
    try {
      switch (format) {
        case 'csv':
          await _io.shareExportedText(
            fileName: '$safeName.csv',
            content: _io.exportPlaylistsToCsv(playlists),
            mimeType: 'text/csv',
          );
          break;
        case 'json':
          await _io.shareExportedText(
            fileName: '$safeName.json',
            content: _io.exportPlaylistsToJson(playlists),
            mimeType: 'application/json',
          );
          break;
        case 'm3u8':
          await _io.shareExportedText(
            fileName: '$safeName.m3u8',
            content: _io.exportPlaylistsToM3u8(playlists),
            mimeType: 'audio/x-mpegurl',
          );
          break;
        case 'txt':
          await _io.shareExportedText(
            fileName: '$safeName.txt',
            content: _io.exportPlaylistsToTxt(playlists),
            mimeType: 'text/plain',
          );
          break;
      }
    } catch (_) {
      if (mounted) {
        setState(() => _hintMessage = 'Export failed on this device.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final playlists = lib.playlists;
    final pending = _pending;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Playlists Import / Export',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          // IMPORT FILE CARD
          _SectionCard(
            title: 'Import From File',
            subtitle: 'Excel (.xlsx), CSV, Apple Music XML/TXT, JSON backup, M3U/M3U8',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: PulseTheme.accent,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text(
                    'Pick Playlist File',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onPressed: _isMatching ? null : _pickFile,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _linkCtrl,
                  decoration: InputDecoration(
                    labelText: 'Or paste public playlist link',
                    hintText: 'https://www.youtube.com/playlist?list=…',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: _isMatching ? null : _importPublicLink,
                    ),
                  ),
                  onSubmitted: (_) => _importPublicLink(),
                ),
              ],
            ),
          ),

          if (_hintMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
              ),
              child: Text(
                _hintMessage!,
                style: const TextStyle(color: Color(0xFFFFD180), fontSize: 12.5),
              ),
            ),
          ],

          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF30D158).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF30D158).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _statusMessage!,
                style: const TextStyle(color: Color(0xFF7CE8A6), fontSize: 12.5),
              ),
            ),
          ],

          if (_isMatching && _totalToMatch > 0) ...[
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Matching Tracks…',
              subtitle: '$_matchedCount / $_totalToMatch tracks matched',
              child: LinearProgressIndicator(
                value: _totalToMatch > 0 ? _matchedCount / _totalToMatch : null,
                color: PulseTheme.accent,
                backgroundColor: Colors.white12,
              ),
            ),
          ],

          if (pending != null && !_isMatching) ...[
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Import Preview (${pending.sourceFormat})',
              subtitle: '${pending.tracks.length} tracks detected',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _playlistNameCtrl,
                    decoration: const InputDecoration(labelText: 'Playlist Name'),
                  ),
                  if (pending.tabular != null &&
                      pending.tabular!.headers.isNotEmpty &&
                      _mapping != null) ...[
                    const SizedBox(height: 12),
                    _ColumnDropdown(
                      label: 'Title Column',
                      headers: pending.tabular!.headers,
                      value: _mapping!.titleCol,
                      onChanged: (idx) => setState(() {
                        _mapping = _mapping!.copyWith(titleCol: idx);
                      }),
                    ),
                    const SizedBox(height: 8),
                    _ColumnDropdown(
                      label: 'Artist Column',
                      headers: pending.tabular!.headers,
                      value: _mapping!.artistCol,
                      onChanged: (idx) => setState(() {
                        _mapping = _mapping!.copyWith(artistCol: idx);
                      }),
                    ),
                    const SizedBox(height: 8),
                    _ColumnDropdown(
                      label: 'Album Column',
                      headers: pending.tabular!.headers,
                      value: _mapping!.albumCol,
                      onChanged: (idx) => setState(() {
                        _mapping = _mapping!.copyWith(albumCol: idx);
                      }),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    'Sample Tracks:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: PulseTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...((pending.tabular != null && _mapping != null)
                          ? _io.rowsToTracks(pending.tabular!, _mapping!)
                          : pending.tracks)
                      .take(4)
                      .map(
                        (t) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '• ${t.title}${t.artist.isNotEmpty ? " — ${t.artist}" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: PulseTheme.accent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: _runImport,
                    child: const Text(
                      'Import Playlist',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_unmatched.isNotEmpty) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: Text('Export ${_unmatched.length} Unmatched Tracks (.csv)'),
              onPressed: () => _io.shareExportedText(
                fileName: 'zylo_unmatched.csv',
                content: _io.exportUnmatchedToCsv(_unmatched),
                mimeType: 'text/csv',
              ),
            ),
          ],

          const SizedBox(height: 24),

          // EXPORT CARD
          _SectionCard(
            title: 'Export All Playlists (${playlists.length})',
            subtitle: 'UTF-8 with BOM for Excel Unicode / Hindi support',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _export(playlists, 'csv'),
                  child: const Text('CSV'),
                ),
                OutlinedButton(
                  onPressed: () => _export(playlists, 'json'),
                  child: const Text('JSON Backup'),
                ),
                OutlinedButton(
                  onPressed: () => _export(playlists, 'm3u8'),
                  child: const Text('M3U8'),
                ),
                OutlinedButton(
                  onPressed: () => _export(playlists, 'txt'),
                  child: const Text('TXT'),
                ),
              ],
            ),
          ),

          if (playlists.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'EXPORT SINGLE PLAYLIST',
              style: TextStyle(
                color: PulseTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 8),
            ...playlists.map(
              (pl) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: PulseTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PulseTheme.hairline),
                ),
                child: ListTile(
                  title: Text(
                    pl.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${pl.tracks.length} tracks'),
                  trailing: PopupMenuButton<String>(
                    color: PulseTheme.surfaceElevated,
                    onSelected: (fmt) => _export([pl], fmt),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'csv', child: Text('Export CSV')),
                      PopupMenuItem(value: 'json', child: Text('Export JSON')),
                      PopupMenuItem(value: 'm3u8', child: Text('Export M3U8')),
                      PopupMenuItem(value: 'txt', child: Text('Export TXT')),
                    ],
                    icon: const Icon(Icons.share_rounded),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PulseTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PulseTheme.hairline, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: const TextStyle(
              color: PulseTheme.textSecondary,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ColumnDropdown extends StatelessWidget {
  const _ColumnDropdown({
    required this.label,
    required this.headers,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<String> headers;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        DropdownButton<int?>(
          value: value != null && value! < headers.length ? value : null,
          dropdownColor: PulseTheme.surfaceElevated,
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('None')),
            ...List.generate(
              headers.length,
              (i) => DropdownMenuItem<int?>(
                value: i,
                child: Text(
                  headers[i].isEmpty ? 'Col ${i + 1}' : headers[i],
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }
}
