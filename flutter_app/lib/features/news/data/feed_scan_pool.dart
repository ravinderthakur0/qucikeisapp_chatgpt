import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';

/// Schedules one feed job at a time per publisher and backs off globally on
/// slow or congested scans. Jobs own their request timeouts and cancellation.
class FeedScanPool {
  FeedScanPool({required this.maximum, int initial = 6})
    : _capacity = initial.clamp(1, maximum);

  final int maximum;
  int _capacity;
  int _healthy = 0;
  int _running = 0;
  DateTime? _recoverAfter;

  int get capacity => _capacity;

  void pressure() {
    _capacity = math.max(1, _capacity ~/ 2);
    _healthy = 0;
    _recoverAfter = clock.now().add(const Duration(seconds: 3));
  }

  void observe(Duration elapsed, {required bool congested}) {
    if (congested) {
      pressure();
      return;
    }
    if (elapsed > const Duration(seconds: 3) ||
        (_recoverAfter?.isAfter(clock.now()) ?? false)) {
      return;
    }
    if (++_healthy >= math.max(2, _capacity ~/ 3)) {
      _capacity = math.min(maximum, _capacity + 2);
      _healthy = 0;
    }
  }

  final _readyAt = <String, DateTime>{};
  final _activeHosts = <String>{};

  void delayHost(String host, DateTime until) {
    if (_readyAt[host]?.isAfter(until) ?? false) return;
    _readyAt[host] = until;
  }

  Future<void> run<T>(
    Iterable<T> values, {
    required String Function(T) hostOf,
    required Future<void> Function(T) work,
    required bool Function() isCurrent,
  }) async {
    final queue = values.toList();
    final active = <Future<void>>{};
    Object? failure;
    StackTrace? failureTrace;
    var tick = clock.now();
    final lagWatch = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = clock.now();
      if (now.difference(tick) > const Duration(milliseconds: 450)) pressure();
      tick = now;
    });
    try {
      while (isCurrent() && failure == null && queue.isNotEmpty) {
        final now = clock.now();
        final index = _running < _capacity
            ? queue.indexWhere((job) {
                final host = hostOf(job);
                return !_activeHosts.contains(host) &&
                    !(_readyAt[host]?.isAfter(now) ?? false);
              })
            : -1;
        if (index < 0) {
          // A completion is normally the fastest signal. Wake occasionally to
          // admit a pacing-delayed host even while another publisher is slow.
          await Future.any([
            ...active,
            Future<void>.delayed(const Duration(milliseconds: 150)),
          ]);
          continue;
        }
        final job = queue.removeAt(index);
        final host = hostOf(job);
        _activeHosts.add(host);
        _running++;
        delayHost(host, now.add(const Duration(milliseconds: 350)));
        late final Future<void> task;
        task = Future<void>.sync(() => work(job)).onError<Object>((error, trace) {
          failure ??= error;
          failureTrace ??= trace;
        }).whenComplete(() {
          _activeHosts.remove(host);
          _running--;
          active.remove(task);
        });
        active.add(task);
      }
      await Future.wait(active.toList());
      if (failure != null) Error.throwWithStackTrace(failure!, failureTrace!);
    } finally {
      lagWatch.cancel();
    }
  }
}
