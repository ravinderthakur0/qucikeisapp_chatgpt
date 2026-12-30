import 'package:flutter/services.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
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
  const ResearchInstructions(this.fallback);

  final String fallback;

  static Future<ResearchInstructions> load(AssetBundle assets) async =>
      ResearchInstructions(
        (await assets.loadString('assets/research/master-prompt.txt')).trim(),
      );

  String buildPrompt(StoryCluster story, ResearchProvider provider) {
    final NewsArticle article = story.lead;
    final Map<String, String> values = <String, String>{
      'HEADLINE': _limit(article.headline, 300),
      'RSS_DESCRIPTION': _limit(article.summary, 2500),
      'CATEGORY': _limit(article.category, 80),
      'PUBLISHER': _limit(article.publisher, 120),
      'AUTHOR': _limit(article.author ?? '', 120),
      'DATE': article.publishedAt.millisecondsSinceEpoch > 0
          ? article.publishedAt.toIso8601String()
          : '',
      'URL': _limit(article.url.toString(), 1000),
    };
    final prompt = StringBuffer()
      ..writeln(fallback.replaceAll('ChatGPT', provider.label));
    prompt.writeln('Article context:');
    for (final MapEntry<String, String> entry in values.entries.where(
      (MapEntry<String, String> entry) => entry.value.isNotEmpty,
    )) {
      prompt.writeln('${entry.key}: ${entry.value}');
    }
    return prompt.toString().trim();
  }

  Future<void> launch(
    PlatformServices platform,
    StoryCluster story,
    ResearchProvider provider,
  ) async {
    final String prompt = buildPrompt(story, provider);
    final Uri url = Uri.https(provider.host, provider.path, <String, String>{
      'q': prompt,
    });
    if (provider == ResearchProvider.grok || url.toString().length > 6000) {
      await platform.copyText(prompt);
      await platform.openLink(Uri.https(provider.host, provider.path));
    } else {
      await platform.openLink(url);
    }
  }

  String _limit(String value, int length) =>
      String.fromCharCodes(value.runes.take(length));
}
