import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/audio/data/audio_artwork_cache.dart';

class CachedArtwork extends StatelessWidget {
  const CachedArtwork({
    required this.url,
    required this.fallback,
    this.sourceId,
    this.logo = false,
    this.fit = BoxFit.cover,
    super.key,
  });

  final Uri? url;
  final Widget fallback;
  final String? sourceId;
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

  static Future<void> preload(Uri image) async {
    if (_recentFailures.containsKey(image) &&
        DateTime.now().difference(_recentFailures[image]!) <
            const Duration(minutes: 4)) {
      return;
    }
    try {
      await _articles.getImageFile(image.toString(), maxWidth: 1200).last;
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
    required this.fit,
    required this.fallback,
  });

  final Uri? url;
  final String? sourceId;
  final BoxFit fit;
  final Widget fallback;

  @override
  State<_HybridAudioLogo> createState() => _HybridAudioLogoState();
}

class _HybridAudioLogoState extends State<_HybridAudioLogo> {
  Uint8List? _bytes;
  Uri? _activeUrl;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _HybridAudioLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.sourceId != widget.sourceId) {
      _resolve();
    }
  }

  void _resolve() {
    final AudioArtworkCache cache = AudioArtworkCache.instance;
    if (!cache.isManifestLoaded) {
      final int gen = ++_generation;
      unawaited(
        cache.ensureManifestLoaded().then((_) {
          if (mounted && gen == _generation) setState(_resolve);
        }),
      );
      return;
    }
    final String? bundled = cache.bundledAssetFor(
      sourceId: widget.sourceId,
      url: widget.url,
    );
    if (bundled != null) {
      _bytes = null;
      _activeUrl = null;
      return;
    }
    final Uri? effectiveUrl =
        widget.url ?? cache.fallbackArtworkUri(widget.sourceId);
    _activeUrl = effectiveUrl;
    if (effectiveUrl == null) {
      _bytes = null;
      return;
    }
    final Uint8List? mem = cache.cachedMemoryThumbnail(effectiveUrl);
    if (mem != null) {
      _bytes = mem;
      return;
    }
    _bytes = null;
    final int gen = ++_generation;
    unawaited(
      cache
          .getOrFetchThumbnail(
            effectiveUrl,
            contain: widget.fit == BoxFit.contain,
          )
          .then((Uint8List? data) {
            if (!mounted || gen != _generation || data == null) return;
            setState(() => _bytes = data);
          }),
    );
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
    if (_bytes != null && _activeUrl != null) {
      return Image.memory(
        _bytes!,
        fit: widget.fit,
        cacheWidth: 64,
        cacheHeight: 64,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    return widget.fallback;
  }
}
