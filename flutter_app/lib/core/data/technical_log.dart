
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:sqflite/sqflite.dart';

// Only closed vocabularies and counters cross this boundary. Never stringify
// an exception, URL, article, user input, purchase or platform payload.
enum Op {
  startup,
  crash,
  framework,
  databaseOpen,
  databaseRead,
  databaseWrite,
  settingsSave,
  country,
  region,
  interests,
  preparation,
  catalogue,
  revision,
  sync,
  feed,
  received,
  accepted,
  invalidHeadlines,
  shortDescriptions,
  duplicates,
  imageRejected,
  radio,
  briefs,
  podcasts,
  audioSearch,
  playback,
  firebase,
  cloudflare,
  weather,
  network,
  adsInit,
  adLoad,
  insights,
  share,
  bookmark,
  menu,
  navigation,
  authentication,
  payments,
  externalLink,
  diagnostics,
  submission,
  weekly,
}

enum Stage {
  started, completed, cancelled, joined, failed, recovered, cached, fetch,
  parse, validateImage, prepareStream, buffering, blocked, rateLimited,
  unavailable, empty, partial, framework, unhandled, catalogue, editorial,
  audioDirectory, audioSources, stations, readerContent, upload, discovery,
}

enum Origin { device, cache, bundle, internet }

class TechnicalLog {
  static final shared = TechnicalLog();
  bool detailed = const bool.fromEnvironment(
    'QUICKIES_DETAILED_LOG',
    defaultValue: !kReleaseMode,
  );
  Directory? _dir;
  Timer? _timer;
  final _pending = <String, Map<String, Object>>{};
  Future<void> _queue = Future.value();
  static const _limit = 270000;
  static const _day = 86400000;

  Future<void> start({Directory? directory}) async {
    try {
      final dir =
          directory ?? Directory('${await getDatabasesPath()}/technical');
      await dir.create(recursive: true);
      final flag = File('${dir.path}/detail');
      if (await flag.exists()) detailed = await flag.readAsString() == '1';
      _dir = dir;
      await _files();
      _schedule();
    } on Object {
      // The bounded in-memory buffer remains usable if storage is unavailable.
    }
  }

  Future<void> setDetailed(bool value) async {
    detailed = value;
    try {
      if (_dir != null) {
        await File('${_dir!.path}/detail').writeAsString(value ? '1' : '0');
      }
    } on Object {
      // Session setting still applies.
    }
  }

