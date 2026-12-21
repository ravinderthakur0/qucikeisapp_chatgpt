import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../data/spoken_directory.dart';
import '../domain/audio_filter_options.dart';
import 'audio_favorites.dart';
import 'radio_screen.dart';
import 'spoken_screen.dart';

class QuickiesAudioScreen extends StatefulWidget {
  const QuickiesAudioScreen({
    required this.player,
    this.radio,
    this.spoken,
    this.filters,
    this.country = '',
    super.key,
  });

  final String country;
  final RadioDirectory? radio;
  final SpokenDirectory? spoken;
  final QuickiesAudioHandler player;
  final AudioFilterOptions? filters;

  @override
  State<QuickiesAudioScreen> createState() => _QuickiesAudioScreenState();
}

class _QuickiesAudioScreenState extends State<QuickiesAudioScreen> {
  int _tab = 0;

  final _pages = PageController();
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildReady(
    context,
    radio: widget.radio!,
    spoken: widget.spoken!,
    filters: widget.filters!,
  );

  Widget _buildReady(
    BuildContext context, {
    required RadioDirectory radio,
    required SpokenDirectory spoken,
    required AudioFilterOptions filters,
  }) => Column(
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Row(
          children: <Widget>[
            _tabButton(0, Icons.radio_outlined, 'Radio'),
            const SizedBox(width: 6),
            _tabButton(1, Icons.headphones_outlined, 'News Briefs'),
            const SizedBox(width: 6),
            _tabButton(2, Icons.podcasts_outlined, 'Podcasts'),
          ],
        ),
      ),
      Expanded(
        child: PageView(
          controller: _pages,
          onPageChanged: (index) => setState(() => _tab = index),
          children: <Widget>[
            TickerMode(
              enabled: _tab == 0,
              child: RadioScreen(
                country: widget.country,
                key: ValueKey(widget.country),
                directory: radio,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),

            TickerMode(
              enabled: _tab == 1,
              child: SpokenScreen(
                briefings: true,
                country: widget.country,
                key: ValueKey(widget.country),
                directory: spoken,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),

            TickerMode(
              enabled: _tab == 2,
              child: SpokenScreen(
                briefings: false,
                directory: spoken,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),
          ].map((child) => _AudioPage(child: child)).toList(),
        ),
      ),
      QuickiesMiniPlayer(player: widget.player),
    ],
  );

  Widget _tabButton(int index, IconData icon, String label) {
    final bool active = _tab == index;
    return Expanded(
      child: Material(
        color: active ? const Color(0xFF1F1213) : const Color(0xFF151515),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active ? QuickiesColors.red : const Color(0xFF343434),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if ((_tab - index).abs() > 1) {
              _pages.jumpToPage(index);
            } else {
              _pages.animateToPage(
                index,
                duration: const Duration(milliseconds: 190),
                curve: Curves.easeOut,
              );
            }
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  icon,
                  size: 22,
                  color: active ? QuickiesColors.red : QuickiesColors.muted,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? QuickiesColors.red : QuickiesColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _favorites(RadioDirectory radio, SpokenDirectory spoken) =>
      AudioFavorites(radio: radio, spoken: spoken, player: widget.player);
}

String _stationStatus(AudioSnapshot state) => state.stationOffline
    ? 'Station offline. Try again later.'
    : 'Station unavailable. Try again later.';

TextStyle? _stationStatusStyle(AudioSnapshot state) =>
    state.current?.live == true && state.stationOffline
    ? const TextStyle(color: Color(0xFFD4AD68))
    : null;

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
        title: Text(
          state.current!.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          (state.error != null && state.current!.live
              ? _stationStatus(state)
              : state.error) ??
              (state.loading ? 'Buffering…' : state.current!.publisher),
          style: _stationStatusStyle(state),
          maxLines: 1,
        ),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          builder: (_) => _Controls(player: player),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: state.error != null ? 'Retry' : (state.playing ? 'Pause' : 'Play'),
              icon: Icon(
                state.playing
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
              ),
              onPressed: state.playing && state.error == null ? player.pause : player.play,
            ),
            IconButton(
              tooltip: 'Close player',
              icon: const Icon(Icons.close),
              onPressed: player.stop,
            ),
          ],
        ),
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
              Text(
                state.current?.title ?? '',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (state.error != null && state.current?.live == true)
                Text(_stationStatus(state), style: _stationStatusStyle(state)),
              if (spoken && duration > 0)
                Slider(
                  value: state.position.inMilliseconds
                      .clamp(0, duration)
                      .toDouble(),
                  max: duration.toDouble(),
                  onChanged: (double position) =>
                      player.seek(Duration(milliseconds: position.round())),
                ),
              if (spoken)
                Text(
                  '${_stamp(state.position)} / ${_stamp(state.duration ?? Duration.zero)}',
                ),
              Wrap(
                alignment: WrapAlignment.center,
                children: <Widget>[
                  IconButton(
                    tooltip: 'Previous',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: player.skipToPrevious,
                  ),
                  if (spoken)
                    IconButton(
                      tooltip: 'Rewind 15 seconds',
                      icon: const Icon(Icons.replay_10),
                      onPressed: () => player.seek(
                        state.position - const Duration(seconds: 15),
                      ),
                    ),
                  IconButton(
                    tooltip: state.error != null ? 'Retry' : (state.playing ? 'Pause' : 'Play'),
                    icon: Icon(state.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: state.playing && state.error == null ? player.pause : player.play,
                  ),
                  if (spoken)
                    IconButton(
                      tooltip: 'Forward 30 seconds',
                      icon: const Icon(Icons.forward_30),
                      onPressed: () => player.seek(
                        state.position + const Duration(seconds: 30),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Next',
                    icon: const Icon(Icons.skip_next),
                    onPressed: player.skipToNext,
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: <Widget>[
                  if (spoken)
                    PopupMenuButton<double>(
                      onSelected: player.setSpeed,
                      itemBuilder: (_) => <PopupMenuEntry<double>>[
                        for (final double speed in <double>[
                          .75,
                          1,
                          1.25,
                          1.5,
                          1.75,
                          2,
                        ])
                          PopupMenuItem<double>(
                            value: speed,
                            child: Text('$speed×'),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text('${state.speed}×'),
                      ),
                    ),
                  PopupMenuButton<int>(
                    onSelected: (int minutes) => player.sleepAfter(
                      minutes == 0 ? null : Duration(minutes: minutes),
                    ),
                    itemBuilder: (_) => <PopupMenuEntry<int>>[
                      for (final int minutes in <int>[0, 15, 30, 45, 60])
                        PopupMenuItem<int>(
                          value: minutes,
                          child: Text(minutes == 0 ? 'Off' : '$minutes min'),
                        ),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Sleep timer'),
                    ),
                  ),
                ],
              ),
              if (state.total > 1)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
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

  String _stamp(Duration time) =>
      '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _AudioPage extends StatefulWidget {
  const _AudioPage({required this.child});
  final Widget child;
  @override
  State<_AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends State<_AudioPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
