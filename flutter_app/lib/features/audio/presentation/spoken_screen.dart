import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../data/quickies_audio_handler.dart';
import '../data/spoken_directory.dart';
import '../domain/audio_filter_options.dart';
import '../domain/audio_normalization.dart';
import '../domain/spoken_show.dart';
import 'audio_filter_menu.dart';
import 'player_panel.dart';

class SpokenScreen extends StatefulWidget {
  const SpokenScreen({
    required this.briefings,
    required this.directory,
    required this.player,
    required this.favoriteList,
    required this.filters,
    this.country = '',
    this.newsCountry = '', this.cities = const [], this.province,
    super.key,
  });

  final String country;
  final String newsCountry;
  final List<String> cities;
  final String? province;
  final bool briefings;
  final SpokenDirectory directory;
  final QuickiesAudioHandler player;
  final Widget favoriteList;
  final AudioFilterOptions filters;

  @override
  State<SpokenScreen> createState() => _SpokenScreenState();
}

class _SpokenScreenState extends State<SpokenScreen> {
  final _queryController = TextEditingController();
  Timer? _debounce;
  Completer<void>? _searchCancel;
  bool _broadened = false;
  String _query = '';
  int _searchVisit = -1;
  bool get _searching => _query.trim().isNotEmpty && _searchVisit == widget.player.visibility.visit;
  String _category = '';
  String _language = '';
  bool _favoritesOnly = false;
  bool _loading = true;
  bool _preparingQueue = false;
  List<SpokenShow> _shows = <SpokenShow>[];
  List<SpokenShow> _favorites = <SpokenShow>[];
  int _revision = 0;
  int _page = 0;
  int _visibleCount = 10;
  final ScrollController _scroll = ScrollController();
  bool _inFlight = false;
  bool _visible = true;
  int? _queued;
  bool _hasMore = false;

  Future<void> _reloadFavorites() async {
    final rows = await widget.directory.favorites();
    if (mounted) setState(() => _favorites = rows);
  }

  @override
  void initState() {
    super.initState();
    widget.player.favoritesChanged.addListener(_reloadFavorites);
  }

