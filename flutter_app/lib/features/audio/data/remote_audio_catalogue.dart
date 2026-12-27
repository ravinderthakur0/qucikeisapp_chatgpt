import 'package:quickies/core/data/technical_log.dart';
import 'dart:convert';

import 'package:http/http.dart' show RequestAbortedException;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import 'package:crypto/crypto.dart';
import '../../news/data/news_sources.dart';
import '../../news/data/rss_health.dart';

class RemoteAudioCatalogue {
  RemoteAudioCatalogue(this.http, {required this.store, this.health});

  static const endpoint = String.fromEnvironment(
    'QUICKIES_AUDIO_SEARCH_URL',
    defaultValue: 'https://terminal.quickies.online/v1/search',
  );
  final BoundedHttp http;
  final DocumentStore store;
  // Directory results remain transient. A provider opt-in never overrides a veto.
  bool _visible(Map<String,Object?> row)=>row['enabled']!=false &&
    (row['usagePermission']==null || row['usagePermission']=='approved') &&
    row['removed']!=true && row['blocked']!=true && row['appImportAllowed']!=false &&
    row['private']!=true && row['restricted']!=true && row['authorized']!=false &&
    (row['access']==null || row['access']=='public') &&
    (row['rightsStatus']==null || row['rightsStatus']=='unverified' && row['access']=='public' ||
        const {'approved','verified','permitted','licensed'}.contains(row['rightsStatus']));

  static const _cache = 'audio-search-pages';
  final RssHealth? health;
  final Map<String, String?> _cursors = {};
  DateTime? _retryAfter;

  Future<({List<Map<String, Object?>> items, bool hasMore, bool complete})?> search({
    required String kind,
    required String query,
    required String language,
    required String country,
    required String category,
    required int page,
    Future<void>? cancellation,
    void Function(List<Map<String, Object?>>)? onCached,
  }) async {
    final parameters = {
      'kind': kind,
      if (query.isNotEmpty) 'q': query,
      if (language.isNotEmpty) 'language': language,
      if (country.isNotEmpty) 'country': country,
      if (category.isNotEmpty) 'category': category,
    };
    final key = jsonEncode(parameters);
    final cursorKey = '$key/$page';
    final cursor = _cursors[cursorKey];
    final cacheKey = sha256.convert(utf8.encode(cursorKey)).toString();
    final now = DateTime.now();
    bool recent = false;
    Future<({List<Map<String, Object?>> items, bool hasMore, bool complete})?> cached() async {
      try {
        final saved = await store.get(_cache, cacheKey);
        if (saved == null || now.difference(saved.updatedAt) > const Duration(days: 2)) return null;
        recent = now.difference(saved.updatedAt) < const Duration(minutes: 15);
        final items = (saved.payload['items']! as List).whereType<Map<String, Object?>>().where(_visible).toList();
        final next = saved.payload['cursor'];
        if (next is String) _cursors['$key/${page + 1}'] = next;
        tech.event(Op.audioSearch, source: Origin.cache, stage: Stage.cached, category: kind, received: items.length);
        return (items: items, hasMore: next is String, complete: saved.payload['complete'] == true);
      } on Object catch (error, stack) {
        tech.event(Op.audioSearch, source: Origin.cache, error: error, stack: stack);
        return null;
      }
    }
    final local = await cached().timeout(const Duration(milliseconds: 300), onTimeout: () => null);
    if (local != null && local.items.isNotEmpty) {
      if (recent) return local;
      onCached?.call(local.items);
    }
    if ((_retryAfter?.isAfter(now) ?? false) || (page > 0 && cursor == null)) {
      return local;
    }
    final operation = switch (kind) {
      'radio' => 'radio_search',
      'brief' => 'brief_search',
      _ => 'podcast_search',
    };
    try {
      final response = await http.get(
        Uri.parse(endpoint).replace(queryParameters: {
          ...parameters,
          'cursor': ?cursor,
        }),
        deadline: const Duration(seconds: 2),
        cancellation: cancellation,
        limit: 128 * 1024,
      );
      final data = asMap(jsonDecode(utf8.decode(response.bytes)));
      final rows = data['items'];
      if (rows is! List<Object?>) throw const FormatException();
      health?.success(operation, 'quickies_audio');
      final next = data['nextCursor'];
      _cursors['$key/${page + 1}'] = next is String ? next : null;
      if (_cursors.length > 100) _cursors.remove(_cursors.keys.first);
      final items = rows.whereType<Map<String, Object?>>().where(_visible).toList();
      tech.event(Op.audioSearch, category: kind, received: items.length,
          source: Origin.internet, stage: data['complete'] == false ? Stage.partial : Stage.completed);
      if (rows.isEmpty && data['complete'] != true && local != null) return local;
      if (items.isEmpty && local != null) {
        await store.delete(_cache, cacheKey);
      } else if (items.isNotEmpty) {
        try {
          await store.put(_cache, StoredDocument(cacheKey, {'items': items, 'cursor': next, 'complete': data['complete'] == true}, now));
          await store.prune(_cache, maxEntries: 100, before: now.subtract(const Duration(days: 2)));
        } on Exception {
          // Storage may be unavailable independently of the catalogue.
        }
      }
      return (
        items: items,
        hasMore: next is String,
        complete: data['complete'] != false,
      );
    } on RequestAbortedException {
      return local;
    } on HttpFailure catch (error) {
      health?.failure(operation, 'quickies_audio', error);
      if (error.status == 429 || error.status >= 500) {
        final requested = int.tryParse(error.retryAfter ?? '');
        final delay = requested?.clamp(1, 900) ??
            (error.status == 429 ? 60 : 120);
        _retryAfter = DateTime.now().add(Duration(seconds: delay));
      }
      return local;
    } on Exception catch (error) {
      health?.failure(operation, 'quickies_audio', error);
      _retryAfter = DateTime.now().add(const Duration(seconds: 30));
      return local;
    }
  }
}
