import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_art.dart';
import '../widgets/track_tile.dart';

class AlbumArtistScreen extends StatefulWidget {
  const AlbumArtistScreen._({
    this.album,
    this.artist,
  });

  const AlbumArtistScreen.album({required Album album}) : this._(album: album);
  const AlbumArtistScreen.artist({required Artist artist})
      : this._(artist: artist);

  final Album? album;
  final Artist? artist;

  @override
  State<AlbumArtistScreen> createState() => _AlbumArtistScreenState();
}

class _AlbumArtistScreenState extends State<AlbumArtistScreen> {
  late Future<List<Track>> _tracksFuture;

  @override
  void initState() {
    super.initState();
    final lib = context.read<LibraryController>();
    _tracksFuture = widget.album != null
        ? lib.getAlbumTracks(widget.album!)
        : lib.getArtistTopTracks(widget.artist!);
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final isAlbum = widget.album != null;
    final title = isAlbum ? widget.album!.title : widget.artist!.name;
    final subtitle = isAlbum
        ? widget.album!.artist
        : 'Top Songs';
    final artUrl =
        isAlbum ? widget.album!.highResArtworkUrl : widget.artist!.pictureUrl;

    return Scaffold(
      appBar: AppBar(title: const SizedBox.shrink()),
      body: FutureBuilder<List<Track>>(
        future: _tracksFuture,
        builder: (context, snapshot) {
          final tracks = snapshot.data ?? const [];
          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Column(
                    children: [
                      AlbumArt(
                        url: artUrl,
                        size: 196,
                        borderRadius: isAlbum ? 18 : 98,
                        isCircular: !isAlbum,
                        elevation: 14,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: PulseTheme.accent,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (tracks.isNotEmpty)
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: PulseTheme.accent,
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () => player.playQueue(tracks),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text(
                                  'Play',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: PulseTheme.surfaceElevated,
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () {
                                  final shuffled = List<Track>.from(tracks)
                                    ..shuffle();
                                  player.playQueue(shuffled);
                                },
                                icon: const Icon(Icons.shuffle_rounded),
                                label: const Text(
                                  'Shuffle',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              if (snapshot.connectionState == ConnectionState.waiting)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(
                      child:
                          CircularProgressIndicator(color: PulseTheme.accent),
                    ),
                  ),
                )
              else if (tracks.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(
                      child: Text(
                        'No tracks found.',
                        style: TextStyle(color: PulseTheme.textSecondary),
                      ),
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return TrackTile(
                      track: track,
                      showArtwork: !isAlbum,
                      indexNumber: isAlbum ? index + 1 : null,
                      onTap: () => player.playQueue(
                        tracks,
                        initialIndex: index,
                      ),
                    );
                  },
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          );
        },
      ),
    );
  }
}
