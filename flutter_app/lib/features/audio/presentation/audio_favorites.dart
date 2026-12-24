import 'package:material_ui/material_ui.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../data/spoken_directory.dart';
import '../domain/radio_station.dart';
import '../domain/spoken_show.dart';
import 'spoken_screen.dart';

typedef _SavedAudio = (List<RadioStation>, List<SpokenShow>);

class AudioFavorites extends StatefulWidget {
  const AudioFavorites({
    required this.radio,
    required this.spoken,
    required this.player,
    super.key,
  });

  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final QuickiesAudioHandler player;

  @override
  State<AudioFavorites> createState() => _AudioFavoritesState();
}

class _AudioFavoritesState extends State<AudioFavorites> {
  late Future<_SavedAudio> _saved = _read();

  Future<_SavedAudio> _read() async => (
    await widget.radio.local(Buckets.stations),
    await widget.spoken.favorites(),
  );

  void _reload() {
    if (mounted) setState(() => _saved = _read());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.player.visibility,
    builder: (context, _) => _entries(context),
  );

  Widget _entries(BuildContext context) => FutureBuilder<_SavedAudio>(
    future: _saved,
    builder: (BuildContext context, AsyncSnapshot<_SavedAudio> snapshot) {
      if (snapshot.hasError) {
        return Center(child: TextButton(onPressed: _reload, child: const Text('Retry saved audio')));
      }
      final _SavedAudio? saved = snapshot.data;
      if (saved == null) return const Center(child: CircularProgressIndicator());
      final hidden = widget.player.visibility.hidden;
      final stations = saved.$1.where((s) => !hidden.contains(s.item.id)).toList();
      final shows = saved.$2.where((s) => !hidden.contains(s.id)).toList();
      if (stations.isEmpty && shows.isEmpty) return const Center(child: Text('No saved audio yet'));
      return ListView.builder(
        itemCount: stations.length + shows.length,
        itemBuilder: (BuildContext context, int index) {
          if (index < stations.length) {
            final RadioStation station = stations[index];
            return _entry(
              id: station.item.id, title: station.item.title, metadata: station.subtitle, icon: Icons.radio_outlined,
              onOpen: () async {
                await widget.radio.save(Buckets.recentStations, station);
                await widget.player.open(stations.take(index + 5).map((s) => s.playbackItem).toList(), index: index);
              },
              onRemove: () => widget.radio.remove(Buckets.stations, station),
            );
          }
          final SpokenShow show = shows[index - stations.length];
          return _entry(
            id: show.id, title: show.title, metadata: show.subtitle,
            icon: show.briefing ? Icons.headphones_outlined : Icons.podcasts,
            onOpen: () => show.briefing
                ? _playBriefing(shows.skip(index - stations.length).where((s) => s.briefing).take(3).toList()) : openPodcastEpisodes(context, show, widget.spoken, widget.player),
            onRemove: () => widget.spoken.toggleFavorite(show),
          );
        },
      );
    },
  );

  Future<void> _playBriefing(List<SpokenShow> shows) async {
    final List<AudioItem> tracks = await widget.spoken.latest(shows);
    if (!mounted) return;
    if (tracks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No recent briefing available')));
    } else {
      await widget.player.open(tracks, singleBrief: true);
    }
  }

  Widget _entry({
    required String id,
    required String title,
    required String metadata,
    required IconData icon,
    required Future<void> Function() onOpen,
    required Future<void> Function() onRemove,
  }) => ListTile(
    leading: Icon(icon),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: ValueListenableBuilder<AudioSnapshot>(
      valueListenable: widget.player.transport,
      builder: (_, state, _) => state.unavailable.contains(id)
          ? const Text(streamRetry, style: TextStyle(color: Color(0xffff8080)))
          : Text(metadata, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
    onTap: onOpen,
    trailing: IconButton(
      tooltip: 'Remove favorite',
      icon: Icon(Icons.favorite, color: Theme.of(context).colorScheme.primary),
      onPressed: () async {
        await onRemove();
        _reload();
      },
    ),
  );
}
