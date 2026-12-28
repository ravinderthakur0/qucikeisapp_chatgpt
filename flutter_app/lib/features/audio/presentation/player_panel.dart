import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../data/quickies_audio_handler.dart';
import '../../../core/data/quickies_store.dart';

const _black = Color(0xff101010);
const _red = Color(0xffb80000);
const _pink = Color(0xffff8080);
const _muted = Color(0xffb5b5b5);
const _edge = BorderRadius.vertical(top: Radius.circular(24));

class QuickiesMiniPlayer extends StatefulWidget {
  const QuickiesMiniPlayer({required this.player, super.key});
  final QuickiesAudioHandler player;

  @override
  State<QuickiesMiniPlayer> createState() => _MiniState();
}

class _MiniState extends State<QuickiesMiniPlayer> {
  QuickiesAudioHandler get player => widget.player;
  double _drag = 0;

  void _expand(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        minChildSize: .34,
        initialChildSize: .86,
        maxChildSize: .86,
        snap: true,
        builder: (context, controller) => _ExpandedPlayer(
          player: player, scroll: controller,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AudioSnapshot>(
    valueListenable: player.transport,
    builder: (context, state, _) => AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero : const Duration(milliseconds: 210),
      alignment: Alignment.topCenter,
      curve: Curves.easeOut,
      child: state.current == null ? const SizedBox.shrink() : Material(
        color: _black,
        borderRadius: _edge,
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _expand(context),
          onVerticalDragStart: (_) => _drag = 0,
          onVerticalDragUpdate: (details) => _drag += details.delta.dy,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -180 || _drag < -20) {
              _expand(context);
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 6, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const _Handle(),
              const SizedBox(height: 9),
              Row(children: [
                Expanded(child: _Identity(state: state)),
                _Transport(player: player, state: state),
              ]),
            ]),
          ),
        ),
      ),
    ),
  );
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Container(
    width: 40, height: 4,
    decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(8)),
  );
}

class _Identity extends StatelessWidget {
  const _Identity({required this.state, this.large = false});
  final AudioSnapshot state;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final item = state.current!;
    final failed = state.unavailable.contains(item.id);
    final description = item.subtitle.isNotEmpty ? item.subtitle : item.publisher;
    return Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(large ? 16 : 12),
        child: SizedBox.square(
          dimension: large ? 72 : 48,
          child: CachedArtwork(
            key: ValueKey(item.id),
            sourceId: item.sourceId ?? item.id,
            radio: item.live, initialsLabel: item.title,
            logo: true,
            fit: BoxFit.contain,
            url: item.artwork,
            fallback: Icon(item.live ? Icons.radio : Icons.headphones, color: Colors.white),
          ),
        ),
      ),
      SizedBox(width: large ? 14 : 9),
      Expanded(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white, fontSize: large ? 21 : 16,
              height: 1.15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(failed ? (state.stationOffline ? 'Channel offline. Retry later.' : streamRetry) : description,
            maxLines: failed ? 3 : 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: failed ? _pink : _muted, fontSize: large ? 15 : 13)),
          if (large && item.live && !failed)
            const Padding(padding: EdgeInsets.only(top: 5),
              child: Text('● LIVE RADIO', style: TextStyle(color: Color(0xffff5057), fontSize: 12))),
        ],
      )),
    ]);
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.player, required this.state, this.large = false});
  final QuickiesAudioHandler player;
  final AudioSnapshot state;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final spoken = large && state.current!.live == false;
    final pause = state.playing && state.error == null;
    Widget skip(bool next) => IconButton(
      tooltip: next ? 'Next' : 'Previous',
      iconSize: large ? 34 : 24,
      color: Colors.white,
      disabledColor: Colors.white30,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: large ? 52 : 40, height: 48),
      icon: Icon(next ? Icons.skip_next_outlined : Icons.skip_previous_outlined),
      onPressed: next
          ? (state.index + 1 < state.total ? player.skipToNext : null)
          : (state.index > 0 ? player.skipToPrevious : null),
    );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      skip(false),
      if (spoken)
        IconButton(tooltip: 'Rewind 15 seconds', color: Colors.white,
          icon: const Icon(Icons.replay),
          onPressed: () => player.seek(player.snapshot.value.position - const Duration(seconds: 15))),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? (spoken ? 6 : 24) : 1),
        child: Material(
          color: _red, shape: const CircleBorder(),
          child: SizedBox.square(
            dimension: large ? 66 : 48,
            child: IconButton(
              tooltip: state.error != null ? 'Retry' : (pause ? 'Pause' : 'Play'),
              onPressed: pause ? player.pause : player.play,
              padding: EdgeInsets.zero,
              icon: state.loading
                  ? const SizedBox.square(dimension: 22,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Icon(pause ? Icons.pause_circle_outline : Icons.play_circle_outline,
                      color: Colors.white, size: large ? 36 : 26),
            ),
          ),
        ),
      ),
      if (spoken)
        IconButton(tooltip: 'Forward 30 seconds', color: Colors.white,
          icon: const Icon(Icons.forward_30),
          onPressed: () => player.seek(player.snapshot.value.position + const Duration(seconds: 30))),
      skip(true),
    ]);
  }
}

