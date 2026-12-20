import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../audio/data/quickies_audio_handler.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/domain/radio_station.dart';

class SetupRadioPreview extends StatefulWidget {
  const SetupRadioPreview({required this.player, required this.radio, required this.country, super.key});

  final QuickiesAudioHandler player;
  final RadioDirectory radio;
  final String country;

  @override
  State<SetupRadioPreview> createState() => _SetupRadioPreviewState();
}

class _SetupRadioPreviewState extends State<SetupRadioPreview> {
  List<RadioStation> _stations = const [];
  int _index = 0, _direction = 1, _failures = 0;
  bool _listening = false;

  RadioStation get _station => _stations[_index];

  @override
  void initState() {
    super.initState();
    widget.player.transport.addListener(_changed);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final stations = await widget.radio.previewStations(widget.country);
      if (mounted) setState(() => _stations = stations);
    } on Exception {
      // A missing preview never gates setup.
    }
  }

  void _changed() {
    if (!mounted || _stations.isEmpty) return;
    final snapshot = widget.player.transport.value;
    if (!_listening || snapshot.current?.id != _station.item.id ||
        snapshot.loading || snapshot.error == null) {
      return;
    }
    if (++_failures >= math.min(3, _stations.length)) {
      setState(() => _listening = false);
      return;
    }
    _step(1, reset: false);
  }

  void _step(int direction, {bool reset = true}) {
    if (_stations.length < 2) return;
    setState(() {
      if (reset) _failures = 0;
      _direction = direction;
      _index = (_index + direction) % _stations.length;
    });
    if (_listening) unawaited(widget.player.open([_station.item]));
  }

  void _toggle() {
    final player = widget.player;
    final snapshot = player.transport.value;
    if (snapshot.current?.id == _station.item.id && (snapshot.playing || snapshot.loading)) {
      _listening = false;
      unawaited(player.pause());
      return;
    }
    _failures = 0;
    _listening = true;
    if (snapshot.current?.id == _station.item.id && snapshot.error == null) {
      unawaited(player.play());
    } else {
      unawaited(player.open([_station.item]));
    }
  }

  @override
  void dispose() {
    widget.player.transport.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_stations.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .5)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
        child: Column(
          children: [
            const Text('Listen while we get things ready', style: TextStyle(fontWeight: FontWeight.w700)),
            ClipRect(
              child: SizedBox(
                height: 27,
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 210),
                  transitionBuilder: (child, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) => Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, .003)
                        ..rotateX((1 - animation.value) * _direction * .7),
                      child: SlideTransition(
                        position: Tween(begin: Offset(0, _direction * .45), end: Offset.zero).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                    ),
                  ),
                  child: Text(_station.item.title, key: ValueKey(_station.item.id), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: widget.player.transport,
              builder: (context, snapshot, _) {
                final selected = snapshot.current?.id == _station.item.id;
                final playing = selected && snapshot.error == null && (snapshot.playing || snapshot.loading);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(tooltip: 'Previous station', onPressed: _stations.length > 1 ? () => _step(-1) : null, icon: const Icon(Icons.skip_previous_rounded)),
                    IconButton(tooltip: playing ? 'Pause' : 'Play', onPressed: _toggle, color: const Color(0xffa71313), icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
                    IconButton(tooltip: 'Next station', onPressed: _stations.length > 1 ? () => _step(1) : null, icon: const Icon(Icons.skip_next_rounded)),
                  ],
                );
              },
            ),
            const Text('Live radio, short news briefings, and full podcast episodes.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
