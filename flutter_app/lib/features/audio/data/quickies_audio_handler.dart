import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/data/quickies_store.dart';
import '../../news/data/rss_health.dart';
import '../../../core/models/catalogue.dart';

class AudioSnapshot {
  const AudioSnapshot({
    this.current,
    this.playing = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration,
    this.speed = 1,
    this.error,
    this.index = 0,
    this.total = 0,
  });

  final AudioItem? current;
  final bool playing;
  final bool loading;
  final Duration position;
  final Duration? duration;
  final double speed;
  final String? error;
  final int index;
  final int total;
}

class QuickiesAudioHandler extends BaseAudioHandler {
  QuickiesAudioHandler(this.store, {this.beforePlay, this.health}) {
    _events = _player.playerStateStream.listen((PlayerState state) {
      _broadcast();
      if (state.processingState == ProcessingState.completed &&
          _current?.live == false) {
        unawaited(_finish());
      }
    });
    _positions = _player.positionStream.listen((Duration position) {
      _broadcast(positionTick: true);
      final AudioItem? item = _current;
      if (item == null || item.live || position.inSeconds < 1) return;
      if (DateTime.now().difference(_lastStore) < const Duration(seconds: 5)) {
        return;
      }
      _lastStore = DateTime.now();
      unawaited(_savePosition(item, position));
    });
    _failures = _player.errorStream.listen((PlayerException error) {
      final item = _current;
      if (!_loading && item != null) {
        health?.failure('playback', item.live ? 'radio_stream' : 'spoken_stream', error);
        unawaited(_recover());
      }
    });
  }

  final DocumentStore store;
  final RssHealth? health;
  final Future<void> Function()? beforePlay;
  final AudioPlayer _player = AudioPlayer();
  // Lists and Daily display transport state only. The player keeps full position updates.
  final ValueNotifier<AudioSnapshot> transport = ValueNotifier<AudioSnapshot>(
    const AudioSnapshot(),
  );
  final ValueNotifier<bool> audible = ValueNotifier<bool>(false);
  final ValueNotifier<AudioSnapshot> snapshot = ValueNotifier<AudioSnapshot>(
    const AudioSnapshot(),
  );
  late final StreamSubscription<PlayerState> _events;
  late final StreamSubscription<Duration> _positions;
  late final StreamSubscription<PlayerException> _failures;

  StreamSubscription<void>? _disconnect;
  List<AudioItem> _items = <AudioItem>[];
  int _index = 0;
  int _stream = 0;
  int _generation = 0;
  bool _loading = false;
  bool _canAutoPlay = false;
  bool _complete = false;
  String? _error;
  Timer? _sleep;
  int? _lastSystemSecond;
  DateTime _lastStore = DateTime.fromMillisecondsSinceEpoch(0);

  AudioItem? get _current => _items.isEmpty ? null : _items[_index];
  List<AudioItem> get items => List<AudioItem>.unmodifiable(_items);

  static Future<QuickiesAudioHandler> start(
    DocumentStore store, {
    Future<void> Function()? beforePlay,
    RssHealth? health,
  }) async {
    final AudioSession session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    final QuickiesAudioHandler handler =
        await AudioService.init<QuickiesAudioHandler>(
          builder: () => QuickiesAudioHandler(store, beforePlay: beforePlay, health: health),
          config: const AudioServiceConfig(
            androidNotificationIcon: 'drawable/ic_stat_quickies',
            androidNotificationChannelId: 'online.quickies.migration.audio',
            androidNotificationChannelName: 'Quickies audio',
            androidStopForegroundOnPause: false,
          ),
        );
    handler._disconnect = session.becomingNoisyEventStream.listen(
      (_) => unawaited(handler.pause()),
    );
    return handler;
  }

  Future<void> open(List<AudioItem> items, {int index = 0}) async {
    if (items.isEmpty || index < 0 || index >= items.length) return;
    final int intent = ++_generation;
    _canAutoPlay = true;
    final AudioItem? prior = _current;
    if (prior != null && !prior.live) {
      await _savePosition(prior, _player.position);
    }
    if (intent != _generation) return;
    _items = List<AudioItem>.of(items);
    _index = index;
    queue.add(_items.map(_metadata).toList());
    await _openCurrent();
  }

