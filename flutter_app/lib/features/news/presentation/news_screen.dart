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
import 'news_controller.dart';
import '../data/news_repository.dart';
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

class NewsScreen extends StatefulWidget {
  const NewsScreen({
    required this.controller,
    required this.platform,
    required this.onChooseRegion,
    this.onRequestLocal,
    this.readingDark = false,
    this.selectionRevision = 0,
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
  final int selectionRevision;
  final DailyIntroBuilder? dailyIntro;
  final ResearchButtonBuilder? researchButton;
  final List<String> categories;
  final ValueChanged<NewsArticle>? onHide;
  final Future<void> Function()? beforeNarration;

  @override
  NewsScreenState createState() => NewsScreenState();
}

class NewsScreenState extends State<NewsScreen> {
  final PageController _categories = PageController();
  final Map<String, PageController> _pages = <String, PageController>{};
  final Map<String, int> _positions = <String, int>{};
  int _activeCategory = 0;
  final _ads = <String, Map<int, DemoFeedAd>>{};
  final _passed = <String, int>{};
  void _clearAds() {
    for (final ad in _ads.values.expand((ads) => ads.values)) {
      ad.dispose();
    }
    _ads.clear();
    _passed.clear();
  }

  ({String category, String id})? _lastStory;
  ({String category, String? id})? _homeDestination;

  void openHome(bool reselected) {
    final last = _lastStory;
    final String category;
    final String? id;
    if (reselected) {
      category = 'My Feed';
      id = null;
    } else {
      if (last == null ||
          !widget.categories.contains(last.category) ||
          !widget.controller
              .section(last.category)
              .any((story) => story.id == last.id)) {
        return;
      }
      category = last.category;
      id = last.id;
    }
    final tab = widget.categories.indexOf(category);
    if (tab < 0 || !_categories.hasClients) return;

    setState(() {
      _homeDestination = (category: category, id: id);
    });
    if (_activeCategory != tab ||
        _categories.position.isScrollingNotifier.value) {
      _categories.jumpToPage(tab);
    }
  }

  void _requestAd(String category, int after, ColorScheme colors) {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        widget.controller.adFrequency == null ||
        widget.categories[_activeCategory] != category ||
        after < (_passed[category] ?? 0)) {
      return;
    }
    final ads = _ads.putIfAbsent(category, () => {});
    if (ads.containsKey(after)) return;
    final ad = DemoFeedAd(colors: colors);
    ads[after] = ad;
    ad.addListener(() {
      if (mounted && after >= (_passed[category] ?? 0)) setState(() {});
    });
    unawaited(ad.preload());
  }

  @override
  void didUpdateWidget(NewsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionRevision != widget.selectionRevision ||
        _activeCategory >= widget.categories.length ||
        oldWidget.categories[_activeCategory] !=
            widget.categories[_activeCategory]) {
      _activeCategory = 0;
      _positions.clear();
      _clearAds();
      _lastStory = null;
      _homeDestination = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_categories.hasClients) _categories.jumpToPage(0);
        for (final page in _pages.values) {
          if (page.hasClients) page.jumpToPage(0);
        }
        widget.controller.select('My Feed');
      });
    }
  }

  @override
  void dispose() {
    _clearAds();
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
        if (widget.categories[_activeCategory] == 'My Feed' &&
            widget.dailyIntro != null &&
            widget.controller.section('My Feed').isEmpty)
          _status('My Feed'),
        Expanded(
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (event) {
              if (event.metrics.axis == Axis.vertical &&
                  event.depth == 1 &&
                  _ads.values.any(
                    (ads) => ads.values.any((ad) => ad.ready && !ad.placed),
                  )) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }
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

  Widget _status(String tab) {
    final controller = widget.controller;
    if (widget.categories.length == 1) {
      return const Text('Choose interests in Settings to see news.');
    }
    if (controller.canRetry(tab)) return _retry();
    if (!controller.refreshing) {
      return const SizedBox.shrink();
    }
    final text = switch (controller.stage) {
      NewsLoadStage.preparing => 'Checking article images',
      NewsLoadStage.articles => 'Retrieving news',
      _ => 'Connecting to sources',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xffb80000),
            ),
          ),
          const SizedBox(width: 10),
          Text(text, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _retry() => TextButton(
    onPressed: () => widget.controller.refresh(force: true),
    child: const Text('Try again'),
  );

  Widget _feed(BuildContext context, String category, int index) {
    final List<StoryCluster> stories = widget.controller.section(category);
    final bool myFeed = category == 'My Feed';
    final bool intro = myFeed && widget.dailyIntro != null;
    final int introCount = intro ? 1 : 0;
    final ready = <int, DemoFeedAd>{};
    final interval = widget.controller.adFrequency;
    final passed = _passed[category] ?? 0;
    final pager = _pages[category];
    final moving =
        pager != null &&
        pager.hasClients &&
        pager.position.isScrollingNotifier.value;
    if (DemoFeedAd.enabled && interval != null && stories.isNotEmpty) {
      for (final entry
          in _ads[category]?.entries ?? const <MapEntry<int, DemoFeedAd>>[]) {
        final ad = entry.value;
        if (ad.ready && (ad.placed || (!moving && entry.key >= passed))) {
          ad.placed = true;
          ready[entry.key] = ad;
        }
      }
      if (index == _activeCategory) {
        final next = (passed ~/ interval + 1) * interval;
        if (_ads[category]?[next] == null &&
            next <= stories.length + interval - 1) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _requestAd(category, next, quickiesTheme(widget.readingDark ? Brightness.dark : Brightness.light).colorScheme),
          );
        }
      }
    }
    final slots = feedAdSlots(stories.length, introCount, interval ?? 0, ready);
    int articleIndex(int slot) =>
        slot - introCount - slots.keys.where((key) => key < slot).length;
    if (stories.isEmpty && !intro) {
      return Center(child: _status(category));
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
    int? storySlot(String id) {
      final index = stories.indexWhere((story) => story.id == id);
      if (index < 0) return null;
      return index +
          introCount +
          slots.keys.where((slot) => articleIndex(slot) <= index).length;
    }

    void rememberStory(int slot) {
      final index = articleIndex(slot);
      if (slots.containsKey(slot) || index < 0 || index >= stories.length) {
        return;
      }
      _lastStory = (category: category, id: stories[index].id);
    }

    if (index == _activeCategory && TickerMode.valuesOf(context).enabled) {
      final destination = _homeDestination;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !page.hasClients ||
            widget.categories[_activeCategory] != category ||
            !TickerMode.valuesOf(context).enabled) {
          return;
        }
        if (destination != null &&
            destination == _homeDestination &&
            destination.category == category) {
          final id = destination.id;
          final slot = id == null ? 0 : storySlot(id) ?? 0;
          _homeDestination = null;
          page.jumpToPage(slot);
          rememberStory(slot);
        } else if (_homeDestination == null) {
          rememberStory(page.page?.round() ?? 0);
        }
      });
    }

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
            if (!slots.containsKey(slot) && articleIndex(slot) + 1 > passed) {
              final count = articleIndex(slot) + 1;
              _passed[category] = count;
              _ads[category]?.removeWhere((after, ad) {
                if (after >= count || ad.placed) return false;
                ad.dispose();
                return true;
              });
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
            if (_homeDestination == null &&
                TickerMode.valuesOf(context).enabled &&
                category == widget.categories[_activeCategory]) {
              rememberStory(slot);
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
          return key is ValueKey<String> ? storySlot(key.value) : null;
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
