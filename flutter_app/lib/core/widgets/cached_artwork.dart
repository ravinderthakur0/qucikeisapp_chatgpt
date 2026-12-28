import 'dart:async';
import 'dart:math' as math;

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
    this.radio = false,
    this.fit = BoxFit.cover,
    super.key,
  });

  final Uri? url;
  final Widget fallback;
  final String? sourceId;
  final Uri? feed;
  final List<Uri> alternateArtwork;
  final Uri? publisherSite;
  final bool logo, radio;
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
    1080,
    null,
    CachedNetworkImageProvider(
      source.toString(),
      cacheManager: _articles,
      maxWidth: 1200,
    ),
  );

  static Future<void> preload(Uri image, {bool decode = false}) {
    if (_warming[image] case final Future<void> pending) return pending;
    if (_warming.length >= 5) return Future.value();
    final work =
        () async {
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
          : _ReaderArtwork(
              key: ValueKey(source),
              url: source,
              fit: fit,
              fallback: fallback,
            );
    }
    final artworkFallback = initialsLabel == null
        ? fallback
        : _InitialsArtwork(
            initialsLabel!,
            radio ? sourceId ?? initialsLabel! : null,
          );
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
  const _ReaderArtwork({
    required this.url,
    required this.fit,
    required this.fallback,
    super.key,
  });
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
  const _InitialsArtwork(this.label, this.station);
  final String? station;
  final String label;

  @override
  Widget build(BuildContext context) {
    final words = RegExp(
      r'[\p{L}\p{N}]+',
      unicode: true,
    ).allMatches(label).map((m) => m[0]!).toList();
    final acronym = words
        .where((word) => RegExp(r'^[A-Z]{2,4}$').hasMatch(word))
        .firstOrNull;
    final initials =
        acronym ??
        words
            .take(3)
            .map((word) => String.fromCharCode(word.runes.first))
            .join()
            .toUpperCase();
    if (station case final String key) {
      final seed = key.runes.fold<int>(0, (h, v) => (h * 31 + v) & 0x7fffffff);
      final style = seed % 6;
      return CustomPaint(
        painter: _StationPattern(seed),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (style == 5)
                    const Icon(
                      Icons.radio_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  Text(
                    initials.isEmpty ? 'Q' : initials,
                    style: const TextStyle(
                      fontSize: 18,
                      color: Colors.white,
                      letterSpacing: .4,
                      fontWeight: FontWeight.w800,
                      shadows: [Shadow(blurRadius: 3, color: Colors.black54)],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    const colors = [
      Color(0xff681919),
      Color(0xff233958),
      Color(0xff16423c),
      Color(0xff48345c),
    ];
    final hue = label.runes.fold(0, (sum, rune) => sum + rune) % colors.length;
    return ColoredBox(
      color: colors[hue],
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              initials.isEmpty ? 'Q' : initials,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: .4,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Static, generated only for a visible station whose artwork is not ready.
class _StationPattern extends CustomPainter {
  const _StationPattern(this.seed);
  final int seed;
  @override
  bool shouldRepaint(_StationPattern old) => seed != old.seed;

  @override
  void paint(Canvas canvas, Size size) {
    final hue = ((seed ~/ 6) % 360).toDouble();
    final bounds = Offset.zero & size;
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        HSLColor.fromAHSL(1, hue, .69, .33).toColor(),
        HSLColor.fromAHSL(1, (hue + 46) % 360, .76, .16).toColor(),
      ],
    );
    canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
    final ink = Paint()
      ..color = const Color(0x39ffffff)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    final unit = size.shortestSide;
    final center = size.center(Offset.zero);
    switch (seed % 6) {
      case 0:
        ink.style = PaintingStyle.stroke;
        for (int k = 0; k < 3; k++) {
          final path = Path();
          for (int i = 0; i <= 24; i++) {
            final y =
                center.dy +
                unit * (.14 + .05 * k) * math.sin(i * .33 + k + seed % 11);
            if (i == 0) {
              path.moveTo(0, y);
            } else {
              path.lineTo(size.width * i / 24, y);
            }
          }
          canvas.drawPath(path, ink);
        }
      case 1:
        for (int k = 0; k < 5; k++) {
          final height = unit * (.24 + ((seed >> (2 * k)) % 64) / 120);
          final bar = Rect.fromCenter(
            center: Offset(size.width * (.16 + .17 * k), center.dy),
            width: unit * .10,
            height: height,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(bar, Radius.circular(unit * .06)),
            ink,
          );
        }
      case 2:
        ink.style = PaintingStyle.stroke;
        for (int i = 0; i < 3; i++) {
          final circle = Rect.fromCircle(
            center: center,
            radius: unit * (.25 + i * .1),
          );
          for (final start in [-.85, math.pi - .85]) {
            canvas.drawArc(circle, start, 1.7, false, ink);
          }
        }
      case 3:
        canvas.drawPath(
          Path()
            ..moveTo(size.width * .3, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width, size.height * .69)
            ..close(),
          ink,
        );
        canvas.drawPath(
          Path()
            ..moveTo(0, size.height * .4)
            ..lineTo(0, size.height)
            ..lineTo(size.width * .7, size.height)
            ..close(),
          ink..color = Colors.black12,
        );
      case 4:
        canvas.save();
        canvas.translate(center.dx, center.dy);
        for (int i = 0; i < 20; i++) {
          canvas.drawLine(
            Offset(0, unit * .44),
            Offset(0, unit * (i % 5 == 0 ? .34 : .39)),
            ink,
          );
          canvas.rotate(math.pi / 10);
        }
        canvas.restore();
      case 5:
        canvas.drawCircle(
          center,
          unit * .5,
          ink
            ..shader = const RadialGradient(
              colors: [Colors.white24, Colors.transparent],
            ).createShader(bounds),
        );
    }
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
  ScrollPosition? _position;
  bool _scheduled = false;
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

  Iterable<({Uri url, bool feed, bool site})> _candidates() sync* {
    for (final Uri url in <Uri>{?widget.url, ...widget.alternateArtwork}) {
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
    for (final candidate in _candidates()) {
      final Uint8List? cached = cache.cachedMemoryThumbnail(
        candidate.url,
        fromFeed: candidate.feed,
        fromSite: candidate.site,
      );
      if (cached == null) continue;
      _bytes = cached;
      _settled = true;
      return;
    }
  }

  void _schedule() {
    if (_scheduled || _settled || _loading || !_enabled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_settled && !_loading && _priority() > 0) unawaited(_resolve());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _resolve() async {
    final int generation = _generation;
    int priority() => generation == _generation ? _priority() : 0;
    setState(() => _loading = true);
    final AudioArtworkCache cache = AudioArtworkCache.instance;
    Uint8List? bytes;
    final candidates = _candidates().toList();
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
    }
    if (!mounted || generation != _generation) return;
    final bool settled = bytes != null || priority() > 0;
    setState(() {
      _loading = false;
      _settled = settled;
      _bytes = bytes;
    });
  }

  @override
  void dispose() {
    _generation++;
    _position?.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes == null) return widget.fallback;
    final provider = MemoryImage(_bytes!);
    return Image(
      image: ResizeImage.resizeIfNeeded(64, 64, provider),
      fit: widget.fit,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, synchronous) =>
          synchronous || frame != null ? child : widget.fallback,
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}