class _SourceHeart extends StatefulWidget {
  const _SourceHeart({super.key, required this.player, required this.item});
  final QuickiesAudioHandler player;
  final AudioItem item;

  @override
  State<_SourceHeart> createState() => _SourceHeartState();
}

class _SourceHeartState extends State<_SourceHeart> {
  bool? saved;
  String get bucket => widget.item.live ? Buckets.stations : Buckets.showFavorites;
  String get id => widget.item.sourceId ?? widget.item.id;

  @override
  void initState() {
    super.initState();
    widget.player.store.get(bucket, id).then((row) {
      if (mounted) setState(() => saved = row != null);
    }).catchError((Object _) {});
  }

  Future<void> toggle() async {
    final player = widget.player;
    final before = saved!;
    setState(() => saved = null);
    try {
      if (before) {
        await player.store.delete(bucket, id);
      } else {
        await player.store.put(bucket, StoredDocument(id,
            widget.item.favoriteSource ?? widget.item.toJson(), DateTime.now()));
      }
      player.favoritesChanged.value++;
      if (mounted) setState(() => saved = !before);
    } on Exception {
      if (!mounted) return;
      setState(() => saved = before);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update favorites.')));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: saved == true ? 'Remove favorite' : 'Favorite',
    icon: Icon(saved == true ? Icons.favorite : Icons.favorite_border,
        color: saved == true ? _red : Colors.white),
    onPressed: saved == null ? null : toggle,
  );
}

class _ExpandedPlayer extends StatelessWidget {
  const _ExpandedPlayer({required this.player, required this.scroll});
  final QuickiesAudioHandler player;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => Material(
    color: _black, borderRadius: _edge, clipBehavior: Clip.antiAlias,
    child: SafeArea(top: false, child: ValueListenableBuilder<AudioSnapshot>(
      valueListenable: player.transport,
      builder: (context, state, _) {
        final item = state.current;
        if (item == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
              Navigator.pop(context);
            }
          });
          return const SizedBox.shrink();
        }
        final queue = player.items;
        final hidden = player.visibility.hidden;
        final upcoming = [
          for (var i = state.index + 1; i < queue.length; i++)
            if (!hidden.contains(queue[i].id)) i,
        ];
        return ReorderableListView.builder(
          scrollController: scroll,
          physics: const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          header: Column(children: [
            Semantics(button: true, label: 'Collapse player', child: InkWell(
              onTap: () => Navigator.pop(context),
              child: const SizedBox(height: 36, width: double.infinity, child: Center(child: _Handle())),
            )),
            Row(children: [
              Expanded(child: _Identity(state: state, large: true)),
              if (item.live || item.favoriteSource != null)
                _SourceHeart(key: ValueKey(item.sourceId ?? item.id), player: player, item: item),
              IconButton(tooltip: 'Close player', icon: const Icon(Icons.close, color: _muted),
                onPressed: () {
                  Navigator.pop(context);
                  player.stop();
                }),
            ]),
            const SizedBox(height: 12),
            if (!item.live)
              _Timeline(key: ValueKey(item.id), player: player),
            const SizedBox(height: 10),
            FittedBox(fit: BoxFit.scaleDown, child: _Transport(player: player, state: state, large: true)),
            const SizedBox(height: 6),
            Wrap(alignment: WrapAlignment.center, children: [
              if (!item.live)
                PopupMenuButton<double>(
                  tooltip: 'Playback speed',
                  color: _black, initialValue: state.speed, onSelected: player.setSpeed,
                  itemBuilder: (_) => [
                    for (final speed in <double>[.75, 1, 1.25, 1.5, 1.75, 2])
                      PopupMenuItem(value: speed, child: Text('$speed×', style: const TextStyle(color: Colors.white))),
                  ],
                  child: Padding(padding: const EdgeInsets.all(14),
                    child: Text('${state.speed}×', style: const TextStyle(color: Colors.white))),
                ),
              PopupMenuButton<int>(
                tooltip: 'Set sleep timer', color: _black, initialValue: state.sleepMinutes ?? 0,
                onSelected: (minutes) => player.sleepAfter(minutes == 0 ? null : Duration(minutes: minutes)),
                itemBuilder: (_) => [
                  for (final minutes in [0, 15, 30, 45, 60])
                    PopupMenuItem(value: minutes,
                      child: Text(minutes == 0 ? 'Off' : '$minutes min', style: const TextStyle(color: Colors.white))),
                ],
                child: Padding(padding: const EdgeInsets.all(14),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.timer_outlined, color: Colors.white, size: 19),
                    const SizedBox(width: 7),
                    Text(state.sleepMinutes == null ? 'Sleep timer' : 'Sleep timer · ${state.sleepMinutes} min',
                      style: const TextStyle(color: Colors.white)),
                  ])),
              ),
            ]),
            const Divider(height: 24, color: Colors.white24),
            const Align(alignment: Alignment.centerLeft,
              child: Text('Up Next', style: TextStyle(fontSize: 18, color: Colors.white, fontWeight: FontWeight.bold))),
            for (var i = 0; i < state.index; i++)
              if (state.unavailable.contains(queue[i].id) && !hidden.contains(queue[i].id)) _row(queue[i], i, true),
            if (upcoming.isEmpty)
              const Padding(padding: EdgeInsets.all(24),
                child: Text('End of queue', style: TextStyle(color: _muted))),
          ]),
          itemCount: upcoming.length,
          onReorderItem: (from, to) => player.reorder(upcoming[from], upcoming[to]),
          itemBuilder: (_, index) {
            final entry = queue[upcoming[index]];
            return KeyedSubtree(key: ObjectKey(entry),
              child: _row(entry, upcoming[index], state.unavailable.contains(entry.id)));
          },
        );
      },
    )),
  );

  Widget _row(AudioItem item, int index, bool failed) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(item.live ? Icons.sensors : Icons.headphones, color: failed ? _muted : Colors.white),
    title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
    subtitle: Text(failed ? streamRetry : item.subtitle.isEmpty ? item.publisher : item.subtitle,
      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: failed ? _pink : _muted)),
    trailing: Icon(failed ? Icons.refresh : Icons.play_circle_outline, color: _muted),
    onTap: () => player.skipToQueueItem(index),
  );
}

