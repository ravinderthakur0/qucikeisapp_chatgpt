import 'dart:convert';

import '../../../core/data/bounded_http.dart';
import '../../news/data/news_sources.dart';

class RemoteAudioCatalogue {
  RemoteAudioCatalogue(this.http);

  static const _apiHost = String.fromEnvironment(
    'QUICKIES_AUDIO_API_HOST',
    defaultValue: 'terminal.quickies.online',
  );

  final BoundedHttp http;
  final Map<String, String?> _cursors = {};
  DateTime? _retryAfter;

  Future<({List<Map<String, Object?>> items, bool hasMore})?> search({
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
    try {
      final response = await http.get(
        Uri.https(_apiHost, '/v1/search', {
          ...parameters,
          'cursor': ?cursor,
        }),
        deadline: const Duration(seconds: 3),
        limit: 128 * 1024,
      );
      final data = asMap(jsonDecode(utf8.decode(response.bytes)));
      final rows = data['items'];
      if (rows is! List<Object?>) return null;
      final next = data['nextCursor'];
      _cursors['$key/${page + 1}'] = next is String ? next : null;
      if (_cursors.length > 100) _cursors.remove(_cursors.keys.first);
      return (
        items: rows.whereType<Map<String, Object?>>().toList(),
        hasMore: next is String,
      );
    } on HttpFailure catch (error) {
      if (error.status == 429 || error.status >= 500) {
        _retryAfter = DateTime.now().add(
          Duration(seconds: error.status == 429 ? 60 : 120),
        );
      }
      return null;
    } on Exception {
      _retryAfter = DateTime.now().add(const Duration(seconds: 30));
      return null;
    }
  }
}
