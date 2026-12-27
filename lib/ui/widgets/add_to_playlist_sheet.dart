import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import 'album_art.dart';

Future<void> showAddToPlaylistSheet(BuildContext context, Track track) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: PulseTheme.surfaceElevated,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Text(
                'Add to Playlist',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: PulseTheme.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.add_rounded, color: PulseTheme.accent),
              ),
              title: const Text(
                'New Playlist…',
                style: TextStyle(
                  color: PulseTheme.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () async {
                final name = await showCreatePlaylistDialog(context);
                if (name != null && name.trim().isNotEmpty && context.mounted) {
                  final pl = await lib.createPlaylist(name);
                  await lib.addTrackToPlaylist(pl.id, track);
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Added "${track.title}" to "${pl.name}"'),
                      ),
                    );
                  }
                }
              },
            ),
            const Divider(height: 12),
            if (lib.playlists.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No playlists yet. Create your first one above!',
                    style: TextStyle(color: PulseTheme.textSecondary),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.4,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: lib.playlists.length,
                  itemBuilder: (ctx, i) {
                    final pl = lib.playlists[i];
                    final alreadyIn = pl.tracks.any((t) => t.id == track.id);
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      leading: AlbumArt(
                        url: pl.coverArtUrl,
                        size: 48,
                        borderRadius: 10,
                      ),
                      title: Text(
                        pl.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text('${pl.tracks.length} songs'),
                      trailing: alreadyIn
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: PulseTheme.accent,
                            )
                          : null,
                      onTap: () async {
                        await lib.addTrackToPlaylist(pl.id, track);
                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content:
                                  Text('Added "${track.title}" to "${pl.name}"'),
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<String?> showCreatePlaylistDialog(
  BuildContext context, {
  String initialValue = '',
  String title = 'New Playlist',
  String actionLabel = 'Create',
}) async {
  final controller = TextEditingController(text: initialValue);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'Playlist name'),
        onSubmitted: (value) => Navigator.pop(ctx, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: PulseTheme.accent),
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: Text(actionLabel),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}
