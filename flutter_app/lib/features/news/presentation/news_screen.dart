import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../settings/data/experience_preparation.dart';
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
    this.preparation,
    this.onRetryPreparation,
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
  final ExperiencePreparation? preparation;
  final VoidCallback? onRetryPreparation;

  @override
  NewsScreenState createState() => NewsScreenState();
}

class NewsScreenState extends State<NewsScreen> {
  final _labels = <String, GlobalKey>{};
  void _revealCategory() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final label = _labels[widget.categories[_activeCategory]]?.currentContext;
      if (label != null) {
        Scrollable.ensureVisible(
          label,
          alignment: .5,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  final PageController _categories = PageController();
  final Map<String, PageController> _pages = <String, PageController>{};
  final Map<String, int> _positions = <String, int>{};
  int _activeCategory = 0;
  final _ads = <String, Map<int, DemoFeedAd>>{};
  final _passed = <String, int>{};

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

  void _requestAd(String category, int after) {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        widget.categories[_activeCategory] != category ||
        after < (_passed[category] ?? 0)) {
      return;
    }
    final ads = _ads.putIfAbsent(category, () => {});
    if (ads.containsKey(after)) return;
    final colors = quickiesTheme(
      widget.readingDark ? Brightness.dark : Brightness.light,
    ).colorScheme;
    final ad = DemoFeedAd.take(colors, widget.controller.useAlternateAndroidAd);
    ads[after] = ad;
    ad.addListener(() {
      if (mounted && after >= (_passed[category] ?? 0) &&
          widget.categories[_activeCategory] == category) {
        setState(() {});
      }
    });
    if (ad.ready) setState(() {});
    unawaited(ad.preload());
  }

  void _clearAds() {
    for (final category in _ads.values) {
      for (final ad in category.values) {
        ad.dispose();
      }
    }
    _ads.clear();
    _passed.clear();
  }

  @override
  void didUpdateWidget(NewsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionRevision == widget.selectionRevision &&
        _activeCategory < oldWidget.categories.length) {
      final current = oldWidget.categories[_activeCategory];
      final next = widget.categories.indexOf(current);
      if (next >= 0 && next != _activeCategory) {
        _activeCategory = next;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _categories.hasClients && _activeCategory == next) {
            _categories.jumpToPage(next);
            _revealCategory();
          }
        });
        return;
      }
    }
    if (oldWidget.selectionRevision != widget.selectionRevision ||
        _activeCategory >= widget.categories.length ||
        oldWidget.categories[_activeCategory] !=
            widget.categories[_activeCategory]) {
      _activeCategory = 0;
      _revealCategory();
      _clearAds();
      _positions.clear();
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
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: List.generate(widget.categories.length, (int index) {
                final String name = widget.categories[index];
                final String label = widget.controller.categoryLabel(name);
                return InkWell(
                  key: _labels.putIfAbsent(name, () => GlobalKey()),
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
              }),
            ),
          ),
        ),
        if (widget.categories[_activeCategory] == 'My Feed' &&
            !widget.controller.refreshing &&
            widget.dailyIntro != null &&
            widget.controller.section('My Feed').isEmpty)
          _status('My Feed'),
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
                if (page >= widget.categories.length) return;
                setState(() => _activeCategory = page);
                _revealCategory();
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
        .take(3)
        .map((story) => story.lead.imageUrl)
        .whereType<Uri>()
        .toSet();
    for (final Uri url in next.difference(_upcoming)) {
      unawaited(widget.controller.repository.images.warm(url));
    }
    _upcoming = next;
  }

  Widget _status(String tab) {
    final controller = widget.controller;
    if (controller.selection.scoped && controller.selection.categories.length == 1) {
      return const Text('Choose News Sources and interests in Settings.');
    }
    if (controller.canRetry(tab) && widget.preparation == null &&
        (controller.report?.failures ?? 0) > 0 && controller.section(tab).isEmpty) {
      return _retry();
    }
    if (!controller.refreshing || !controller.selection.scoped) {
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
              color: Color(0xffa71313),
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
    final preparation = widget.preparation;
    final bool pending = preparation != null && category == 'My Feed' &&
        !preparation.ready;
    final bool myFeed = category == 'My Feed';
    final bool intro = myFeed && widget.dailyIntro != null;
    final int introCount = intro ? 1 : 0;
    final ready = <int, DemoFeedAd>{};
    final interval = widget.controller.adFrequency;
    final passed = _passed[category] ?? 0;
    if (DemoFeedAd.enabled && interval != null) {
      final ads = _ads[category] ?? const <int, DemoFeedAd>{};
      for (final entry in ads.entries) {
        final ad = entry.value;
        if (entry.key < stories.length &&
            entry.key % interval == 0 &&
            ad.ready &&
            (entry.key >= passed || ad.placed)) {
          ad.placed = true;
          ready[entry.key] = ad;
        }
      }
      final next = (passed == 0 ? 1 : ((passed - 1) ~/ interval + 1)) * interval;
      if (next < stories.length &&
          !ads.containsKey(next) &&
          index == _activeCategory) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _requestAd(category, next),
        );
      }
    }
    final slots = feedAdSlots(stories.length, introCount, interval ?? 0, ready);
    int articleIndex(int slot) =>
        slot - introCount - slots.keys.where((key) => key < slot).length;
    if (stories.isEmpty && !intro && !pending) {
      return Center(child: _status(category));
    }
    final end = stories.length + introCount + slots.length;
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
        key: PageStorageKey<String>(
          widget.selectionRevision == 0
              ? 'reader:$category'
              : 'reader:${widget.selectionRevision}:$category',
        ),
        scrollDirection: Axis.vertical,
        controller: page,
        itemCount: end + (pending ? 1 : 0),
        onPageChanged: (int slot) {
          setState(() {
            _positions[category] = slot;
            if (slot < end && !slots.containsKey(slot) &&
                articleIndex(slot) + 1 > (_passed[category] ?? 0)) {
              _passed[category] = articleIndex(slot) + 1;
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
                child: Theme(
                  data: quickiesTheme(Brightness.dark),
                  child: Builder(builder: (context) => widget.dailyIntro!(context, () {
                  if (stories.isNotEmpty &&
                      page.hasClients &&
                      !page.position.isScrollingNotifier.value) {
                    page.animateToPage(
                      1,
                      duration: const Duration(milliseconds: 190),
                      curve: Curves.easeOut,
                    );
                  }
                }, _openLocal)),
                ),
              ),
            );
          }
          if (slots[slot] case final DemoFeedAd ad) {
            return KeyedSubtree(key: ObjectKey(ad), child: ad.buildAd(context));
          }
          if (slot == end) {
            return ListenableBuilder(
              listenable: preparation!,
              builder: (context, _) => _newsProgressCard(context, preparation),
            );
          }
          final StoryCluster story = stories[articleIndex(slot)];
          final NewsArticle article = story.lead;
          final provider = widget.controller.repository.images.provider(article.imageUrl);
          if (provider == null) return _newsProgressCard(context, preparation);
          return KeyedSubtree(
            key: ValueKey<String>(story.id),
            child: Image(
              key: ObjectKey(article),
              image: provider,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) unawaited(widget.controller.repairImage(article));
                });
                return _newsProgressCard(context, preparation);
              },
              frameBuilder: (context, image, frame, synchronous) {
                if (frame == null && !synchronous) return _newsProgressCard(context, preparation);
                return StoryReadingCard(
                  heroImage: image,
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
        },
      ),
    );
  }

  Widget _newsProgressCard(BuildContext context, ExperiencePreparation? progress) {
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    final failed = progress?.failed == true;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(color: color.onSurface) ??
        TextStyle(color: color.onSurface);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: color.surface,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (progress != null && !failed && !progress.ready &&
                    !MediaQuery.disableAnimationsOf(context))
                  SizedBox.square(
                    dimension: 32,
                    child: CircularProgressIndicator(color: color.primary, strokeWidth: 2),
                  )
                else
                  Icon(Icons.article_outlined, color: color.primary, size: 32),
                const SizedBox(height: 14),
                Text(failed ? 'Feed update interrupted' : 'More stories are on the way', style: theme.textTheme.titleLarge?.copyWith(color: color.onSurface), textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  failed ? 'Your ready stories are still available.' : 'We’re preparing more articles for your feed.',
                  style: bodyStyle,
                  textAlign: TextAlign.center,
                ),
                if (failed && widget.onRetryPreparation != null)
                  TextButton(onPressed: widget.onRetryPreparation, child: const Text('Retry feed update')),
                if (progress != null && !failed) ...[
                  const SizedBox(height: 18),
                  LinearProgressIndicator(value: progress.fraction),
                  const SizedBox(height: 8),
                  Text('${(progress.fraction * 100).floor()}% synchronized', style: bodyStyle),
                ],
              ],
            ),
          ),
        ),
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
