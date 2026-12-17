import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../core/models/news_article.dart';

class AudioArtworkCache {
  AudioArtworkCache._({http.Client? client, Directory? cacheDir})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      _cacheDirOverride = cacheDir;

  static final AudioArtworkCache instance = AudioArtworkCache._();

  factory AudioArtworkCache.forTest({
    http.Client? client,
    Directory? cacheDir,
  }) => AudioArtworkCache._(client: client, cacheDir: cacheDir);

  static const MethodChannel _channel = MethodChannel(
    'online.quickies/artwork',
  );
  static const String _manifestAsset = 'assets/audio/artwork/manifest.json';
  static const int maxCacheFiles = 1500;
  static const int maxCacheBytes = 8 * 1024 * 1024;
  static const int _maxMemoryEntries = 350;
  static const int _maxConcurrentDownloads = 4;

  final http.Client _client;
  final bool _ownsClient;
  final Directory? _cacheDirOverride;

  Map<String, String> _byId = const <String, String>{};
  Map<String, String> _byUrl = const <String, String>{};
  Map<String, String> _urlById = const <String, String>{};
  Map<String, int> _counts = const <String, int>{};
  bool _manifestLoaded = false;
  Future<void>? _manifestLoading;

  Directory? _diskDir;
  final LinkedHashMap<String, Uint8List> _memory =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  final Map<String, DateTime> _recentFailures = <String, DateTime>{};
  final List<Completer<void>> _waiters = <Completer<void>>[];
  int _activeDownloads = 0;
  int _writesSincePrune = 0;

  Map<String, int> get bundledCounts => _counts;
  bool get isManifestLoaded => _manifestLoaded;

  Future<void> ensureManifestLoaded([AssetBundle? assets]) {
    if (_manifestLoaded) return Future<void>.value();
    return _manifestLoading ??= _loadManifest(assets ?? rootBundle)
        .whenComplete(() {
          _manifestLoading = null;
        });
  }

  Future<void> _loadManifest(AssetBundle assets) async {
    try {
      final String raw = await assets.loadString(_manifestAsset);
      final Object? parsed = jsonDecode(raw);
      if (parsed is Map<String, Object?>) {
        final Set<String> approved =
            (parsed['approvedAssets'] as List<Object?>? ?? <Object?>[])
                .whereType<String>()
                .toSet();
        _byId = _stringMap(parsed['byId'])
          ..removeWhere((_, String path) => !approved.contains(path));
        _byUrl = _stringMap(parsed['byUrl'])
          ..removeWhere((_, String path) => !approved.contains(path));
        _urlById = _stringMap(parsed['urlById']);
        final Object? rawCounts = parsed['counts'];
        if (rawCounts is Map<String, Object?>) {
          _counts = <String, int>{
            for (final MapEntry<String, Object?> e in rawCounts.entries)
              if (e.value is num) e.key: (e.value! as num).toInt(),
          };
        }
      }
    } on Object {
      // Missing or unreadable manifest leaves bundled lookup empty without crashing.
    } finally {
      _manifestLoaded = true;
    }
  }

  Future<bool> verifyBundledArtwork([AssetBundle? assets]) async {
    final AssetBundle bundle = assets ?? rootBundle;
    await ensureManifestLoaded(bundle);
    if (_byId.isEmpty) return false;
    final String? sample = _byId.values.firstOrNull;
    if (sample == null) return false;
    try {
      final ByteData data = await bundle.load(sample);
      return data.lengthInBytes > 32;
    } on Object {
      return false;
    }
  }

  Future<void> prepareDiskCache() async {
    final Directory dir = await _ensureDiskDir();
    await _pruneIfNeeded(dir);
  }

  String? bundledAssetFor({String? sourceId, Uri? url}) {
    if (sourceId != null && sourceId.isNotEmpty) {
      final String? byIdHit = _byId[sourceId];
      if (byIdHit != null) return byIdHit;
    }
    if (url != null) {
      final String canonical = canonicalArticleUri(url).toString();
      final String? byUrlHit = _byUrl[canonical];
      if (byUrlHit != null) return byUrlHit;
      final Uri? small = preferredArtworkUri(url);
      if (small != null) {
        final String? smallHit = _byUrl[canonicalArticleUri(small).toString()];
        if (smallHit != null) return smallHit;
      }
    }
    return null;
  }