  bool _opened = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasVisible = _visible;
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible && (!_opened || (!wasVisible && _shows.isEmpty && !_inFlight && _query.isEmpty))) {
      _opened = true;
      unawaited(_load(++_revision));
    }
  }

  @override
  void dispose() {
    widget.player.favoritesChanged.removeListener(_reloadFavorites);
    _debounce?.cancel();
    _searchCancel?.complete();
    _searchCancel = null;
    _scroll.dispose();
    _queryController.dispose();
    super.dispose();
  }

  void _schedule({bool immediate = false}) {
    final int revision = ++_revision;
    _debounce?.cancel();
    _searchCancel?.complete();
    _searchCancel = Completer<void>();
    void run() {
      if (!mounted || revision != _revision) return;
      _resetPage();
      _broadened = false;
      unawaited(_load(revision));
    }
    if (immediate || _query.isEmpty) {
      run();
    } else {
      _debounce = Timer(const Duration(milliseconds: 280), run);
    }
  }

  Future<void> _load(int revision, {bool append = false}) async {
    if (!mounted || revision != _revision) return;
    if (_inFlight) {
      if (!append) _queued = revision;
      return;
    }
    tech.event(_query.isEmpty ? (widget.briefings ? Op.briefs : Op.podcasts) : Op.audioSearch);
    _inFlight = true;
    setState(() => _loading = true);
    final int page = append ? _page + 1 : 0;
    try {
      final saved = widget.directory.favorites();
      final SpokenPage result = await widget.directory.searchPage(
        _query,
        briefings: widget.briefings,
        country: widget.briefings && _query.trim().isEmpty
            ? widget.country
            : '',
        category: _category,
        language: _language,
        page: page,
        shouldFetchRemote: () =>
            mounted && _visible && revision == _revision,
        cancellation: _searchCancel?.future,
      );
      final favorites = await saved;
      if (!mounted || _revision != revision) return;
      setState(() {
        if (append) {
          final Map<String, SpokenShow> merged = <String, SpokenShow>{
            for (final SpokenShow s in _shows) s.id: s,
            for (final SpokenShow s in result.shows) s.id: s,
          };
          _shows = merged.values.toList();
        } else {
          _shows = result.shows;
        }
        _hasMore = result.hasMore;
        _broadened = result.broadened;
        _page = page;
        _favorites = favorites;
      });
    } on Object catch (error, stack) {
      tech.event(widget.briefings ? Op.briefs : Op.podcasts, error: error, stack: stack);
      // Retain local results if a directory query fails.
    } finally {
      _inFlight = false;
      final int? queued = _queued;
      _queued = null;
      if (mounted && _revision == revision) setState(() => _loading = false);
      if (queued != null && queued == _revision && mounted) {
        unawaited(_load(queued));
      }
    }
  }

  void _resetPage() {
    _page = 0;
    _visibleCount = 10;
    _hasMore = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _showMore() {
    if (!_visible) return;
    final int count = _shows.length;
    if (_loading || _inFlight || (!_hasMore && count <= _visibleCount)) return;
    setState(
      () => _visibleCount =
          ((_visibleCount < count ? _visibleCount : count) ~/ 10 + 1) * 10,
    );
    if (_hasMore && count < _visibleCount) {
      unawaited(_load(_revision, append: true));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.player.visibility,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final filtered = _shows.where((show) =>
        _searching || !widget.player.visibility.hidden.contains(show.id)).toList();
    final available = filtered.isEmpty ? _shows : filtered;
    final List<SpokenShow> visible = _favoritesOnly
        ? _favorites
        : available.take(_visibleCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _queryController,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _schedule(immediate: true),
            maxLines: 1,
            onChanged: (String value) {
              _searchVisit = widget.player.visibility.visit;
              _query = value;
              _schedule();
            },
            decoration: InputDecoration(
              hintText: widget.briefings
                  ? 'Search news briefings'
                  : 'Search podcasts, topics or hosts',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _queryController,
                builder: (_, value, _) => value.text.isEmpty ? const SizedBox.shrink()
                  : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close),
                    onPressed: () {
                      _queryController.clear();
                      _query = '';
                      _schedule(immediate: true);
                    }),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF343434)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (!widget.briefings) SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: <Widget>[
              if (!widget.briefings) _heartChip(
                _favoritesOnly,
                () => setState(() => _favoritesOnly = !_favoritesOnly),
              ),
                for (final String label in <String>[
                  '',
                  'News',
                  'Comedy',
                  'Culture',
                  'Business',
                  'Sports',
                  'Education',
                  'Technology',
                  'True Crime',
                  'Health',
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _filterChip(
                      label: label.isEmpty ? 'All' : label,
                      selected: !_favoritesOnly && _category == label,
                      onTap: () {
                        setState(() {
                          _favoritesOnly = false;
                          _category = label;
                        });
                        _schedule(immediate: true);
                      },
                    ),
                  ),
            ],
          ),
        ),
        if (widget.briefings) ...<Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                _heartChip(_favoritesOnly, () => setState(() => _favoritesOnly = !_favoritesOnly)),
                const SizedBox(width: 6),
                for (final (int idx, String label)
                    in newsBriefCategories.indexed)
                  Padding(
                    padding: EdgeInsets.only(left: idx == 0 ? 0 : 6),
                    child: _filterChip(
                      label: label.isEmpty ? 'All' : label,
                      selected: !_favoritesOnly && _category == label,
                      onTap: () {
                        setState(() {
                          _favoritesOnly = false;
                          _category = label;
                        });
                        _schedule(immediate: true);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(
            runSpacing: 6,
            children: <Widget>[
              AudioFilterMenu(
                selected: _language,
                onChanged: (String value) {
                  setState(() => _language = value);
                  _schedule(immediate: true);
                },
              ),
              if (widget.briefings)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: QuickiesColors.red,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _preparingQueue ? null : _recommended,
                    child: const Text(
                      'Play Latest News',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (_broadened && !_favoritesOnly && _query.trim().isNotEmpty && visible.isNotEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 3, 14, 4),
            child: Text('Related results', style: TextStyle(color: QuickiesColors.muted)),
          ),
        if (_loading)
          const LinearProgressIndicator(
            minHeight: 2,
            color: QuickiesColors.red,
          ),
        Expanded(
          child: _favoritesOnly
              ? widget.favoriteList
              : visible.isEmpty && !_loading
              ? Center(child: Text(_query.isEmpty?'Choose Audio Sources in Settings.':'No matching shows'))
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount:
                      visible.length +
                      (_hasMore || available.length > _visibleCount ? 1 : 0),
                  itemBuilder: (BuildContext context, int index) {
                    if (index >= visible.length) {
                      return TextButton(
                        onPressed: _loading ? null : _showMore,
                        child: const Text('Show More'),
                      );
                    }
                    final SpokenShow show = visible[index];
                    final bool isFav = _favorites.any(
                      (SpokenShow item) => item.id == show.id,
                    );
                    return _SpokenShowRow(
                      key: ValueKey<String>(show.id),
                      player: widget.player,
                      show: show,
                      briefings: widget.briefings,
                      favorited: isFav,
                      directory: widget.directory,
                      filters: widget.filters,
                      onTap: () => widget.briefings
                          ? _latest(visible.skip(index).take(3).toList())
                          : _episodes(show),
                      onFavorite: () async {
                        await widget.directory.toggleFavorite(show);
                        final List<SpokenShow> updated = await widget.directory
                            .favorites();
                        if (mounted) setState(() => _favorites = updated);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _heartChip(bool selected, VoidCallback onTap) => Material(
    color: selected ? const Color(0xFF1F1213) : const Color(0xFF101012),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(
        color: selected ? QuickiesColors.red : const Color(0xFF343434),
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 34,
        child: Icon(
          selected ? Icons.favorite : Icons.favorite_border,
          size: 18,
          color: selected ? QuickiesColors.red : Colors.white,
        ),
      ),
    ),
  );

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? const Color(0xFF242426) : const Color(0xFF101012),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(
        color: selected ? const Color(0xFF55555A) : const Color(0xFF343434),
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: selected ? Colors.white : QuickiesColors.muted,
          ),
        ),
      ),
    ),
  );

  Future<void> _episodes(SpokenShow show) =>
      openPodcastEpisodes(context, show, widget.directory, widget.player, searchVisit: _searching ? _searchVisit : -1);

  Future<void> _recommended() async {
    setState(() => _preparingQueue = true);
    try {
      final Locale locale = View.of(context).platformDispatcher.locale;
      await _play(
        awaiting: widget.directory.latestForLocale(
          places: widget.cities, province: widget.province,
          country: widget.newsCountry.isNotEmpty ? widget.newsCountry : widget.country.isEmpty
              ? locale.countryCode ?? ''
              : widget.country,
          language: _language.isNotEmpty ? _language : locale.languageCode,
        ),
      );
    } finally {
      if (mounted) setState(() => _preparingQueue = false);
    }
  }

  Future<void> _latest(List<SpokenShow> shows) =>
      _play(awaiting: widget.directory.latest(shows), singleBrief: true);

  Future<void> _play({required Future<List<AudioItem>> awaiting, bool singleBrief = false}) async {
    final List<AudioItem> tracks = await awaiting;
    if (!mounted) return;
    if (tracks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No recent briefings available')),
      );
    } else {
      await widget.player.open(tracks, singleBrief: singleBrief);
    }
  }
}

class _SpokenShowRow extends StatelessWidget {
  final QuickiesAudioHandler player;

  const _SpokenShowRow({
    required this.player,
    required this.show,
    required this.briefings,
    required this.favorited,
    required this.directory,
    required this.filters,
    required this.onTap,
    required this.onFavorite,
    super.key,
  });

  final SpokenShow show;
  final bool briefings;
  final bool favorited;
  final SpokenDirectory directory;
  final AudioFilterOptions filters;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final SpokenFeed? feed = directory.cachedFeed(show);
    final SpokenShow display = feed?.show ?? directory.enriched(show);
    final SpokenEpisode? latest = briefings ? feed?.episodes.firstOrNull : null;
    final String countryName = display.country.isEmpty
        ? ''
        : filters.countryLabel(display.country);
    final String langCode = display.language.split('-').first.toLowerCase();
    final String langName = langCode.isEmpty
        ? ''
        : filters.languageLabel(langCode);
    final String dateText = latest?.published == null
        ? ''
        : _shortDate(latest!.published!);
    final String meta = <String>[
      if (display.publisher != display.title) display.publisher,
      display.category,
      countryName,
      langName,
      dateText,
    ].where((String s) => s.isNotEmpty).toSet().join(' | ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        InkWell(
          onTap: () {
            final state = player.transport.value;
            if (briefings && state.current?.sourceId == display.id) {
              if (state.playing) {
                player.pause();
              } else {
                player.play();
              }
            } else {
              onTap();
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: <Widget>[
                if (briefings)
                  ValueListenableBuilder<AudioSnapshot>(
                    valueListenable: player.transport,
                    builder: (_, state, _) {
                      final active = state.current?.sourceId == display.id && state.playing;
                      return Icon(active ? Icons.pause : Icons.play_arrow,
                          semanticLabel: active ? 'Pause' : 'Play', size: 24,
                          color: active ? QuickiesColors.red : Colors.white);
                    },
                  )
                else
                  const Icon(Icons.chevron_right, size: 24, color: Colors.white),
                const SizedBox(width: 8),
                SizedBox.square(
                  dimension: 38,
                  child: CachedArtwork(
                    radio:true, initialsLabel: display.title,
                    url: display.artwork,
                    alternateArtwork: display.alternateArtwork,
                    sourceId: display.id,
                    feed: display.feed,
                    logo: true,
                    fallback: Icon(
                      briefings
                          ? Icons.headphones_outlined
                          : Icons.podcasts_outlined,
                      size: 20,
                      color: QuickiesColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        display.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                      ValueListenableBuilder<AudioSnapshot>(
                        valueListenable: player.transport,
                        builder: (_, state, _) {
                          final failed = briefings && state.unavailable.contains(show.id);
                          return Text(failed ? streamRetry : meta,
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12,
                              color: failed ? const Color(0xffff8080) : QuickiesColors.muted),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: favorited ? 'Remove favorite' : 'Favorite',
                  color: favorited ? QuickiesColors.red : Colors.white,
                  icon: Icon(
                    favorited ? Icons.favorite : Icons.favorite_border,
                    size: 21,
                  ),
                  onPressed: onFavorite,
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: Color(0xFF222226)),
      ],
    );
  }
}

Future<void> openPodcastEpisodes(
  BuildContext context,
  SpokenShow show,
  SpokenDirectory directory,
  QuickiesAudioHandler player, {
  int searchVisit = -1,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) =>
        _EpisodeScreen(show: show, directory: directory, player: player, searchVisit: searchVisit),
  ),
);

class _EpisodeScreen extends StatefulWidget {
  final int searchVisit;
  const _EpisodeScreen({
    required this.searchVisit,
    required this.show,
    required this.directory,
    required this.player,
  });

  final SpokenShow show;
  final SpokenDirectory directory;
  final QuickiesAudioHandler player;

  @override
  State<_EpisodeScreen> createState() => _EpisodeScreenState();
}

class _EpisodeScreenState extends State<_EpisodeScreen> {
  late Future<SpokenFeed> _feed = widget.directory.episodeFeed(widget.show);
  int _limit = 30;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.player.visibility,
    builder: (context, _) => _episodesPage(context),
  );

  Widget _episodesPage(BuildContext context) => Scaffold(
    backgroundColor: QuickiesColors.chrome,
    appBar: AppBar(
      backgroundColor: QuickiesColors.chrome,
      title: Text(
        widget.show.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: QuickiesMiniPlayer(player: widget.player),
    ),
    body: FutureBuilder<SpokenFeed>(
      future: _feed,
      builder: (BuildContext context, AsyncSnapshot<SpokenFeed> state) {
        if (state.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: QuickiesColors.red),
          );
        }
        final SpokenFeed feed =
            state.data ?? SpokenFeed(widget.show, const <SpokenEpisode>[]);
        final visibility = widget.player.visibility;
        final episodes = feed.episodes.where((episode) =>
            widget.searchVisit == visibility.visit ||
            !visibility.hidden.contains(episode.item.id)).toList();
        if (episodes.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'Episodes are unavailable',
                  style: TextStyle(color: QuickiesColors.muted),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => setState(
                    () => _feed = widget.directory.episodeFeed(widget.show),
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        final List<AudioItem> queue = episodes
            .map((SpokenEpisode e) => e.item)
            .toList();
        final List<SpokenEpisode> visible = episodes.take(_limit).toList();
        final bool hasMore = episodes.length > _limit;
        return ValueListenableBuilder<AudioSnapshot>(
          valueListenable: widget.player.transport,
          builder: (BuildContext context, AudioSnapshot playback, Widget? _) =>
              ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: 1 + visible.length + (hasMore ? 1 : 0),
                itemBuilder: (BuildContext context, int index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: <Widget>[
                          SizedBox.square(
                            dimension: 58,
                            child: CachedArtwork(
                              initialsLabel: feed.show.title,
                              url: feed.show.artwork,
                              alternateArtwork: feed.show.alternateArtwork,
                              sourceId: feed.show.id,
                              feed: feed.show.feed,
                              logo: true,
                              fallback: const Icon(
                                Icons.podcasts_outlined,
                                size: 28,
                                color: QuickiesColors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  feed.show.title,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                                if (feed.show.publisher.isNotEmpty)
                                  Text(
                                    feed.show.publisher,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: QuickiesColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  final int epIndex = index - 1;
                  if (epIndex >= visible.length) {
                    return TextButton(
                      onPressed: () => setState(() => _limit += 30),
                      child: const Text('More episodes'),
                    );
                  }
                  final SpokenEpisode episode = visible[epIndex];
                  final bool isCurrent =
                      playback.current?.id == episode.item.id;
                  final bool isPlaying = isCurrent && playback.playing;
                  final bool isBuffering = isCurrent && playback.loading;
                  final String meta = <String>[
                    if (episode.published != null)
                      _shortDate(episode.published!),
                    if (episode.item.duration != null &&
                        episode.item.duration!.inSeconds > 0)
                      _durationText(episode.item.duration!),
                  ].join(' | ');
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: isBuffering
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                isPlaying ? Icons.pause : Icons.play_arrow,
                                color: isCurrent
                                    ? QuickiesColors.red
                                    : Colors.white,
                              ),
                        title: Text(
                          episode.item.title,
                          style: const TextStyle(
                            fontSize: 14,
                            color: Colors.white,
                          ),
                        ),
                        subtitle: playback.unavailable.contains(episode.item.id)
                            ? const Text(streamRetry, style: TextStyle(color: Color(0xffff8080)))
                            : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (meta.isNotEmpty)
                              Text(
                                meta,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: QuickiesColors.muted,
                                ),
                              ),
                            if (episode.summary.isNotEmpty)
                              Text(
                                episode.summary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: QuickiesColors.muted,
                                ),
                              ),
                          ],
                        ),
                        onTap: () {
                          if (isCurrent) {
                            isPlaying
                                ? widget.player.pause()
                                : widget.player.play();
                          } else {
                            widget.player.open(queue, index: epIndex);
                          }
                        },
                      ),
                      const Divider(height: 1, color: Color(0xFF222226)),
                    ],
                  );
                },
              ),
        );
      },
    ),
  );
}

String _shortDate(DateTime date) {
  const List<String> months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

String _durationText(Duration duration) =>
    '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