class _Timeline extends StatefulWidget {
  const _Timeline({required this.player, super.key});
  final QuickiesAudioHandler player;
  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double? _drag;

  String _stamp(int ms) {
    final time = Duration(milliseconds: ms);
    String pair(int value) => value.toString().padLeft(2, '0');
    final hours = time.inHours == 0 ? '' : '${time.inHours}:';
    return '$hours${pair(time.inMinutes % 60)}:${pair(time.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AudioSnapshot>(
    valueListenable: widget.player.snapshot,
    builder: (_, state, _) {
      final end = state.duration?.inMilliseconds ?? 0;
      final position = _drag ?? state.position.inMilliseconds.toDouble();
      final enabled = end > 0 && !state.loading && state.error == null;
      final value = end > 0 ? position.clamp(0.0, end.toDouble()).toDouble() : 0.0;
      return Column(children: [
        Slider(
          activeColor: const Color(0xffe62d38), inactiveColor: Colors.white24,
          value: value, max: end > 0 ? end.toDouble() : 1,
          onChanged: enabled ? (v) => setState(() => _drag = v) : null,
          onChangeEnd: (v) async {
            final id = state.current?.id;
            try {
              if (widget.player.snapshot.value.current?.id == id) {
                await widget.player.seek(Duration(milliseconds: v.round()));
              }
            } finally {
              if (mounted) setState(() => _drag = null);
            }
          },
        ),
        DefaultTextStyle(style: const TextStyle(color: _muted, fontSize: 13),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(_stamp(end > 0 ? value.round() : state.position.inMilliseconds)),
            Text(end > 0 ? _stamp(end) : '--:--'),
          ])),
      ]);
    },
  );
}