  Uri? fallbackArtworkUri(String? sourceId) {
    if (sourceId == null || sourceId.isEmpty) return null;
    final String? raw = _urlById[sourceId];
    return raw == null ? null : parseWebUri(raw.replaceAll('&amp;', '&'));
  }

  static Uri? preferredArtworkUri(Uri? source) {
    if (source == null) return null;
    String s = source.toString().trim().replaceAll('&amp;', '&');
    if (s.isEmpty) return null;
    if (s.startsWith('http://')) {
      s = 'https://${s.substring(7)}';
    }
    s = s.replaceAllMapped(
      RegExp(r'/(\d{3,4})x\1(bb)?\.(jpg|jpeg|png|webp)', caseSensitive: false),
      (Match m) => '/100x100bb.${m.group(3)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'/w:\d+/h:\d+/', caseSensitive: false),
      (_) => '/w:128/h:128/',
    );
    s = s.replaceAllMapped(
      RegExp(r't_rss_itunes_square_\d+', caseSensitive: false),
      (_) => 't_rss_itunes_square_100',
    );
    final Uri? uri = parseWebUri(s);
    if (uri != null &&
        uri.host == 'megaphone-images.spotifycdn.com' &&
        uri.queryParameters.containsKey('max-w')) {
      return uri.replace(
        queryParameters: <String, String>{
          ...uri.queryParameters,
          'max-w': '128',
          'max-h': '128',
        },
      );
    }
    return uri ?? source;
  }

  Uint8List? cachedMemoryThumbnail(Uri url) {
    final String key = _cacheKey(url);
    final Uint8List? hit = _memory.remove(key);
    if (hit != null) _memory[key] = hit;
    return hit;
  }

