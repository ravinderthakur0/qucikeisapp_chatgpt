import '../../settings/data/community_catalogue.dart' show sourceUri;

import 'package:quickies/core/data/technical_log.dart';

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../news/data/rss_health.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart' show articleId;

Future<List<Uri>> _playlist(Uri uri) async {
  if (!RegExp(r'\.(pls|m3u)$', caseSensitive: false).hasMatch(uri.path)) {
    return [uri];
  }
  final client = http.Client();
  try {
    final data = await BoundedHttp(client)
        .text(uri, limit: 65536, deadline: const Duration(seconds: 3));
    if (data.contains('#EXT-X-')) return [uri];
    final links = <Uri>{};
    for (final line in data.split('\n')) {
      final url = sourceUri(
        line.trim().replaceFirst(
          RegExp(r'^file\d+\s*=\s*', caseSensitive: false),
          '',
        ),
      );
      if (url != null && url != uri) links.add(url);
      if (links.length == 3) break;
    }
    if (links.isEmpty) throw const FormatException('Empty radio playlist');
    return links.toList();
  } finally {
    client.close();
  }
}

/// A bounded check after playback fails. Timeouts, access restrictions and
/// temporary server errors cannot confirm that the station is offline.
Future<bool> stationStreamsOffline(
  BoundedHttp network,
  List<Uri> streams,
) async {
  if (streams.isEmpty || streams.length > 3) return false;
  final results = await Future.wait(
    streams.map((url) async {
      try {
        await network.get(
          url,
          limit: 1,
          prefixOnly: true,
          headers: const {'Range': 'bytes=0-0'},
          deadline: const Duration(seconds: 2),
        );
        return false;
      } on HttpFailure catch (failure) {
        return failure.status == 404 || failure.status == 410;
      } on Exception {
        return false;
      }
    }),
  );
  return results.every((offline) => offline);
}

const streamRetry = 'Channel may be offline. Retry later.';

/// Keep the current list stable. Only apply failures on the next visit.
class AudioVisibility extends ChangeNotifier {
  AudioVisibility(this.store);
  final DocumentStore store;
  static const _key = 'audio-hidden-v1';
  final _until = <String, int>{};
  Set<String> hidden = const {};
  int visit = 0;

  Future<void> restore() async {
    try {
      final saved = await store.get(Buckets.providerCache, _key);
      for (final entry
          in saved?.payload.entries ?? const <MapEntry<String, Object?>>[]) {
        if (entry.value case final int expiry) _until[entry.key] = expiry;
      }
    } on Exception {
      // Playback remains available without the local cache.
    }
    revisit();
  }

  void revisit() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _until.removeWhere((_, expiry) => expiry <= now);
    if (_until.isEmpty && hidden.isEmpty) return;
    hidden = Set.unmodifiable(_until.keys);
    visit++;
    notifyListeners();
  }

  void failed(AudioItem item) {
    final expiry = DateTime.now()
        .add(const Duration(hours: 2))
        .millisecondsSinceEpoch;
    _until[item.id] = expiry;
    if (item.briefing && item.sourceId != null) _until[item.sourceId!] = expiry;
    while (_until.length > 200) {
      _until.remove(_until.keys.first);
    }
    _save();
  }

  void recovered(AudioItem item) {
    final removed = _until.remove(item.id);
    final show = _until.remove(item.sourceId);
    if (removed == null && show == null) return;
    if (hidden.contains(item.id) || hidden.contains(item.sourceId)) {
      hidden = hidden.difference({item.id, ?item.sourceId});
      notifyListeners();
    }
    _save();
  }

  void _save() {
    unawaited(
      store
          .put(
            Buckets.providerCache,
            StoredDocument(
              _key,
              Map<String, Object?>.of(_until),
              DateTime.now(),
            ),
          )
          .onError<Object>((_, _) {}),
    );
  }
}

enum AudioFailureAction { retry, skip, stop }

