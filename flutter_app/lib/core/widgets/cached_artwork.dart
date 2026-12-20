import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/audio/data/audio_artwork_cache.dart';

class CachedArtwork extends StatelessWidget {
  const CachedArtwork({
    required this.url,
    required this.fallback,
    this.sourceId,
    this.alternateArtwork = const <Uri>[],
    this.feed,
    this.publisherSite,
    this.logo = false,
    this.fit = BoxFit.cover,
    super.key,
  });

  final Uri? url;
  final Widget fallback;
  final String? sourceId;
  final Uri? feed;
  final List<Uri> alternateArtwork;
  final Uri? publisherSite;
  final bool logo;
  final BoxFit fit;

  static final _ArticleImageCache _articles = _ArticleImageCache(
    Config(
      'quickies-article-artwork',
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 350,
    ),
  );
  static final Map<Uri, DateTime> _recentFailures = <Uri, DateTime>{};

  static Future<void> preload(Uri image, {bool decode = false}) async {
    if (_recentFailures.containsKey(image) &&
        DateTime.now().difference(_recentFailures[image]!) <
            const Duration(minutes: 4)) {
      return;
    }
    try {
      final cached = await _articles.getImageFile(image.toString(), maxWidth: 1200).last;
      if (decode && cached is FileInfo) {
        final codec = await ui.instantiateImageCodec(await cached.file.readAsBytes(), targetWidth: 480);
        try {
          (await codec.getNextFrame()).image.dispose();
        } finally {
          codec.dispose();
        }
      }
    } on Exception {
      _recentFailures[image] = DateTime.now();
      if (_recentFailures.length > 400) {
        _recentFailures.remove(_recentFailures.keys.first);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!logo) {
      final Uri? source = url;
      final DateTime? failedAt = source == null
          ? null
          : _recentFailures[source];
      if (source == null ||
          (failedAt != null &&
              DateTime.now().difference(failedAt) <
                  const Duration(minutes: 4))) {
        return fallback;
      }
      return CachedNetworkImage(
        imageUrl: source.toString(),
        cacheManager: _articles,
        memCacheWidth: 1080,
        maxWidthDiskCache: 1200,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        fit: fit,
        placeholder: (BuildContext context, String url) => fallback,
        errorWidget: (BuildContext context, String url, Object error) {
          _recentFailures[source] = DateTime.now();
          if (_recentFailures.length > 400) {
            _recentFailures.remove(_recentFailures.keys.first);
          }
          return fallback;
        },
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: ColoredBox(
        color: const Color(0xFF151515),
        child: _HybridAudioLogo(
          url: url,
          sourceId: sourceId,
          alternateArtwork: alternateArtwork,
          feed: feed,
          publisherSite: publisherSite,
          fit: fit,
          fallback: fallback,
        ),
      ),
    );
  }
}

class _ArticleImageCache extends CacheManager with ImageCacheManager {
  _ArticleImageCache(super.config);
}

class _HybridAudioLogo extends StatefulWidget {
  const _HybridAudioLogo({
    required this.url,
    required this.sourceId,
    required this.feed,
    required this.alternateArtwork,
    required this.publisherSite,
    required this.fit,
    required this.fallback,
  });

  final Uri? url;
  final String? sourceId;
  final Uri? feed;
  final List<Uri> alternateArtwork;
  final Uri? publisherSite;
  final BoxFit fit;
  final Widget fallback;

  @override
  State<_HybridAudioLogo> createState() => _HybridAudioLogoState();
}

class _HybridAudioLogoState extends State<_HybridAudioLogo> {
  Uint8List? _bytes;
  bool _fadeIn = false;
  ScrollPosition? _position;
  Timer? _delay;
  int _generation = 0;
  bool _enabled = true;
  bool _loading = false;
  bool _settled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = TickerMode.valuesOf(context).enabled;
    final ScrollPosition? position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_schedule);
      _position = position;
      _position?.addListener(_schedule);
    }
    _restoreMemoryThumbnail();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant _HybridAudioLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.sourceId != widget.sourceId ||
        !listEquals(oldWidget.alternateArtwork, widget.alternateArtwork) ||
        oldWidget.feed != widget.feed ||
        oldWidget.publisherSite != widget.publisherSite) {
      _generation++;
      _bytes = null;
      _fadeIn = false;
      _settled = _loading = false;
      _restoreMemoryThumbnail();
      _schedule();
    }
  }

  int _priority() {
    if (!mounted || !_enabled) return 0;
    final RenderObject? row = context.findRenderObject();
    if (row is! RenderBox || !row.attached || !row.hasSize) return 0;
    final Object? viewport = RenderAbstractViewport.maybeOf(row);
    if (viewport is! RenderBox ||
        !viewport.hasSize ||
        _position?.axis != Axis.vertical) {
      return 2;
    }
    final RenderBox bounds = viewport;
    final double top = row.localToGlobal(Offset.zero, ancestor: bounds).dy;
    if (top + row.size.height <= 0) return 0;
    if (top < bounds.size.height) return 2;
    return top < bounds.size.height + 150 ? 1 : 0;
  }

  Iterable<({Uri url, bool feed, bool site})> _candidates(
    AudioArtworkCache cache,
  ) sync* {
    for (final Uri url in <Uri>{
      ?widget.url,
      ...widget.alternateArtwork,
      ?cache.fallbackArtworkUri(widget.sourceId),
    }) {
      yield (url: url, feed: false, site: false);
    }
    if (widget.feed case final Uri feed) {
      yield (url: feed, feed: true, site: false);
    }
    if (widget.publisherSite case final Uri site) {
      yield (url: site, feed: false, site: true);
    }
  }

  void _restoreMemoryThumbnail() {
    if (_settled) return;
    final AudioArtworkCache cache = AudioArtworkCache.instance;
    for (final candidate in _candidates(cache)) {
      final Uint8List? cached = cache.cachedMemoryThumbnail(
        candidate.url,
        fromFeed: candidate.feed,
        fromSite: candidate.site,
      );
      if (cached == null) continue;
      _bytes = cached;
      _settled = true;
      _fadeIn = false;
      return;
    }
  }

  void _schedule() {
    _delay?.cancel();
    if (_settled || _loading || !_enabled) return;
    _delay = Timer(const Duration(milliseconds: 250), () {
      if (_priority() > 0) unawaited(_resolve());
    });
  }

  Future<void> _resolve() async {
    final int generation = _generation;
    int priority() => generation == _generation ? _priority() : 0;
    setState(() => _loading = true);
    final AudioArtworkCache cache = AudioArtworkCache.instance;
    await cache.ensureManifestLoaded();
    if (!mounted || generation != _generation) return;
    Uint8List? bytes;
    bool fadeIn = false;
    final String? asset = cache.bundledAssetFor(
      sourceId: widget.sourceId,
      url: widget.url,
    );
    if (asset == null) {
      final candidates = _candidates(cache).toList();
      for (final candidate in candidates) {
        if (priority() == 0) break;
        bytes = await cache.readThumbnail(
          candidate.url,
          fromFeed: candidate.feed,
          fromSite: candidate.site,
        );
        if (bytes != null) break;
      }
      for (final candidate in candidates) {
        if (bytes != null || priority() == 0) break;
        bytes = await cache.getOrFetchThumbnail(
          candidate.url,
          fromFeed: candidate.feed,
          fromSite: candidate.site,
          contain: candidate.site || widget.fit == BoxFit.contain,
          priority: priority,
        );
        fadeIn = bytes != null;
      }
    }
    if (!mounted || generation != _generation) return;
    final bool settled = asset != null || bytes != null || priority() > 0;
    setState(() {
      _loading = false;
      _settled = settled;
      _bytes = bytes;
      _fadeIn = fadeIn;
    });
  }

  @override
  void dispose() {
    _generation++;
    _position?.removeListener(_schedule);
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String? bundled = AudioArtworkCache.instance.bundledAssetFor(
      sourceId: widget.sourceId,
      url: widget.url,
    );
    if (bundled != null) {
      return Image.asset(
        bundled,
        fit: widget.fit,
        cacheWidth: 64,
        cacheHeight: 64,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    if (_bytes != null) {
      return Image.memory(
        _bytes!,
        fit: widget.fit,
        cacheWidth: 64,
        cacheHeight: 64,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, synchronous) =>
            !_fadeIn || synchronous
            ? child
            : AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 170),
                child: child,
              ),
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    return _loading ? const SizedBox.expand() : widget.fallback;
  }
}
