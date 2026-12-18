import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:xml/xml.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/models/news_article.dart';

class AudioArtworkCache {
  AudioArtworkCache._({
    http.Client? client,
    Directory? cacheDir,
    this.maxCacheBytes = 100 * 1024 * 1024,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _cacheDirOverride = cacheDir;

  static final AudioArtworkCache instance = AudioArtworkCache._(
    maxCacheBytes:
        const int.fromEnvironment(
          'QUICKIES_AUDIO_ARTWORK_CACHE_MB',
          defaultValue: 100,
        ).clamp(8, 256) *
        1024 *
        1024,
  );

  factory AudioArtworkCache.forTest({
    http.Client? client,
    Directory? cacheDir,
    int maxCacheBytes = 100 * 1024 * 1024,
  }) => AudioArtworkCache._(
    client: client,
    cacheDir: cacheDir,
    maxCacheBytes: maxCacheBytes,
  );

  static const MethodChannel _channel = MethodChannel(
    'online.quickies/artwork',
  );
  static const String _manifestAsset = 'assets/audio/artwork/manifest.json';
  final int maxCacheBytes;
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
  final Map<String, List<int Function()>> _interest = {};
  final Map<String, DateTime> _recentFailures = <String, DateTime>{};
  final List<({Completer<bool> ready, int Function() priority})> _waiters = [];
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

  Uint8List? cachedMemoryThumbnail(
    Uri url, {
    bool fromFeed = false,
    bool fromSite = false,
  }) {
    final String key = _cacheKey(url, fromFeed: fromFeed, fromSite: fromSite);
    final Uint8List? hit = _memory.remove(key);
    if (hit != null) _memory[key] = hit;
    return hit;
  }

  Future<Uint8List?> readThumbnail(
    Uri url, {
    bool fromFeed = false,
    bool fromSite = false,
  }) async {
    final String key = _cacheKey(url, fromFeed: fromFeed, fromSite: fromSite);
    final Uint8List? memory = _memory.remove(key);
    if (memory != null) {
      _memory[key] = memory;
      return memory;
    }
    try {
      final Directory dir = await _ensureDiskDir();
      final File file = File(p.join(dir.path, '$key.thumb'));
      if (!await file.exists()) return null;
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.length <= 32) return null;
      _putMemory(key, bytes);
      unawaited(
        file.setLastModified(DateTime.now()).catchError((Object _) => file),
      );
      return bytes;
    } on Exception {
      return null;
    }
  }

  Future<Uint8List?> getOrFetchThumbnail(
    Uri url, {
    bool contain = false,
    bool fromFeed = false,
    bool fromSite = false,
    int Function()? priority,
  }) {
    final String key = _cacheKey(url, fromFeed: fromFeed, fromSite: fromSite);
    final Uint8List? mem = _memory[key];
    if (mem != null) return Future<Uint8List?>.value(mem);
    final DateTime? failedAt = _recentFailures[key];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < const Duration(minutes: 10)) {
      return Future<Uint8List?>.value(null);
    }
    final interests = _interest.putIfAbsent(key, () => []);
    interests.add(priority ?? () => 2);
    int currentPriority() => interests.fold(0, (best, interest) {
      final int value = interest();
      return value > best ? value : best;
    });
    return _inFlight.putIfAbsent(key, () async {
      try {
        final Directory dir = await _ensureDiskDir();
        final File diskFile = File(p.join(dir.path, '$key.thumb'));
        final Uint8List? cached = await readThumbnail(
          url,
          fromFeed: fromFeed,
          fromSite: fromSite,
        );
        if (cached != null) return cached;
        final Uint8List? downloaded = await _downloadAndCompress(
          url,
          contain: contain,
          fromFeed: fromFeed,
          fromSite: fromSite,
          priority: currentPriority,
        );
        if (downloaded == null || downloaded.length <= 32) {
          if (currentPriority() > 0) _recordFailure(key);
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
        _interest.remove(key);
      }
    });
  }

  Future<Uint8List?> _downloadAndCompress(
    Uri original, {
    required bool contain,
    required bool fromFeed,
    required bool fromSite,
    required int Function() priority,
  }) async {
    if (fromFeed || fromSite) {
      if (!await _acquireSlot(priority)) return null;
      final List<Uri> artwork;
      try {
        artwork = fromFeed
            ? await _readFeedArtwork(original)
            : await _readSiteArtwork(original);
      } finally {
        _releaseSlot();
      }
      for (final Uri url in artwork) {
        if (priority() <= 0) break;
        final Uint8List? image = await getOrFetchThumbnail(
          url,
          contain: contain,
          priority: priority,
        );
        if (image != null) return image;
      }
      return null;
    }
    if (!await _acquireSlot(priority)) return null;
    try {
      final List<Uri> candidates = <Uri>{
        ?preferredArtworkUri(original),
        original,
      }.toList();
      for (final Uri target in candidates) {
        if (priority() <= 0) return null;
        try {
          final response =
              await BoundedHttp(
                _client,
                timeout: const Duration(seconds: 6),
              ).get(
                target,
                limit: 2 * 1024 * 1024,
                deadline: const Duration(seconds: 8),
                headers: const {'Accept': 'image/*,*/*;q=0.8'},
              );
          final String kind = (response.headers['content-type'] ?? '')
              .toLowerCase();
          if (kind.contains('text/html') ||
              kind.contains('application/json') ||
              kind.contains('xml')) {
            continue;
          }
          final Uint8List raw = response.bytes;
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

  Future<List<Uri>> _readSiteArtwork(Uri site) async {
    try {
      final payload =
          await BoundedHttp(_client, timeout: const Duration(seconds: 5)).get(
            site,
            limit: 96 * 1024,
            prefixOnly: true,
            deadline: const Duration(seconds: 6),
            headers: const {'Accept': 'text/html'},
          );
      final document = html.parse(
        utf8.decode(payload.bytes, allowMalformed: true),
      );
      final head = document.head;
      if (head == null) return const <Uri>[];
      final Set<Uri> candidates = {};
      for (final String selector in [
        'link[rel="apple-touch-icon"]',
        'link[rel~="icon"]',
        'meta[property="og:image"]',
      ]) {
        final element = head.querySelector(selector);
        final String? url =
            element?.attributes['href'] ?? element?.attributes['content'];
        if (url == null || url.trim().isEmpty) continue;
        final Uri? candidate = parseWebUri(site.resolve(url.trim()).toString());
        if (candidate != null) candidates.add(candidate);
      }
      return candidates.toList();
    } on Exception {
      return const <Uri>[];
    }
  }

  Future<List<Uri>> _readFeedArtwork(Uri feed) async {
    try {
      final payload =
          await BoundedHttp(_client, timeout: const Duration(seconds: 6)).get(
            feed,
            limit: 128 * 1024,
            prefixOnly: true,
            deadline: const Duration(seconds: 8),
          );
      final String xml = utf8.decode(payload.bytes, allowMalformed: true);
      XmlElement root;
      try {
        root = XmlDocument.parse(xml).rootElement;
      } on XmlException {
        // Large feeds can be cut off in the first episode.
        final int first =
            RegExp(r'<(?:[\w-]+:)?(?:item|entry)\b').firstMatch(xml)?.start ??
            -1;
        if (first < 0) return const <Uri>[];
        final String header = xml.substring(0, first);
        final bool rss = RegExp(r'<channel\b').hasMatch(header);
        final String suffix = rss ? '</channel></rss>' : '</feed>';
        root = XmlDocument.parse('$header$suffix').rootElement;
      }
      final XmlElement channel =
          root.childElements
              .where((element) => element.name.local == 'channel')
              .firstOrNull ??
          root;
      final Set<Uri> preferred = {};
      final Set<Uri> other = {};
      for (final XmlElement element in channel.childElements) {
        final String? href = element.getAttribute('href');
        final String? value = switch (element.name.local) {
          'image' => href ?? element.getElement('url')?.innerText,
          'logo' || 'icon' => element.innerText,
          _ => null,
        };
        if (value == null || value.trim().isEmpty) continue;
        final Uri? uri = parseWebUri(feed.resolve(value.trim()).toString());
        if (uri != null) (href == null ? other : preferred).add(uri);
      }
      return <Uri>{...preferred, ...other}.take(3).toList();
    } on Exception {
      return const <Uri>[];
    }
  }

  Future<Uint8List?> _thumbnail64(
    Uint8List raw, {
    required bool contain,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(raw);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > 24000000) return null;
        if (raw.length <= 32768 &&
            descriptor.width <= 192 &&
            descriptor.height <= 192) {
          final codec = await descriptor.instantiateCodec();
          try {
            if (codec.frameCount == 1) {
              final frame = await codec.getNextFrame();
              frame.image.dispose();
              return raw;
            }
          } finally {
            codec.dispose();
          }
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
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
      if (totalBytes <= maxCacheBytes) return;
      final List<(File, DateTime, int)> entries = <(File, DateTime, int)>[];
      for (final File f in files) {
        final FileStat stat = await f.stat();
        entries.add((f, stat.modified, stat.size));
      }
      entries.sort(
        ((File, DateTime, int) a, (File, DateTime, int) b) =>
            a.$2.compareTo(b.$2),
      );
      int bytes = totalBytes;
      for (final (File file, DateTime _, int size) in entries) {
        if (bytes <= maxCacheBytes) break;
        await file.delete().catchError((Object _) => file);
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

  String _cacheKey(Uri url, {bool fromFeed = false, bool fromSite = false}) =>
      sha256
          .convert(
            utf8.encode(
              fromFeed
                  ? 'feed:$url'
                  : fromSite
                  ? 'site:$url'
                  : url.removeFragment().toString(),
            ),
          )
          .toString()
          .substring(0, 24);

  Future<bool> _acquireSlot(int Function() priority) async {
    if (priority() <= 0) return false;
    if (_activeDownloads < _maxConcurrentDownloads) {
      _activeDownloads++;
      return true;
    }
    final ready = Completer<bool>();
    _waiters.add((ready: ready, priority: priority));
    return ready.future;
  }

  void _releaseSlot() {
    _waiters.removeWhere((waiter) {
      if (waiter.priority() > 0) return false;
      waiter.ready.complete(false);
      return true;
    });
    if (_waiters.isEmpty) {
      _activeDownloads--;
      return;
    }
    int next = 0;
    for (int i = 1; i < _waiters.length; i++) {
      if (_waiters[i].priority() > _waiters[next].priority()) next = i;
    }
    _waiters.removeAt(next).ready.complete(true);
  }

  Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map<String, Object?>) return <String, String>{};
    return <String, String>{
      for (final MapEntry<String, Object?> e in raw.entries)
        if (e.value is String) e.key: e.value! as String,
    };
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