  Future<Uint8List?> getOrFetchThumbnail(Uri url, {bool contain = false}) {
    final String key = _cacheKey(url);
    final Uint8List? mem = cachedMemoryThumbnail(url);
    if (mem != null) return Future<Uint8List?>.value(mem);
    final DateTime? failedAt = _recentFailures[key];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < const Duration(minutes: 10)) {
      return Future<Uint8List?>.value(null);
    }
    return _inFlight.putIfAbsent(key, () async {
      try {
        final Directory dir = await _ensureDiskDir();
        final File diskFile = File(p.join(dir.path, '$key.thumb'));
        if (await diskFile.exists()) {
          final Uint8List bytes = await diskFile.readAsBytes();
          if (bytes.length > 32) {
            _putMemory(key, bytes);
            unawaited(
              diskFile
                  .setLastModified(DateTime.now())
                  .catchError((Object _) => diskFile),
            );
            return bytes;
          }
        }
        final Uint8List? downloaded = await _downloadAndCompress(
          url,
          contain: contain,
        );
        if (downloaded == null || downloaded.length <= 32) {
          _recordFailure(key);
          return null;
        }
        _putMemory(key, downloaded);
        try {
          final File tmp = File('${diskFile.path}.tmp');
          await tmp.writeAsBytes(downloaded, flush: false);
          await tmp.rename(diskFile.path);
          if (++_writesSincePrune >= 25) {
            _writesSincePrune = 0;
            unawaited(_pruneIfNeeded(dir));
          }
        } on Object {
          // Keep in-memory thumbnail even if disk write fails.
        }
        return downloaded;
      } on Exception {
        _recordFailure(key);
        return null;
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  Future<Uint8List?> _downloadAndCompress(
    Uri original, {
    required bool contain,
  }) async {
    await _acquireSlot();
    try {
      final List<Uri> candidates = <Uri>[
        ?preferredArtworkUri(original),
        if (preferredArtworkUri(original) != original) original,
      ];
      for (final Uri target in candidates) {
        try {
          final http.Request req = http.Request('GET', target);
          req.headers['User-Agent'] = 'Quickies/2.1 (+https://quickies.online)';
          req.headers['Accept'] = 'image/*,*/*;q=0.8';
          final http.StreamedResponse res = await _client
              .send(req)
              .timeout(const Duration(seconds: 8));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            await res.stream.listen(null).cancel();
            continue;
          }
          final String ct = (res.headers['content-type'] ?? '').toLowerCase();
          if (ct.contains('text/html') ||
              ct.contains('application/json') ||
              ct.contains('xml')) {
            await res.stream.listen(null).cancel();
            continue;
          }
          if ((res.contentLength ?? 0) > 2 * 1024 * 1024) {
            await res.stream.listen(null).cancel();
            continue;
          }
          final BytesBuilder builder = BytesBuilder(copy: false);
          await for (final List<int> chunk in res.stream.timeout(
            const Duration(seconds: 8),
          )) {
            if (builder.length + chunk.length > 2 * 1024 * 1024) {
              builder.clear();
              break;
            }
            builder.add(chunk);
          }
          final Uint8List raw = builder.takeBytes();
          if (raw.length < 32) continue;
          final Uint8List? thumbnail = await _thumbnail64(
            raw,
            contain: contain,
          );
          if (thumbnail != null && thumbnail.length > 32) return thumbnail;
        } on Object {
          continue;
        }
      }
      return null;
    } finally {
      _releaseSlot();
    }
  }

  Future<Uint8List?> _thumbnail64(
    Uint8List raw, {
    required bool contain,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final Uint8List? webp = await _channel.invokeMethod<Uint8List>(
          'compressWebp64',
          <String, Object?>{'bytes': raw, 'contain': contain},
        );
        if (webp != null) return webp;
      } on MissingPluginException {
        // Use Flutter decoding when the native encoder is unavailable.
      } on PlatformException {
        // Some codecs are available through Flutter only.
      }
    }
    final ui.Codec codec = await ui.instantiateImageCodec(
      raw,
      targetWidth: 64,
      targetHeight: 64,
    );
    try {
      final ui.Image image = (await codec.getNextFrame()).image;
      try {
        final ByteData? png = await image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        return png?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Directory> _ensureDiskDir() async {
    if (_diskDir != null) return _diskDir!;
    final Directory dir =
        _cacheDirOverride ??
        Directory(p.join(await getDatabasesPath(), 'audio_artwork_64'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return _diskDir = dir;
  }

  Future<void> _pruneIfNeeded(Directory dir) async {
    try {
      final List<File> files = <File>[];
      int totalBytes = 0;
      await for (final FileSystemEntity entity in dir.list(
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (entity.path.endsWith('.tmp')) continue;
        final FileStat stat = await entity.stat();
        totalBytes += stat.size;
        files.add(entity);
      }
      if (files.length <= maxCacheFiles && totalBytes <= maxCacheBytes) return;
      final List<(File, DateTime, int)> entries = <(File, DateTime, int)>[];
      for (final File f in files) {
        final FileStat stat = await f.stat();
        entries.add((f, stat.modified, stat.size));
      }
      entries.sort(
        ((File, DateTime, int) a, (File, DateTime, int) b) =>
            a.$2.compareTo(b.$2),
      );
      int count = entries.length;
      int bytes = totalBytes;
      for (final (File file, DateTime _, int size) in entries) {
        if (count <= maxCacheFiles && bytes <= maxCacheBytes) break;
        await file.delete().catchError((Object _) => file);
        count--;
        bytes -= size;
      }
    } on Object {
      // Best-effort pruning.
    }
  }

  void _putMemory(String key, Uint8List bytes) {
    _memory.remove(key);
    _memory[key] = bytes;
    while (_memory.length > _maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  void _recordFailure(String key) {
    _recentFailures[key] = DateTime.now();
    if (_recentFailures.length > 500) {
      _recentFailures.remove(_recentFailures.keys.first);
    }
  }

  String _cacheKey(Uri url) => sha256
      .convert(utf8.encode(canonicalArticleUri(url).toString()))
      .toString()
      .substring(0, 24);

  Future<void> _acquireSlot() async {
    while (_activeDownloads >= _maxConcurrentDownloads) {
      final Completer<void> c = Completer<void>();
      _waiters.add(c);
      await c.future;
    }
    _activeDownloads++;
  }

  void _releaseSlot() {
    if (_activeDownloads > 0) _activeDownloads--;
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete();
    }
  }

  Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map<String, Object?>) return const <String, String>{};
    return <String, String>{
      for (final MapEntry<String, Object?> e in raw.entries)
        if (e.value is String) e.key: e.value! as String,
    };
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