  Future<T> run<T>(
    Op op,
    Future<T> Function() work, {
    Origin source = Origin.device,
  }) async {
    final watch = Stopwatch()..start();
    try {
      final result = await work();
      event(op, source: source, ms: watch.elapsedMilliseconds);
      return result;
    } on Object catch (error, stack) {
      event(
        op,
        source: source,
        ms: watch.elapsedMilliseconds,
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  void event(
    Op op, {
    Origin source = Origin.device,
    int ms = 0,
    int count = 1,
    int attempt = 0,
    int status = 0,
    Object? error,
    StackTrace? stack,
    bool failed = false,
    Stage? stage,
    String? sourceKey,
    String? category,
    int? received,
    int? accepted,
    int? rejected,
  }) {
    try {
      failed = failed || error != null;
      if ((!detailed && !failed) || count <= 0) return;
      final id = sourceKey != null && RegExp(r'^[a-zA-Z0-9_-]{12}$').hasMatch(sourceKey) ? sourceKey : null;
      final topic = const {'Trending', 'Local', 'National', 'World', 'Politics', 'Business',
        'Sports', 'Tech', 'Entertainment', 'Lifestyle', 'Health', 'Science', 'Environment',
        'Education', 'Immigration', 'Crime', 'My Feed', 'radio', 'brief', 'podcast'}.contains(category)
          ? category : null;
      final reason = switch (error) {
        TimeoutException() => 'timeout',
        SocketException() || ClientException() => 'offline',
        FormatException() => 'format',
        DatabaseException() => 'sqlite',
        StateError() => 'state',
        TypeError() => 'type',
        _ =>
          status >= 400
              ? 'http'
              : failed
              ? 'failed'
              : 'ok',
      };
      final key = [op.name,source.name,reason,status,stage,id,topic].join('/');
      if (_pending.length >= 128 && !_pending.containsKey(key)) {
        if (!failed) return;
        _pending.remove(_pending.keys.first);
      }
      final row = _pending.putIfAbsent(
        key,
        () => {
          'operation': op.name,
          if (stage != null) 'stage': stage.name,
          'sourceKey': ?id,
          'category': ?topic,
          if (error is HandshakeException) 'detail': 'tls',
          if (error is SocketException) 'detail': 'socket',
          if (error is ClientException && error is! SocketException) 'detail': 'transport',
          'source': source.name,
          'result': reason,
          if (status > 0) 'status': status,
          if (stack != null)
            'frames': RegExp(r'package:quickies/([a-z0-9_/]+\.dart:\d+:\d+)')
                .allMatches(stack.toString())
                .take(4)
                .map((m) => m[1])
                .toList(),
        },
      );
      void total(String name, int? value) {
        if (value != null) row[name] = (row[name] as int? ?? 0) + value;
      }
      total('received', received);
      total('accepted', accepted);
      total('rejected', rejected);
      row['utc'] = DateTime.now().toUtc().toIso8601String();
      row['count'] = ((row['count'] as int? ?? 0) + count).clamp(1, 999999);
      if (ms >= (row['maxMs'] as int? ?? 0)) row['maxMs'] = ms;
      if (attempt > (row['attempt'] as int? ?? 0)) row['attempt'] = attempt;
      _schedule();
    } on Object {
      // Diagnostics must not affect the operation being measured.
    }
  }

  void _schedule() {
    if (_dir != null && _pending.isNotEmpty) {
      _timer ??= Timer(const Duration(seconds: 15), flush);
    }
  }

  Future<List<File>> _files() async {
    final files = <File>[];
    final today = DateTime.now().millisecondsSinceEpoch ~/ _day;
    await for (final file in _dir!.list(followLinks: false)) {
      if (file is! File) continue;
      final day = int.tryParse(file.uri.pathSegments.last);
      if (day == null) continue;
      if (day < today - 6 || day > today || await file.length() > _limit) {
        await file.delete();
      } else {
        files.add(file);
      }
    }
    return files..sort((a, b) => b.path.compareTo(a.path));
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    return _queue = _queue
        .then((_) async {
          if (_dir == null || _pending.isEmpty) return;
          final lines = _pending.values.map(jsonEncode).join('\n');
          _pending.clear();
          final day = DateTime.now().millisecondsSinceEpoch ~/ _day;
          final file = File('${_dir!.path}/$day');
          if (!await file.exists()) await _files();
          final bytes = utf8.encode('$lines\n');
          if (await file.exists() &&
              await file.length() + bytes.length > _limit) {
            final old = await file.readAsBytes();
            final start = old.indexOf(10, old.length + bytes.length - _limit);
            await file.writeAsBytes(start < 0 ? [] : old.sublist(start + 1));
          }
          await file.writeAsBytes(bytes, mode: FileMode.append);
        })
        .onError<Object>((_, _) {});
  }

  Future<List<Map<String, dynamic>>> recent() async {
    final rows = <Map<String, dynamic>>[];
    try {
      await flush();
      rows.addAll(_pending.values.toList().reversed);
      if (_dir != null) {
        for (final file in await _files()) {
          for (final line in (await file.readAsLines()).reversed) {
            try {
              rows.add(jsonDecode(line) as Map<String, dynamic>);
            } on Object {
              continue;
            }
            if (rows.length >= 200) return rows;
          }
        }
      }
    } on Object {
      // Return any records already read.
    }
    return rows;
  }
}

final tech = TechnicalLog.shared;
