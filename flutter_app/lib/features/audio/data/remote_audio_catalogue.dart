import 'dart:convert';

import '../../../core/data/bounded_http.dart';
import '../../news/data/news_sources.dart';
import '../../news/data/rss_health.dart';

class RemoteAudioCatalogue {
  RemoteAudioCatalogue(this.http, {this.health});

  static const _endpoint = String.fromEnvironment(
    'QUICKIES_AUDIO_SEARCH_URL',
    defaultValue: 'https://terminal.quickies.online/v1/search',
  );
  final BoundedHttp http;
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
  }) async {
    if (_retryAfter?.isAfter(DateTime.now()) ?? false) return null;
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
    if (page > 0 && cursor == null) return null;
    final operation = switch (kind) {
      'radio' => 'radio_search',
      'brief' => 'brief_search',
      _ => 'podcast_search',
    };
    try {
      final response = await http.get(
        Uri.parse(_endpoint).replace(queryParameters: {
          ...parameters,
          'cursor': ?cursor,
        }),
        deadline: const Duration(seconds: 3),
        limit: 128 * 1024,
      );
      final data = asMap(jsonDecode(utf8.decode(response.bytes)));
      final rows = data['items'];
      if (rows is! List<Object?>) throw const FormatException();
      health?.success(operation, 'quickies_audio');
      final next = data['nextCursor'];
      _cursors['$key/${page + 1}'] = next is String ? next : null;
      if (_cursors.length > 100) _cursors.remove(_cursors.keys.first);
      return (
        items: rows.whereType<Map<String, Object?>>().toList(),
        hasMore: next is String,
        complete: data['complete'] != false,
      );
    } on HttpFailure catch (error) {
      health?.failure(operation, 'quickies_audio', error);
      if (error.status == 429 || error.status >= 500) {
        _retryAfter = DateTime.now().add(
          Duration(seconds: error.status == 429 ? 60 : 120),
        );
      }
      return null;
    } on Exception catch (error) {
      health?.failure(operation, 'quickies_audio', error);
      _retryAfter = DateTime.now().add(const Duration(seconds: 30));
      return null;
    }
  }
}
