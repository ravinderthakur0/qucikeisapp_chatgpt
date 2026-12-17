import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import '../../news/domain/story_cluster.dart';

enum ResearchProvider {
  chatGpt('ChatGPT', 'chatgpt.com', '/'),
  perplexity('Perplexity', 'www.perplexity.ai', '/search'),
  grok('Grok', 'grok.com', '/');

  const ResearchProvider(this.label, this.host, this.path);

  final String label;
  final String host;
  final String path;
}

class ResearchInstructions {
  const ResearchInstructions(this.defaults, this.fallback);

  final Map<String, Object?> defaults;
  final String fallback;

  static Future<ResearchInstructions> load(AssetBundle assets) async => ResearchInstructions(
    asMap(jsonDecode(await assets.loadString('assets/research/default-research.json'))),
    (await assets.loadString('assets/research/master-prompt.txt')).trim(),
  );

  String buildPrompt(
    StoryCluster story, ResearchProvider provider, {
    String custom = '', String remoteMaster = '',
  }) {
    final NewsArticle article = story.lead;
    final Map<String, String> values = <String, String>{
      'HEADLINE': _limit(article.headline, 300),
      'RSS_DESCRIPTION': _limit(article.summary, 2500),
      'CATEGORY': _limit(article.category, 80),
      'PUBLISHER': _limit(article.publisher, 120),
      'AUTHOR': _limit(article.author ?? '', 120),
      'DATE': article.publishedAt.millisecondsSinceEpoch > 0 ? article.publishedAt.toIso8601String() : '',
      'URL': _limit(article.url.toString(), 1000),
    };
    Map<String, Object?>? configured;
    try {
      final Map<String, Object?> parsed = asMap(jsonDecode(remoteMaster));
      if (parsed['version'] == 2) configured = parsed;
    } on FormatException {
      configured = null;
    }

    String instruction(String key) {
      final Object? value = configured?[key];
      return value is String && value.trim().isNotEmpty ? value : defaults[key] as String? ?? '';
    }

    final List<String> shared = <String>[
      instruction('shared'), instruction('evidence'),
      if (remoteMaster.trim().isEmpty) fallback else if (configured == null) remoteMaster,
    ];
    final List<String> base = <String>[...shared, instruction(provider.label)];
    String additional = custom.trim();
    for (final String previous in <String>[
      ...base,
      <String>[
        ...shared.where((String text) => text.trim().isNotEmpty),
        for (final ResearchProvider item in ResearchProvider.values) '${item.label}\n${instruction(item.label)}',
      ].join('\n\n'),
    ]) {
      if (previous.trim().isNotEmpty && additional.startsWith(previous.trim())) {
        additional = additional.substring(previous.trim().length).trim();
      }
    }

    final StringBuffer prompt = StringBuffer();
    for (final String text in base.where((String text) => text.trim().isNotEmpty)) {
      prompt.writeln(text.replaceAllMapped(RegExp(r'\[([A-Z_]+)\]'), (Match match) {
        final String? value = values[match.group(1)];
        return value == null ? match.group(0)! : (value.isEmpty ? 'Unknown' : value);
      }));
    }
    if (additional.isNotEmpty) prompt.writeln('Reader preferences: $additional');
    prompt.writeln('Article context:');
    for (final MapEntry<String, String> entry in values.entries.where((MapEntry<String, String> entry) => entry.value.isNotEmpty)) {
      prompt.writeln('${entry.key}: ${entry.value}');
    }
    return prompt.toString().trim();
  }

  Future<void> launch(
    PlatformServices platform, StoryCluster story, ResearchProvider provider, {
    String custom = '', String remoteMaster = '',
  }) async {
    final String prompt = buildPrompt(story, provider, custom: custom, remoteMaster: remoteMaster);
    final Uri url = Uri.https(provider.host, provider.path, <String, String>{'q': prompt});
    if (provider == ResearchProvider.grok || url.toString().length > 6000) {
      await platform.copyText(prompt);
      await platform.openLink(Uri.https(provider.host, provider.path));
    } else {
      await platform.openLink(url);
    }
  }

  String _limit(String value, int length) => String.fromCharCodes(value.runes.take(length));
}
