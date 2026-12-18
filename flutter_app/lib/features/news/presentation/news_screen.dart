import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../ads/demo_feed_ad.dart';
import '../domain/article_links.dart';
import '../domain/reader_ranking.dart';
import '../domain/story_cluster.dart';
import '../data/news_repository.dart';
import 'news_controller.dart';
import 'story_reading_card.dart';
import 'report_article_dialog.dart';

typedef DailyIntroBuilder = Widget Function(
  BuildContext context,
  VoidCallback continueToNews,
  ValueChanged<NewsArticle> openLocal,
);
typedef ResearchButtonBuilder = Widget Function(
  BuildContext context,
  StoryCluster story,
  bool visible,
);

class _FirstNewsProgress extends StatelessWidget {
  const _FirstNewsProgress({required this.stage});

  final NewsLoadStage stage;

  static const List<String> _labels = [
    'Identifying your region',
    'Connecting to news sources',
    'Retrieving latest articles',
    'Preparing your feed',
  ];

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF151515),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF333333)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int index = 0; index < _labels.length; index++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 16,
                      child: index < stage.index
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 16,
                            )
                          : index == stage.index && !reduceMotion
                          ? const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFFB80000),
                            )
                          : Icon(
                              Icons.circle,
                              size: 6,
                              color: index == stage.index
                                  ? const Color(0xFFB80000)
                                  : Colors.white38,
                            ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        _labels[index],
                        style: TextStyle(
                          color: index <= stage.index
                              ? Colors.white
                              : Colors.white54,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class NewsScreen extends StatefulWidget {
  const NewsScreen({
    required this.controller,
    required this.platform,
    required this.onChooseRegion,
    this.onRequestLocal,
    this.readingDark = false,
    this.dailyIntro,
    this.researchButton,
    this.categories = CatalogueCategories.baseline,
    this.onHide,
    this.beforeNarration,
    super.key,
  });

  final NewsController controller;
  final PlatformServices platform;
  final VoidCallback onChooseRegion;
  final VoidCallback? onRequestLocal;
  final bool readingDark;
  final DailyIntroBuilder? dailyIntro;
  final ResearchButtonBuilder? researchButton;
  final List<String> categories;
  final ValueChanged<NewsArticle>? onHide;
  final Future<void> Function()? beforeNarration;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  final PageController _categories = PageController();
  final Map<String, PageController> _pages = <String, PageController>{};
  final Map<String, int> _positions = <String, int>{};
  int _activeCategory = 0;
  final Map<int, DemoFeedAd> _ads = {};
  int _passed = 0;

  void _requestAd(int after) {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        _ads.containsKey(after) ||
        after <= _passed ||
        widget.categories[_activeCategory] != 'My Feed') {
      return;
    }
    final ad = DemoFeedAd();
    _ads[after] = ad;
    ad.addListener(() {
      if (mounted && after > _passed) setState(() {});
    });
    unawaited(ad.preload());
  }

  @override
  void didUpdateWidget(NewsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_activeCategory >= widget.categories.length ||
        oldWidget.categories[_activeCategory] !=
            widget.categories[_activeCategory]) {
      _activeCategory = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _categories.hasClients) _categories.jumpToPage(0);
      });
    }
  }

  @override
  void dispose() {
    for (final ad in _ads.values) {
      ad.dispose();
    }
    _categories.dispose();
    for (final PageController pager in _pages.values) {
      pager.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (BuildContext context, Widget? child) => Column(
      children: <Widget>[
        SizedBox(
          height: 46,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: widget.categories.length,
            itemBuilder: (BuildContext context, int index) {
              final String name = widget.categories[index];
              final String label = widget.controller.categoryLabel(name);
              return InkWell(
                onTap: () {
                  if (_activeCategory == index) {
                    if (name == 'Local') widget.onRequestLocal?.call();
                    return;
                  }
                  if ((_activeCategory - index).abs() > 1) {
                    _categories.jumpToPage(index);
                  } else {
                    _categories.animateToPage(
                      index,
                      duration: const Duration(milliseconds: 190),
                      curve: Curves.easeOut,
                    );
                  }
                },
                onLongPress: name == 'Local' ? widget.onChooseRegion : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: index == _activeCategory
                            ? QuickiesColors.active
                            : QuickiesColors.muted,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          height: 2,
          child:
              widget.controller.refreshing &&
                  widget.controller
                      .section(widget.categories[_activeCategory])
                      .isNotEmpty
              ? const LinearProgressIndicator(color: Color(0xFFB80000))
              : null,
        ),
        if (!widget.controller.refreshing &&
            !widget.controller.identifyingRegion &&
            widget.categories[_activeCategory] == 'My Feed' &&
            widget.controller.section('My Feed').isEmpty &&
            widget.dailyIntro != null)
          TextButton(
            onPressed: () => widget.controller.refresh(force: true),
            child: const Text('News unavailable · Try again'),
          ),
        Expanded(
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (event) {
              if (event.depth == 0 && event.metrics.axis == Axis.horizontal) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted ||
                      !_categories.hasClients ||
                      _categories.position.isScrollingNotifier.value) {
                    return;
                  }
                  final name = widget.categories[_activeCategory];
                  widget.controller.select(name);
                  if (name == 'Local') widget.onRequestLocal?.call();
                });
              }
              return false;
            },
            child: PageView.builder(
              controller: _categories,
              onPageChanged: (int page) {
                setState(() => _activeCategory = page);
              },
              itemCount: widget.categories.length,
              itemBuilder: (BuildContext context, int index) =>
                  _feed(context, widget.categories[index], index),
            ),
          ),
        ),
      ],
    ),
  );

  Set<Uri> _upcoming = {};

  void _prefetch(List<StoryCluster> stories, int start) {
    final Set<Uri> next = stories
        .skip(start)
        .take(2)
        .map((story) => story.lead.imageUrl)
        .whereType<Uri>()
        .toSet();
    for (final Uri url in next.difference(_upcoming)) {
      unawaited(CachedArtwork.preload(url));
    }
    _upcoming = next;
  }

  Widget _feed(BuildContext context, String category, int index) {
    final List<StoryCluster> stories = widget.controller.section(category);
    final bool myFeed = category == 'My Feed';
    final bool intro = myFeed && widget.dailyIntro != null;
    final int introCount = intro ? 1 : 0;
    final ready = <int, DemoFeedAd>{};
    final interval = widget.controller.adFrequency;
    if (myFeed && DemoFeedAd.enabled && interval != null) {
      for (int after = interval; after < stories.length; after += interval) {
        final ad = _ads[after];
        if (ad != null && ad.ready && (after > _passed || ad.placed)) {
          ad.placed = true;
          ready[after] = ad;
        } else if (ad == null &&
            after > _passed &&
            after <= _passed + interval &&
            index == _activeCategory) {
          final target = after;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _requestAd(target),
          );
        }
      }
    }
    final slots = feedAdSlots(stories.length, introCount, interval ?? 0, ready);
    int articleIndex(int slot) =>
        slot - introCount - slots.keys.where((key) => key < slot).length;
    final bool waiting =
        widget.controller.refreshing || widget.controller.identifyingRegion;
    if (stories.isEmpty &&
        waiting &&
        category == widget.categories[_activeCategory]) {
      return _FirstNewsProgress(
        stage:
            widget.controller.stage ??
            (widget.controller.identifyingRegion
                ? NewsLoadStage.region
                : NewsLoadStage.sources),
      );
    }
    if (stories.isEmpty && !intro) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              'No articles in this category yet.',
              style: TextStyle(color: Colors.white),
            ),
            TextButton(
              onPressed: () => widget.controller.refresh(force: true),
              child: const Text('Refresh feed'),
            ),
          ],
        ),
      );
    }
    if (TickerMode.valuesOf(context).enabled &&
        category == widget.categories[_activeCategory]) {
      final int position = articleIndex(_positions[category] ?? 0);
      _prefetch(stories, position < 0 ? 0 : position + 1);
    }
    final PageController page = _pages.putIfAbsent(
      category,
      PageController.new,
    );
    return Theme(
      data: quickiesTheme(
        widget.readingDark ? Brightness.dark : Brightness.light,
      ),
      child: PageView.builder(
        key: PageStorageKey<String>('reader:$category'),
        scrollDirection: Axis.vertical,
        controller: page,
        itemCount: stories.length + introCount + slots.length,
        onPageChanged: (int slot) {
          setState(() {
            _positions[category] = slot;
            if (myFeed &&
                !slots.containsKey(slot) &&
                articleIndex(slot) + 1 > _passed) {
              _passed = articleIndex(slot) + 1;
            }
          });
          if (slots.containsKey(slot)) return;
          final int index = articleIndex(slot);
          if (index >= 0 && index < stories.length) {
            unawaited(
              widget.controller.ranking.record(
                stories[index].lead,
                ReaderSignal.view,
              ),
            );
            if (category == widget.categories[_activeCategory]) {
              widget.controller.viewed(category, index);
              _prefetch(stories, index + 1);
            }
          }
        },
        findChildIndexCallback: (Key key) {
          if (key == const ValueKey<String>('daily')) return intro ? 0 : null;
          for (final entry in slots.entries) {
            if (key == ObjectKey(entry.value)) return entry.key;
          }
          final int found = stories.indexWhere(
            (StoryCluster story) => ValueKey<String>(story.id) == key,
          );
          if (found < 0) return null;
          return found +
              introCount +
              slots.keys.where((slot) => articleIndex(slot) <= found).length;
        },
        itemBuilder: (BuildContext context, int slot) {
          if (intro && slot == 0) {
            return KeyedSubtree(
              key: const ValueKey<String>('daily'),
              child: TickerMode(
                enabled:
                    index == _activeCategory &&
                    (_positions[category] ?? 0) == 0,
                child: widget.dailyIntro!(context, () {
                  if (stories.isNotEmpty &&
                      page.hasClients &&
                      !page.position.isScrollingNotifier.value) {
                    page.animateToPage(
                      1,
                      duration: const Duration(milliseconds: 190),
                      curve: Curves.easeOut,
                    );
                  }
                }, _openLocal),
              ),
            );
          }
          if (slots[slot] case final DemoFeedAd ad) {
            return KeyedSubtree(key: ObjectKey(ad), child: ad.buildAd());
          }
          final StoryCluster story = stories[articleIndex(slot)];
          final NewsArticle article = story.lead;
          return StoryReadingCard(
            key: ValueKey<String>(story.id),
            story: story,
            saved: widget.controller.saved.any(
              (NewsArticle item) => item.id == article.id,
            ),
            onBookmark: () =>
                unawaited(widget.controller.toggleBookmark(article)),
            onOriginal: () => _attempt(() async {
              await widget.platform.openLink(article.url);
              await widget.controller.ranking.record(
                article,
                ReaderSignal.original,
              );
            }),
            onShare: () => _attempt(() async {
              await widget.platform.share(
                <String>[
                  article.headline,
                  article.publisher,
                  (shareArticleUri(article) ?? article.url).toString(),
                ].join('\n'),
              );
              await widget.controller.ranking.record(
                article,
                ReaderSignal.share,
              );
            }),
            onNarrate: () => _attempt(() async {
              await widget.beforeNarration?.call();
              await widget.platform.readAloud(
                '${article.headline}. ${article.summary}',
              );
            }),
            onAction: (StoryAction action) => _action(action, story),
            researchButton: widget.researchButton?.call(
              context,
              story,
              _activeCategory == index && (_positions[category] ?? 0) == slot,
            ),
          );
        },
      ),
    );
  }

  void _action(StoryAction action, StoryCluster story) {
    switch (action) {
      case StoryAction.original:
        _attempt(() => widget.platform.openLink(story.lead.url));
      case StoryAction.hide:
        widget.controller.hide(story.lead);
        unawaited(
          widget.controller.ranking.record(story.lead, ReaderSignal.hide),
        );
        widget.onHide?.call(story.lead);
      case StoryAction.coverage:
        showModalBottomSheet<void>(
          context: context,
          builder: (BuildContext context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                ListTile(
                  title: Text(story.lead.headline),
                  subtitle: const Text('Story coverage'),
                ),
                for (final NewsArticle article in <NewsArticle>[
                  story.lead,
                  ...story.related,
                ])
                  ListTile(
                    title: Text(article.publisher),
                    subtitle: Text(article.headline),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () =>
                        _attempt(() => widget.platform.openLink(article.url)),
                  ),
              ],
            ),
          ),
        );
      case StoryAction.report:
        _attempt(
          () => reportArticle(
            context,
            story.lead,
            widget.platform,
            widget.controller.repository.store,
          ),
        );
    }
  }

  void _openLocal(NewsArticle article) {
    final int tab = widget.categories.indexOf('Local');
    if (tab < 0) return;
    final int index = widget.controller
        .section('Local')
        .indexWhere(
          (StoryCluster story) =>
              story.lead.id == article.id ||
              story.related.any((NewsArticle item) => item.id == article.id),
        );
    if (index < 0) return;
    final PageController page = _pages.putIfAbsent(
      'Local',
      () => PageController(initialPage: index),
    );
    _categories.jumpToPage(tab);
    setState(() => _positions['Local'] = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && page.hasClients) page.jumpToPage(index);
    });
  }

  void _attempt(Future<void> Function() operation) {
    unawaited(
      operation().onError<Object>((Object error, StackTrace stack) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not complete that action.')),
          );
        }
      }),
    );
  }
}
