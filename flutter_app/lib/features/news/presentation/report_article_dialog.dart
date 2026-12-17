import 'package:material_ui/material_ui.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';

Future<void> reportArticle(BuildContext context, NewsArticle article, PlatformServices platform, DocumentStore store) async {
  const List<String> reasons = <String>[
    'Incorrect or misleading', 'Broken link or image', 'Inappropriate content', 'Other',
  ];
  final TextEditingController note = TextEditingController();
  String reason = reasons.first;
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => StatefulBuilder(
      builder: (BuildContext context, StateSetter update) => AlertDialog(
        title: const Text('Report article'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            const Text('Choose a reason and share the report. Quickies keeps a copy on this device.'),
            DropdownButton<String>(
              value: reason, isExpanded: true,
              items: reasons.map((String label) => DropdownMenuItem<String>(
                value: label, child: Text(label, overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (String? selected) { if (selected != null) update(() => reason = selected); },
            ),
            TextField(controller: note, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Details (optional)')),
          ]),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Share report')),
        ],
      ),
    ),
  );
  final String details = note.text.trim();
  note.dispose();
  if (confirmed != true) return;
  final DateTime now = DateTime.now();
  await store.put(Buckets.reports, StoredDocument('${article.id}:${now.microsecondsSinceEpoch}', <String, Object?>{
    'articleId': article.id, 'url': article.url.toString(), 'headline': article.headline,
    'reason': reason, 'details': details,
  }, now));
  await store.prune(Buckets.reports, maxEntries: 50, before: DateTime.fromMillisecondsSinceEpoch(0));
  await platform.share(<String>[
    'Article: ${article.headline}', 'Publisher: ${article.publisher}', article.url.toString(),
    'Reason: $reason', if (details.isNotEmpty) details,
  ].join('\n'));
}