AudioFailureAction boundedAudioFailureAction({
  required int attempts,
  required bool hasNext,
}) {
  if (attempts < 1) return AudioFailureAction.retry;
  return hasNext ? AudioFailureAction.skip : AudioFailureAction.stop;
}

class AudioSnapshot {
  const AudioSnapshot({
    this.current,
    this.playing = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration,
    this.speed = 1,
    this.error,
    this.stationOffline = false,
    this.unavailable = const {},
    this.sleepMinutes,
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
  final bool stationOffline;
  final Set<String> unavailable;
  final int? sleepMinutes;
  final int index;
  final int total;
}

/// One budget across alternate streams and automatic queue advances.
class PlaybackAttempts {
  final _tried = <Uri>{};
  int _attemptCount = 0;
  bool get exhausted => _attemptCount >= 5;
  bool take(Uri url, {bool retry = false}) {
    if (exhausted || (!_tried.add(url) && !retry)) return false;
    _attemptCount++;
    return true;
  }

  void reset() {
    _tried.clear();
    _attemptCount = 0;
  }
}

class QuickiesAudioHandler extends BaseAudioHandler {
  QuickiesAudioHandler(this.store, {this.beforePlay, this.health}) {
    _events = _player.playerStateStream.listen((PlayerState state) {
      _broadcast();
      if (!_loading && _canAutoPlay && _error == null) {
        if (state.processingState == ProcessingState.buffering ||
            state.processingState == ProcessingState.loading) {
          _watchBuffer();
        } else if (state.processingState == ProcessingState.ready &&
            state.playing) {
          _bufferTimer?.cancel();
          _bufferTimer = null;
          _stable ??= Timer(const Duration(seconds: 15), () {
            _attempts.reset();
            _retriedCurrentStream = false;
          });
        } else {
          _cancelTimers();
        }
        if (state.processingState == ProcessingState.completed &&
            _current?.live == true) {
          unawaited(_recover());
        }
      }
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
        health?.failure(
          'playback',
          item.live ? 'radio_stream' : 'spoken_stream',
          error,
        );
        unawaited(_recover());
      }
    });
  }

  final DocumentStore store;
  late final visibility = AudioVisibility(store);
  final RssHealth? health;
  final Future<void> Function()? beforePlay;
  // Use the native HTTPS stack even on HLS subrequests. The default header
  // proxy uses cleartext localhost, which release Android builds can block.
  final AudioPlayer _player = AudioPlayer(useProxyForRequestHeaders: false);
  StreamSubscription<Object>? _serviceErrors;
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
  bool _networkAvailable = true;
  bool _waitingForNetwork = false;
  bool _retriedCurrentStream = false;
  Duration? _reconnectPosition;
  bool _complete = false;
  String? _error;
  bool _stationOffline = false;
  Timer? _sleep;
  int? _sleepMinutes;
  final _failed = <String, Timer>{};
  Set<String> _unavailable = const {};

  void _markFailed(AudioItem item) {
    if (!_networkAvailable) return;
    if (item.live) unawaited(_confirmOffline(item, _generation));
    for (final id in {item.id, ?item.sourceId}) {
      _failed.remove(id)?.cancel();
      _failed[id] = Timer(const Duration(seconds: 45), () {
        _failed.remove(id);
        _unavailable = Set.unmodifiable(_failed.keys);
        _broadcast();
      });
    }
    _unavailable = Set.unmodifiable(_failed.keys);
  }

  void _clearFailure(AudioItem item) {
    visibility.recovered(item);
    for (final id in {item.id, ?item.sourceId}) {
      _failed.remove(id)?.cancel();
    }
    _unavailable = Set.unmodifiable(_failed.keys);
  }

  final _attempts = PlaybackAttempts();
  Timer? _bufferTimer;
  Timer? _stable;
  bool _singleBrief = false;

  void _cancelTimers() {
    _stable?.cancel();
    _bufferTimer?.cancel();
    _stable = _bufferTimer = null;
  }

  void _watchBuffer() {
    _stable?.cancel();
    _stable = null;
    _bufferTimer ??= Timer(
      Duration(seconds: _current?.briefing == true ? 5 : 10),
      () {
        tech.event(
          Op.playback,
          stage: Stage.buffering,
          error: TimeoutException('Buffer stalled'),
        );
        unawaited(_recover());
      },
    );
  }

  int? _lastSystemSecond;
  DateTime _lastStore = DateTime.fromMillisecondsSinceEpoch(0);

  AudioItem? get _current => _items.isEmpty ? null : _items[_index];
  List<AudioItem> get items => List<AudioItem>.unmodifiable(_items);

  // Keep the same player usable even if the platform media service is slow.
  bool _closed = false;
  final favoritesChanged = ValueNotifier<int>(0);
  Future<void>? _connection;

  Future<void> connect() => _connection ??= _connect();

  Future<void> _connect() async {
    unawaited(visibility.restore().onError<Object>((_, _) {}));
    try {
      _serviceErrors ??= AudioService.asyncError.listen((error) {
        tech.event(
          Op.playback,
          category: 'media_session',
          stage: Stage.failed,
          error: error,
        );
      });
      await AudioService.init<QuickiesAudioHandler>(
        builder: () => this,
        config: const AudioServiceConfig(
          androidNotificationIcon: 'drawable/ic_stat_quickies',
          androidNotificationChannelId: 'online.quickies.migration.audio',
          androidNotificationChannelName: 'Quickies audio',
          androidStopForegroundOnPause: false,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
      if (_closed) return;
      tech.event(
        Op.playback,
        category: 'media_session',
        stage: Stage.completed,
      );
      _broadcast();
    } on Object catch (error, stack) {
      tech.event(
        Op.playback,
        category: 'media_session',
        stage: Stage.failed,
        error: error,
        stack: stack,
      );
    }
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (_closed) return;
      _disconnect = session.becomingNoisyEventStream.listen(
        (_) => unawaited(pause()),
      );
    } on Object catch (error, stack) {
      tech.event(
        Op.playback,
        category: 'media_session',
        stage: Stage.failed,
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> open(
    List<AudioItem> items, {
    int index = 0,
    bool singleBrief = false,
  }) async {
    if (items.isEmpty || index < 0 || index >= items.length) return;
    final int intent = ++_generation;
    await _connection?.timeout(const Duration(seconds: 3), onTimeout: () {});
    if (_closed || intent != _generation) return;
    _canAutoPlay = true;
    final AudioItem? prior = _current;
    if (prior != null && !prior.live) {
      await _savePosition(prior, _player.position);
    }
    if (intent != _generation) return;
    _attempts.reset();
    _singleBrief = singleBrief;
    _items = List<AudioItem>.of(items);
    _index = index;
    queue.add(_items.map(_metadata).toList());
    await _openCurrent();
  }

  Future<void> _openCurrent() async {
    final AudioItem? item = _current;
    if (item == null) return;
    _complete = false;
    _waitingForNetwork = false;
    _reconnectPosition = null;
    _retriedCurrentStream = false;
    _stream = 0;
    _error = null;
    _stationOffline = false;
    mediaItem.add(_metadata(item));
    await tech.run(Op.playback, () => _load(item, from: 0));
  }

  Future<void> _load(
    AudioItem item, {
    required int from,
    Duration? resumeAt,
    bool retry = false,
  }) async {
    final int generation = ++_generation;
    _cancelTimers();
    _loading = true;
    _error = null;
    _broadcast();
    try {
      await _player.stop().timeout(const Duration(seconds: 3));
    } on Object {
      if (generation == _generation) {
        _publishFailure(item, 'Playback interrupted. Try again.');
      }
      return;
    }
    if (generation != _generation) return;
    Duration? initial = resumeAt;
    if (!item.live && initial == null) {
      try {
        final StoredDocument? resume = await store
            .get(Buckets.playbackPositions, item.id)
            .timeout(const Duration(milliseconds: 500));
        initial = resume?.payload['ms'] is int
            ? Duration(milliseconds: resume!.payload['ms']! as int)
            : null;
      } on Object {
        initial = null;
      }
    }
    for (int i = from; i < item.streams.length; i++) {
      if (generation != _generation) return;
      if (!_networkAvailable) {
        _waitForNetwork(item, initial);
        return;
      }
      if (!_attempts.take(item.streams[i], retry: retry && i == from)) continue;
      final watch = Stopwatch()..start();
      final category = item.live
          ? 'radio'
          : item.briefing
          ? 'brief'
          : 'podcast';
      final key = item.sourceId == null && !item.live
          ? null
          : articleId(item.streams[i].replace(query: '', fragment: ''))
                .substring(0, 12);
      try {
        final urls = item.live
            ? await _playlist(item.streams[i])
            : [item.streams[i]];
        var ready = false;
        for (final target in urls) {
          if (generation != _generation) return;
          if (target != item.streams[i] &&
              !_attempts.take(target, retry: retry)) {
            continue;
          }
          try {
            await _player
                .setAudioSource(
                  AudioSource.uri(
                    target,
                    headers: const <String, String>{
                      'User-Agent': 'Quickies/2.1 (+https://quickies.online)',
                    },
                    tag: _metadata(item),
                  ),
                  initialPosition: initial,
                )
                .timeout(
                  Duration(
                    seconds: item.briefing
                        ? 4
                        : item.live &&
                              target.path.toLowerCase().endsWith(".m3u8")
                        ? 15
                        : urls.length > 1
                        ? 5
                        : 8,
                  ),
                );
            ready = true;
            break;
          } catch (_) {
            if (target == urls.last) rethrow;
          }
        }
        if (!ready) continue;
        if (generation != _generation) return;
        _loading = false;
        _stream = i;
        _clearFailure(item);
        tech.event(
          Op.playback,
          category: category,
          sourceKey: key,
          source: Origin.internet,
          stage: i > 0 || _index > 0 ? Stage.recovered : Stage.prepareStream,
          ms: watch.elapsedMilliseconds,
          attempt: i + 1,
        );
        health?.success(
          'playback',
          item.live ? 'radio_stream' : 'spoken_stream',
        );
        _broadcast();
        if (!_canAutoPlay) return;
        await _preparePlayback();
        if (generation != _generation || !_canAutoPlay) return;
        _watchBuffer();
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
          tech.event(
            Op.playback,
            category: category,
            sourceKey: key,
            source: Origin.internet,
            stage: Stage.prepareStream,
            ms: watch.elapsedMilliseconds,
            attempt: i + 1,
            error: error,
          );
          health?.failure(
            'playback',
            item.live ? 'radio_stream' : 'spoken_stream',
            error,
          );
        }
        continue;
      }
    }
    if (generation == _generation) {
      await _advance(item);
    }
  }

  Future<void> _advance(AudioItem item) async {
    if (!_canAutoPlay) {
      _loading = false;
      _broadcast();
      return;
    }
    if (!_networkAvailable) {
      _waitForNetwork(item, _player.position);
      return;
    }
    if (!_singleBrief && !_attempts.exhausted) {
      for (var next = _index + 1; next < _items.length; next++) {
        final candidate = _items[next];
        if (candidate.live != item.live || candidate.streams.isEmpty) continue;
        _markFailed(item);
        _index = next;
        await _openCurrent();
        return;
      }
    }
    _publishFailure(item, 'This stream is unavailable.');
  }

  void _publishFailure(AudioItem item, String message) {
    _cancelTimers();
    _loading = false;
    _canAutoPlay = false;
    unawaited(_player.stop().onError<Object>((_, _) {}));
    _markFailed(item);
    _error = message;
    _broadcast();
  }

  Future<void> _confirmOffline(AudioItem item, int generation) async {
    final client = http.Client();
    try {
      final offline = await stationStreamsOffline(
        BoundedHttp(client),
        item.streams,
      ).timeout(const Duration(seconds: 3), onTimeout: () => false);
      if (_closed ||
          !_networkAvailable ||
          !offline ||
          !_failed.containsKey(item.id)) {
        return;
      }
      visibility.failed(item);
      if (generation == _generation && _error != null) {
        _stationOffline = true;
        _broadcast();
      }
    } finally {
      client.close();
    }
  }

  Future<void> networkChanged(bool available) async {
    _networkAvailable = available;
    final item = _current;
    if (!available || !_waitingForNetwork || !_canAutoPlay || item == null) {
      return;
    }
    final position = _reconnectPosition;
    _waitingForNetwork = false;
    _reconnectPosition = null;
    _retriedCurrentStream = false;
    _attempts.reset();
    await _load(item, from: _stream, resumeAt: position);
  }

  void _waitForNetwork(AudioItem item, Duration? position) {
    _cancelTimers();
    _loading = false;
    if (_canAutoPlay) {
      _waitingForNetwork = true;
      _reconnectPosition = item.live ? null : position;
      _error = 'Waiting for an internet connection.';
    }
    _broadcast();
  }

  Future<void> _recover() async {
    final AudioItem? item = _current;
    if (item == null || _loading || !_canAutoPlay || _error != null) return;
    final position = item.live ? null : _player.position;
    if (!_networkAvailable) {
      _waitForNetwork(item, position);
    } else if (!_retriedCurrentStream &&
        _player.processingState != ProcessingState.completed) {
      _retriedCurrentStream = true;
      final generation = _generation;
      // Allow a short network handover before trying the same stream.
      _loading = true;
      _broadcast();
      await Future<void>.delayed(const Duration(seconds: 2));
      if (generation != _generation) return;
      _loading = false;
      if (!_canAutoPlay) {
        _broadcast();
        return;
      }
      await _load(item, from: _stream, resumeAt: position, retry: true);
    } else if (_stream + 1 < item.streams.length) {
      tech.event(Op.playback, attempt: _stream + 2);
      await _load(item, from: _stream + 1, resumeAt: position);
    } else {
      await _advance(item);
    }
  }

  Future<void> _finish() async {
    if (_complete || _loading || !_canAutoPlay) return;
    final int intent = _generation;
    _complete = true;
    final AudioItem? item = _current;
    try {
      if (item != null) await store.delete(Buckets.playbackPositions, item.id);
    } on Object {
      // Resume storage must not block the queue.
    }
    if (_singleBrief) return;
    if (intent == _generation && _canAutoPlay && _index + 1 < _items.length) {
      _attempts.reset();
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
        _error == null &&
        _player.playing &&
        _player.processingState != ProcessingState.completed;
    final bool loading =
        _loading ||
        (_error == null &&
            _player.processingState == ProcessingState.buffering);
    audible.value =
        item != null &&
        playing &&
        !_loading &&
        _player.processingState == ProcessingState.ready;
    snapshot.value = AudioSnapshot(
      current: item,
      loading: loading,
      playing: playing,
      position: _loading ? Duration.zero : _player.position,
      duration: _loading ? item?.duration : _player.duration ?? item?.duration,
      unavailable: _unavailable,
      sleepMinutes: _sleepMinutes,
      speed: _player.speed,
      error: _error,
      stationOffline: _stationOffline,
      index: _index,
      total: _items.length,
    );
    final previous = transport.value;
    if (previous.current != item ||
        previous.index != _index ||
        previous.total != _items.length ||
        previous.unavailable != _unavailable ||
        previous.speed != _player.speed ||
        previous.sleepMinutes != _sleepMinutes ||
        previous.playing != playing ||
        previous.loading != loading ||
        previous.error != _error ||
        previous.stationOffline != _stationOffline) {
      transport.value = snapshot.value;
    }
    final second = snapshot.value.position.inSeconds;
    if (positionTick && _lastSystemSecond == second) return;
    _lastSystemSecond = second;
    // Keep the Android foreground service active while switching sources.
    // Audible state remains driven by the underlying player.
    final transportPlaying =
        item != null &&
        _canAutoPlay &&
        (playing ||
            _waitingForNetwork ||
            (loading && playbackState.value.playing));
    playbackState.add(
      PlaybackState(
        androidCompactActionIndices: [
          0,
          if (_index > 0 || _index + 1 < _items.length) 1,
          if (_index > 0 && _index + 1 < _items.length) 2,
        ],
        controls: <MediaControl>[
          if (_index > 0) MediaControl.skipToPrevious,
          if (transportPlaying || _waitingForNetwork)
            MediaControl.pause
          else
            MediaControl.play,
          if (_index + 1 < _items.length) MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: item?.live == false
            ? <MediaAction>{MediaAction.seek}
            : <MediaAction>{},
        processingState: loading || _waitingForNetwork
            ? AudioProcessingState.buffering
            : switch (_player.processingState) {
                ProcessingState.idle => AudioProcessingState.idle,
                ProcessingState.loading => AudioProcessingState.loading,
                ProcessingState.buffering => AudioProcessingState.buffering,
                ProcessingState.ready => AudioProcessingState.ready,
                ProcessingState.completed => AudioProcessingState.completed,
              },
        playing: transportPlaying,
        updatePosition: _reconnectPosition ?? _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: item == null ? null : _index,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_current == null || (_canAutoPlay && _player.playing && !_complete)) {
      return;
    }
    _canAutoPlay = true;
    if (_waitingForNetwork || _loading) return;
    final int intent = _generation;
    if (_error != null) {
      _attempts.reset();
      await _openCurrent();
      return;
    }
    if (_complete) {
      _complete = false;
      await _player.seek(Duration.zero);
    }
    await _preparePlayback();
    if (intent == _generation && _canAutoPlay) {
      _watchBuffer();
      unawaited(
        _player.play().onError<Object>((_, _) async {
          if (intent == _generation) await _recover();
        }),
      );
    }
  }

  Future<void> _preparePlayback() async {
    try {
      await beforePlay?.call().timeout(const Duration(seconds: 2));
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // Speech synthesis may have changed the shared iOS audio session.
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
      }
    } on Exception {
      // Narration can be unavailable independently of media playback.
    }
  }

  @override
  Future<void> pause() async {
    _canAutoPlay = false;
    _waitingForNetwork = false;
    _cancelTimers();
    await _player.pause();
    _broadcast();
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
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
    _broadcast();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _items.length) return;
    final int intent = ++_generation;
    _canAutoPlay = true;
    final AudioItem? item = _current;
    if (item != null) await _savePosition(item, _player.position);
    if (intent != _generation) return;
    _attempts.reset();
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
    if (transport.value != snapshot.value) transport.value = snapshot.value;
  }

  void sleepAfter(Duration? time) {
    _sleep?.cancel();
    _sleepMinutes = time?.inMinutes;
    if (time != null) {
      _sleep = Timer(time, () {
        _sleepMinutes = null;
        _broadcast();
        unawaited(pause());
      });
    }
    _broadcast();
  }

  @override
  Future<void> stop() async {
    final int intent = ++_generation;
    _canAutoPlay = false;
    _waitingForNetwork = false;
    _reconnectPosition = null;
    _cancelTimers();
    _sleep?.cancel();
    _sleepMinutes = null;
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
    _closed = true;
    await stop();
    for (final timer in _failed.values) {
      timer.cancel();
    }
    await _serviceErrors?.cancel();
    await _disconnect?.cancel();
    await _events.cancel();
    await _positions.cancel();
    await _failures.cancel();
    await _player.dispose();
    favoritesChanged.dispose();
    visibility.dispose();
    transport.dispose();
    snapshot.dispose();
    audible.dispose();
  }
}
