import 'dart:async';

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
    this.initialsLabel,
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
  final String? initialsLabel;
  final BoxFit fit;

  static final _ArticleImageCache _articles = _ArticleImageCache(
    Config(
      'quickies-article-artwork',
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 350,
    ),
  );
  static final _warming = <Uri, Future<void>>{};
  static ImageProvider _provider(Uri source) => ResizeImage.resizeIfNeeded(
    1080, null, CachedNetworkImageProvider(source.toString(),
      cacheManager: _articles, maxWidth: 1200,
    ),
  );

  static Future<void> preload(Uri image, {bool decode = false}) {
    if (_warming[image] case final Future<void> pending) return pending;
    if (_warming.length >= 5) return Future.value();
    final work = () async {
      if (!decode) {
        await _articles.getImageFile(image.toString(), maxWidth: 1200).last;
        return;
      }
      // Resolve the exact provider used in the article card.
      final stream = _provider(image).resolve(ImageConfiguration.empty);
      final result = Completer<void>();
      final listener = ImageStreamListener(
        (frame, _) {
          frame.dispose();
          if (!result.isCompleted) result.complete();
        },
        onError: (error, stack) {
          if (!result.isCompleted) result.completeError(error, stack);
        },
      );
      stream.addListener(listener);
      try {
        await result.future.timeout(const Duration(seconds: 4));
      } finally {
        stream.removeListener(listener);
      }
    }().onError<Object>((_, _) {}).whenComplete(() {
      _warming.remove(image);
    });
    return _warming[image] = work;
  }

  @override
  Widget build(BuildContext context) {
    if (!logo) {
      final source = url;
      return source == null
          ? fallback
          : _ReaderArtwork(key: ValueKey(source), url: source, fit: fit, fallback: fallback);
    }
    final artworkFallback = initialsLabel == null ? fallback : _InitialsArtwork(initialsLabel!);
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
          fallback: artworkFallback,
        ),
      ),
    );
  }
}

class _ReaderArtwork extends StatefulWidget {
  const _ReaderArtwork({required this.url, required this.fit, required this.fallback, super.key});
  final Uri url;
  final BoxFit fit;
  final Widget fallback;

  @override
  State<_ReaderArtwork> createState() => _ReaderArtworkState();
}

class _ReaderArtworkState extends State<_ReaderArtwork> {
  Timer? _retry;
  bool _retried = false;

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = CachedArtwork._provider(widget.url);
    return Image(
      key: ValueKey(_retried),
      image: provider,
      fit: widget.fit,
      frameBuilder: (_, child, frame, synchronous) =>
          frame != null || synchronous ? child : widget.fallback,
      errorBuilder: (_, _, _) {
        if (!_retried) {
          _retry ??= Timer(const Duration(milliseconds: 850), () async {
            await provider.evict();
            if (mounted) setState(() => _retried = true);
          });
        }
        return widget.fallback;
      },
    );
  }
}

class _InitialsArtwork extends StatelessWidget {
  const _InitialsArtwork(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true)
        .allMatches(label).map((m) => m[0]!).toList();
    final acronym = words.where((word) => RegExp(r'^[A-Z]{2,4}$').hasMatch(word)).firstOrNull;
    final initials = acronym ?? words.take(3).map((word) => String.fromCharCode(word.runes.first)).join().toUpperCase();
    const colors = [Color(0xff681919), Color(0xff233958), Color(0xff16423c), Color(0xff48345c)];
    final hue = label.runes.fold(0, (sum, rune) => sum + rune) % colors.length;
    return ColoredBox(
      color: colors[hue],
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(initials.isEmpty ? 'Q' : initials,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800,
                letterSpacing: .4, color: Colors.white)),
          ),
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
    return widget.fallback;
  }
}
