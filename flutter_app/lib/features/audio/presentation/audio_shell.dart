import 'package:material_ui/material_ui.dart';

import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../data/spoken_directory.dart';
import '../domain/audio_filter_options.dart';
import 'audio_favorites.dart';
import 'radio_screen.dart';
import 'spoken_screen.dart';

class QuickiesAudioScreen extends StatelessWidget {
  const QuickiesAudioScreen({required this.radio, required this.spoken, required this.player, required this.filters, super.key});

  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final QuickiesAudioHandler player;
  final AudioFilterOptions filters;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: <Widget>[
        const TabBar(tabs: <Widget>[
          Tab(icon: Icon(Icons.radio_outlined), text: 'Radio'),
          Tab(icon: Icon(Icons.headphones_outlined), text: 'News Briefs'),
          Tab(icon: Icon(Icons.podcasts), text: 'Podcasts'),
        ]),
        Expanded(child: TabBarView(children: <Widget>[
          RadioScreen(directory: radio, player: player, favoriteList: _favorites(), filters: filters),
          SpokenScreen(briefings: true, directory: spoken, player: player, favoriteList: _favorites(), filters: filters),
          SpokenScreen(briefings: false, directory: spoken, player: player, favoriteList: _favorites(), filters: filters),
        ])),
      ],
    ),
  );

  Widget _favorites() => AudioFavorites(radio: radio, spoken: spoken, player: player);
}

class QuickiesMiniPlayer extends StatelessWidget {
  const QuickiesMiniPlayer({required this.player, super.key});

  final QuickiesAudioHandler player;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AudioSnapshot>(
    valueListenable: player.snapshot,
    builder: (BuildContext context, AudioSnapshot state, Widget? child) {
      if (state.current == null) return const SizedBox.shrink();
      return ListTile(
        dense: true,
        title: Text(state.current!.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(state.error ?? (state.loading ? 'Buffering…' : state.current!.publisher), maxLines: 1),
        onTap: () => showModalBottomSheet<void>(context: context, builder: (_) => _Controls(player: player)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          IconButton(tooltip: state.playing ? 'Pause' : 'Play',
            icon: Icon(state.playing ? Icons.pause_circle_outline : Icons.play_circle_outline),
            onPressed: state.playing ? player.pause : player.play),
          IconButton(tooltip: 'Close player', icon: const Icon(Icons.close), onPressed: player.stop),
        ]),
      );
    },
  );
}

class _Controls extends StatelessWidget {
  const _Controls({required this.player});

  final QuickiesAudioHandler player;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ValueListenableBuilder<AudioSnapshot>(
      valueListenable: player.snapshot,
      builder: (BuildContext context, AudioSnapshot state, Widget? child) {
        final bool spoken = state.current?.live == false;
        final int duration = state.duration?.inMilliseconds ?? 0;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(state.current?.title ?? '', style: Theme.of(context).textTheme.titleLarge),
              if (spoken && duration > 0)
                Slider(
                  value: state.position.inMilliseconds.clamp(0, duration).toDouble(),
                  max: duration.toDouble(),
                  onChanged: (double position) => player.seek(Duration(milliseconds: position.round())),
                ),
              if (spoken) Text('${_stamp(state.position)} / ${_stamp(state.duration ?? Duration.zero)}'),
              Wrap(
                alignment: WrapAlignment.center,
                children: <Widget>[
                  IconButton(tooltip: 'Previous', icon: const Icon(Icons.skip_previous), onPressed: player.skipToPrevious),
                  if (spoken) IconButton(tooltip: 'Rewind 15 seconds', icon: const Icon(Icons.replay_10),
                    onPressed: () => player.seek(state.position - const Duration(seconds: 15))),
                  IconButton(tooltip: state.playing ? 'Pause' : 'Play', icon: Icon(state.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: state.playing ? player.pause : player.play),
                  if (spoken) IconButton(tooltip: 'Forward 30 seconds', icon: const Icon(Icons.forward_30),
                    onPressed: () => player.seek(state.position + const Duration(seconds: 30))),
                  IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next), onPressed: player.skipToNext),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: <Widget>[
                  if (spoken) PopupMenuButton<double>(
                    onSelected: player.setSpeed,
                    itemBuilder: (_) => <PopupMenuEntry<double>>[
                      for (final double speed in <double>[.75, 1, 1.25, 1.5, 1.75, 2])
                        PopupMenuItem<double>(value: speed, child: Text('$speed×')),
                    ],
                    child: Padding(padding: const EdgeInsets.all(12), child: Text('${state.speed}×')),
                  ),
                  PopupMenuButton<int>(
                    onSelected: (int minutes) => player.sleepAfter(minutes == 0 ? null : Duration(minutes: minutes)),
                    itemBuilder: (_) => <PopupMenuEntry<int>>[
                      for (final int minutes in <int>[0, 15, 30, 45, 60])
                        PopupMenuItem<int>(value: minutes, child: Text(minutes == 0 ? 'Off' : '$minutes min')),
                    ],
                    child: const Padding(padding: EdgeInsets.all(12), child: Text('Sleep timer')),
                  ),
                ],
              ),
              if (state.total > 1) ReorderableListView.builder(
                shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                itemCount: state.total,
                onReorderItem: player.reorder,
                itemBuilder: (BuildContext context, int index) => ListTile(
                  key: ValueKey<String>(player.items[index].id),
                  selected: state.index == index,
                  title: Text(player.items[index].title),
                  onTap: () => player.skipToQueueItem(index),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  String _stamp(Duration time) => '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';
}
