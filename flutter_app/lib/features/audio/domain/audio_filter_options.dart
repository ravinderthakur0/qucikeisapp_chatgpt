import 'dart:convert';

import 'package:flutter/services.dart';

import 'audio_normalization.dart';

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

  AudioFilterOptions filtered({
    required Set<String> allowedCountries,
    required Set<String> allowedLanguages,
  }) {
    Map<String, List<AudioChoice>> prune(
      Map<String, List<AudioChoice>> source,
      Set<String> allowed, {
      required bool upper,
    }) {
      if (allowed.isEmpty) return const <String, List<AudioChoice>>{};
      final Map<String, List<AudioChoice>> out = <String, List<AudioChoice>>{};
      for (final MapEntry<String, List<AudioChoice>> entry in source.entries) {
        final List<AudioChoice> kept = entry.value.where((AudioChoice item) {
          final String key = upper ? item.code.toUpperCase() : normalizeLanguageCode(item.code);
          return allowed.contains(key);
        }).toList();
        if (kept.isNotEmpty) out[entry.key] = kept;
      }
      return out;
    }

    return AudioFilterOptions(
      prune(countries, allowedCountries.map((String c) => c.toUpperCase()).toSet(), upper: true),
      prune(languages, allowedLanguages.map(normalizeLanguageCode).toSet(), upper: false),
    );
  }

  String languageLabel(String code) {
    final String normalized = normalizeLanguageCode(code);
    return switch (normalized) {
      '' => '',
      'en' => 'English',
      'fr' => 'French',
      _ => _label(languages, normalized).isNotEmpty ? _label(languages, normalized) : code,
    };
  }

  String countryLabel(String code) {
    final String upper = code.trim().toUpperCase();
    return upper.isEmpty ? '' : _label(countries, upper);
  }

  String _label(Map<String, List<AudioChoice>> groups, String code) {
    for (final List<AudioChoice> group in groups.values) {
      for (final AudioChoice item in group) {
        if (item.code.toUpperCase() == code.toUpperCase()) return item.label;
      }
    }
    return code;
  }
}
