import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

class CachedArtwork extends StatelessWidget {
  const CachedArtwork({
    required this.url,
    required this.fallback,
    this.logo = false,
    this.fit = BoxFit.cover,
    super.key,
  });

  final Uri? url;
  final Widget fallback;
  final bool logo;
  final BoxFit fit;

  static final CacheManager _logos = CacheManager(
    Config('quickies-audio-artwork', stalePeriod: const Duration(days: 30), maxNrOfCacheObjects: 750),
  );
  static final CacheManager _articles = CacheManager(
    Config('quickies-article-artwork', stalePeriod: const Duration(days: 7), maxNrOfCacheObjects: 350),
  );
  static final Map<Uri, DateTime> _recentFailures = <Uri, DateTime>{};

  @override
  Widget build(BuildContext context) {
    final Uri? source = url;
    final Widget content;
    final DateTime? failedAt = source == null ? null : _recentFailures[source];
    if (source == null || (failedAt != null && DateTime.now().difference(failedAt) < const Duration(minutes: 4))) {
      content = fallback;
    } else {
      content = CachedNetworkImage(
        imageUrl: source.toString(),
        cacheManager: logo ? _logos : _articles,
        memCacheWidth: logo ? 96 : 1080,
        maxWidthDiskCache: logo ? 128 : 1200,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        fit: fit,
        placeholder: (BuildContext context, String url) => fallback,
        errorWidget: (BuildContext context, String url, Object error) {
          _recentFailures[source] = DateTime.now();
          if (_recentFailures.length > 400) _recentFailures.remove(_recentFailures.keys.first);
          return fallback;
        },
      );
    }
    if (!logo) return content;
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: ColoredBox(
        color: const Color(0xFF151515),
        child: content,
      ),
    );
  }
}