  Future<void> _openCurrent() async {
    final AudioItem? item = _current;
    if (item == null) return;
    _complete = false;
    _stream = 0;
    _error = null;
    mediaItem.add(_metadata(item));
    await _load(item, from: 0);
  }

  Future<void> _load(AudioItem item, {required int from}) async {
    final int generation = ++_generation;
    _loading = true;
    _broadcast();
    await _player.stop();
    Duration? initial;
    if (!item.live) {
      try {
        final StoredDocument? resume = await store.get(
          Buckets.playbackPositions,
          item.id,
        );
        initial = resume?.payload['ms'] is int
            ? Duration(milliseconds: resume!.payload['ms']! as int)
            : null;
      } on Object {
        initial = null;
      }
    }
    for (int i = from; i < item.streams.length; i++) {
      if (generation != _generation) return;
      try {
        await _player
            .setAudioSource(
              AudioSource.uri(
                item.streams[i],
                headers: const <String, String>{
                  'User-Agent': 'Quickies/2.1 (+https://quickies.online)',
                },
                tag: _metadata(item),
              ),
              initialPosition: initial,
            )
            .timeout(const Duration(seconds: 15));
        if (generation != _generation) return;
        _loading = false;
        _stream = i;
        health?.success('playback', item.live ? 'radio_stream' : 'spoken_stream');
        _broadcast();
        if (!_canAutoPlay) return;
        await _preparePlayback();
        if (generation != _generation || !_canAutoPlay) return;
        unawaited(
          _player.play().onError<Object>((
            Object error,
            StackTrace stack,
          ) async {
            if (generation == _generation && !_loading) await _recover();
          }),
        );
        return;
      } on Object catch (error) {
        if (generation == _generation) {
          health?.failure('playback', item.live ? 'radio_stream' : 'spoken_stream', error);
        }
        continue;
      }
    }
    if (generation == _generation) {
      _loading = false;
      _error = 'This stream is unavailable.';
      _broadcast();
    }
  }

  Future<void> _recover() async {
    final AudioItem? item = _current;
    if (item == null || _loading || !_canAutoPlay) return;
    if (_stream + 1 < item.streams.length) {
      await _load(item, from: _stream + 1);
    } else if (!item.live && _index + 1 < _items.length) {
      await skipToNext();
    } else {
      _error = 'Playback interrupted. Try again.';
      _broadcast();
    }
  }

  Future<void> _finish() async {
    if (_complete || _loading || !_canAutoPlay) return;
    final int intent = _generation;
    _complete = true;
    final AudioItem? item = _current;
    if (item != null) await store.delete(Buckets.playbackPositions, item.id);
    if (intent == _generation && _canAutoPlay && _index + 1 < _items.length) {
      _index++;
      await _openCurrent();
    }
  }

  Future<void> _savePosition(AudioItem item, Duration position) async {
    if (item.live || position.inSeconds == 0 || _complete) return;
    try {
      await store.put(
        Buckets.playbackPositions,
        StoredDocument(item.id, <String, Object?>{
          'ms': position.inMilliseconds,
        }, DateTime.now()),
      );
    } on Object {
      // Ignore storage errors so playback continues uninterrupted.
    }
  }

  MediaItem _metadata(AudioItem item) => MediaItem(
    id: item.id,
    title: item.title,
    artist: item.publisher,
    artUri: item.artwork,
    duration: item.duration,
    isLive: item.live,
  );

