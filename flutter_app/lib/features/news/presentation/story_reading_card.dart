import 'package:material_ui/material_ui.dart';

import '../../../core/models/news_article.dart';
import '../domain/story_cluster.dart';

enum StoryAction { coverage, original, hide, report }

class StoryReadingCard extends StatelessWidget {
  const StoryReadingCard({
    required this.story,
    required this.saved,
    required this.onBookmark,
    required this.onShare,
    required this.onOriginal,
    required this.onNarrate,
    required this.onAction,
    this.researchButton,
    super.key,
  });

  final StoryCluster story;
  final bool saved;
  final VoidCallback onBookmark;
  final VoidCallback onShare;
  final VoidCallback onOriginal;
  final VoidCallback onNarrate;
  final ValueChanged<StoryAction> onAction;
  final Widget? researchButton;

  @override
  Widget build(BuildContext context) {
    final NewsArticle article = story.lead;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color card = colors.surface;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: card,
        child: LayoutBuilder(builder: (BuildContext context, BoxConstraints bounds) {
          final double heroHeight = bounds.maxHeight * .41;
          return Column(
            children: <Widget>[
              SizedBox(
                height: heroHeight + 16,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    Positioned.fill(
                      bottom: 16,
                      child: article.imageUrl == null
                          ? ColoredBox(color: colors.surfaceContainer)
                          : Image.network(
                              article.imageUrl.toString(), fit: BoxFit.cover, gaplessPlayback: true,
                              errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                                  ColoredBox(color: colors.surfaceContainer),
                            ),
                    ),
                    Positioned(
                      top: 8, right: 8,
                      child: PopupMenuButton<StoryAction>(
                        tooltip: 'Article options',
                        onSelected: onAction,
                        style: IconButton.styleFrom(backgroundColor: const Color(0x99000000), foregroundColor: Colors.white),
                        itemBuilder: (BuildContext context) => <PopupMenuEntry<StoryAction>>[
                          const PopupMenuItem<StoryAction>(value: StoryAction.coverage, child: Text('Story coverage')),
                          const PopupMenuItem<StoryAction>(value: StoryAction.original, child: Text('Open original')),
                          const PopupMenuItem<StoryAction>(value: StoryAction.hide, child: Text('Not interested')),
                          const PopupMenuItem<StoryAction>(value: StoryAction.report, child: Text('Report article')),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 0, right: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: card, borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                        ),
                        child: Row(
                          children: <Widget>[
                            IconButton(
                              tooltip: saved ? 'Remove bookmark' : 'Bookmark',
                              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_outline),
                              onPressed: onBookmark,
                            ),
                            IconButton(tooltip: 'Share article', icon: const Icon(Icons.share_outlined), onPressed: onShare),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: PageStorageKey<String>('article-text:${article.id}'),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (article.sponsored) const Text('Sponsored'),
                      Text(article.headline, style: TextStyle(
                        fontSize: 22, height: 27 / 22, fontWeight: FontWeight.w600,
                        fontFamily: 'Roboto', color: colors.onSurface,
                      )),
                      if (article.summary.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(article.summary, style: TextStyle(
                          fontSize: 17, height: 24 / 17, fontFamily: 'Roboto', color: colors.onSurfaceVariant,
                        )),
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 8, 3),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: InkWell(
                        onTap: onOriginal,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(<String>[
                                  if (article.publishedAt.millisecondsSinceEpoch > 0) _relative(article.publishedAt),
                                  if (article.author case final String name) name,
                                ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelMedium),
                                Row(
                                  children: <Widget>[
                                    Flexible(child: Text(article.sponsored ? 'Visit sponsor' : article.publisher,
                                      overflow: TextOverflow.ellipsis, style: TextStyle(color: colors.primary))),
                                    const SizedBox(width: 4),
                                    Icon(Icons.open_in_new, size: 14, color: colors.primary),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(tooltip: 'Read aloud', icon: const Icon(Icons.volume_up_outlined), onPressed: onNarrate),
                    if (researchButton case final Widget button) button,
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  String _relative(DateTime date) {
    final Duration age = DateTime.now().difference(date);
    if (age.inMinutes <= 0) return 'Just now';
    if (age.inHours == 0) return '${age.inMinutes}m ago';
    if (age.inDays == 0) return '${age.inHours}h ago';
    return '${age.inDays}d ago';
  }
}
