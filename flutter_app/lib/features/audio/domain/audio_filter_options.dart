import 'dart:convert';

import 'package:flutter/services.dart';

class AudioChoice {
  const AudioChoice(this.code, this.label);

  final String code;
  final String label;
}

class AudioFilterOptions {
  const AudioFilterOptions(this.countries, this.languages);

  final Map<String, List<AudioChoice>> countries;
  final Map<String, List<AudioChoice>> languages;

  static Future<AudioFilterOptions> load(AssetBundle assets) async {
    final Object? data = jsonDecode(await assets.loadString('assets/audio/filter-options.json'));
    final Map<String, Object?> root = data is Map<String, Object?> ? data : <String, Object?>{};
    Map<String, List<AudioChoice>> groups(String id) {
      final Object? raw = root[id];
      if (raw is! Map<String, Object?>) return <String, List<AudioChoice>>{};
      return raw.map((String title, Object? rows) => MapEntry<String, List<AudioChoice>>(
        title,
        <AudioChoice>[
          if (rows is List<Object?>)
            for (final Object? row in rows)
              if (row case <Object?>[final String code, final String label]) AudioChoice(code, label),
        ],
      ));
    }
    return AudioFilterOptions(groups('countries'), groups('languages'));
  }

  String languageLabel(String code) => switch (code) {
    '' => '',
    'en' => 'English',
    'fr' => 'French',
    _ => _label(languages, code),
  };

  String countryLabel(String code) => _label(countries, code);

  String _label(Map<String, List<AudioChoice>> groups, String code) {
    for (final List<AudioChoice> group in groups.values) {
      for (final AudioChoice item in group) {
        if (item.code == code) return item.label;
      }
    }
    return code;
  }
}