  void _broadcast({bool positionTick = false}) {
    final AudioItem? item = _current;
    final bool playing =
        _player.playing && _player.processingState != ProcessingState.completed;
    final bool loading =
        _loading || _player.processingState == ProcessingState.buffering;
    audible.value =
        item != null &&
        playing &&
        !_loading &&
        _player.processingState == ProcessingState.ready;
    snapshot.value = AudioSnapshot(
      current: item,
      loading: loading,
      playing: playing,
      position: _player.position,
      duration: _player.duration ?? item?.duration,
      speed: _player.speed,
      error: _error,
      index: _index,
      total: _items.length,
    );
    final previous = transport.value;
    if (previous.current?.id != item?.id ||
        previous.playing != playing ||
        previous.loading != loading || previous.error != _error) {
      transport.value = snapshot.value;
    }
    final second = snapshot.value.position.inSeconds;
    if (positionTick && _lastSystemSecond == second) return;
    _lastSystemSecond = second;
    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          if (_index > 0) MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          if (_index + 1 < _items.length) MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: item?.live == false
            ? <MediaAction>{MediaAction.seek}
            : <MediaAction>{},
        processingState: loading
            ? AudioProcessingState.buffering
            : switch (_player.processingState) {
                ProcessingState.idle => AudioProcessingState.idle,
                ProcessingState.loading => AudioProcessingState.loading,
                ProcessingState.buffering => AudioProcessingState.buffering,
                ProcessingState.ready => AudioProcessingState.ready,
                ProcessingState.completed => AudioProcessingState.completed,
              },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: item == null ? null : _index,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_current == null) return;
    _canAutoPlay = true;
    if (_loading) return;
    final int intent = _generation;
    if (_error != null) {
      await _openCurrent();
      return;
    }
    if (_complete) {
      _complete = false;
      await _player.seek(Duration.zero);
    }
    await _preparePlayback();
    if (intent == _generation && _canAutoPlay) {
      unawaited(_player.play().onError<Object>((_, _) => _recover()));
    }
  }

  Future<void> _preparePlayback() async {
    try {
      await beforePlay?.call();
    } on Exception {
      // Narration can be unavailable independently of media playback.
    }
  }

  @override
  Future<void> pause() async {
    _canAutoPlay = false;
    await _player.pause();
    final AudioItem? item = _current;
    if (item != null) await _savePosition(item, _player.position);
  }

  @override
  Future<void> seek(Duration position) async {
    if (_current?.live != false) return;
    final Duration? end = _player.duration;
    final Duration bounded = position.isNegative
        ? Duration.zero
        : (end != null && position > end ? end : position);
    await _player.seek(bounded);
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _items.length) return;
    final int intent = ++_generation;
    _canAutoPlay = true;
    final AudioItem? item = _current;
    if (item != null) await _savePosition(item, _player.position);
    if (intent != _generation) return;
    _index = index;
    await _openCurrent();
  }

  @override
  Future<void> skipToNext() => skipToQueueItem(_index + 1);

  @override
  Future<void> skipToPrevious() => skipToQueueItem(_index - 1);

  void reorder(int from, int to) {
    final AudioItem? active = _current;
    if (active == null ||
        from < 0 ||
        from >= _items.length ||
        to < 0 ||
        to >= _items.length) {
      return;
    }
    _items.insert(to, _items.removeAt(from));
    _index = _items.indexOf(active);
    queue.add(_items.map(_metadata).toList());
    _broadcast();
  }

  void sleepAfter(Duration? time) {
    _sleep?.cancel();
    if (time != null) _sleep = Timer(time, () => unawaited(pause()));
  }

  @override
  Future<void> stop() async {
    final int intent = ++_generation;
    _canAutoPlay = false;
    _sleep?.cancel();
    _loading = false;
    final AudioItem? item = _current;
    if (item != null) await _savePosition(item, _player.position);
    if (intent != _generation) return;
    _items = <AudioItem>[];
    _index = 0;
    _error = null;
    await _player.stop();
    if (intent != _generation) return;
    queue.add(<MediaItem>[]);
    mediaItem.add(null);
    _broadcast();
    await super.stop();
  }

  Future<void> close() async {
    await stop();
    await _disconnect?.cancel();
    await _events.cancel();
    await _positions.cancel();
    await _failures.cancel();
    await _player.dispose();
    transport.dispose();
    snapshot.dispose();
    audible.dispose();
  }
}
