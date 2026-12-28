import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../domain/audio_filter_options.dart';
import '../domain/radio_station.dart';
import 'audio_filter_menu.dart';

sealed class _RadioRow {}

class _RadioHeader extends _RadioRow {
  _RadioHeader(this.title);
  final String title;
}

class _RadioStationRow extends _RadioRow {
  _RadioStationRow(this.station);
  final RadioStation station;
}

class _RadioMoreRow extends _RadioRow {}

class RadioScreen extends StatefulWidget {
  const RadioScreen({
    required this.directory,
    required this.player,
    required this.favoriteList,
    required this.filters,
    this.country = '',
    super.key,
  });

  final String country;
  final RadioDirectory directory;
  final QuickiesAudioHandler player;
  final Widget favoriteList;
  final AudioFilterOptions filters;

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  final _queryController=TextEditingController();
  Timer? _debounce;
  Completer<void>? _searchCancel;
  bool _broadened = false;
  int _generation = 0;
  bool _refreshing = false;
  bool _more = false;
  bool _favorites = false;
  int _page = 0;
  int _visibleCount = 10;
  final ScrollController _scroll = ScrollController();
  bool _inFlight = false;
  bool _visible = true;
  int? _queued;
  String _query = '';
  int _searchVisit = -1;
  bool get _searching => _query.trim().isNotEmpty && _searchVisit == widget.player.visibility.visit;
  String _category = '';
  String _language = '';
  List<RadioStation> _stations = <RadioStation>[];
  List<RadioStation> _saved = <RadioStation>[];
  List<RadioStation> _recent = <RadioStation>[];

  Future<void> _reloadFavorites() => _readLocal();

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
    if (_visible && (!_opened || (!wasVisible && _stations.isEmpty && !_inFlight && _query.isEmpty))) {
      _opened = true;
      unawaited(_initLoad());
    }
  }

  @override
  void dispose() {
    widget.player.favoritesChanged.removeListener(_reloadFavorites);
    _queryController.dispose();
    _debounce?.cancel();
    _searchCancel?.complete();
    _searchCancel = null;
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _initLoad() async {
    unawaited(_readLocal());
    await _load(++_generation);
  }

  Future<void> _readLocal() async {
    final List<RadioStation> saved = await widget.directory.local(
      Buckets.stations,
    );
    final List<RadioStation> recent = await widget.directory.local(
      Buckets.recentStations,
    );
    if (mounted) {
      setState(() {
        _saved = saved;
        _recent = recent.take(8).toList();
      });
    }
  }

  void _schedule({bool immediate = false}) {
    _debounce?.cancel();
    final int generation = ++_generation;
    _searchCancel?.complete();
    _searchCancel = Completer<void>();
    void search(){
      if(!mounted || generation!=_generation)return;
      _resetPage();
      _broadened=false;
      unawaited(_load(generation));
    }
    if (immediate) {
      search();
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 280),
        search,
      );
    }
  }

  RadioFilter get _filter => RadioFilter(
    country: _query.trim().isEmpty ? widget.country : '',
    query: _query,
    category: _category,
    language: widget.filters.languageLabel(_language),
    languageCode: _language,
  );

  Future<void> _load(int generation, {bool append = false}) async {
    if (!mounted || generation != _generation) return;
    if (_inFlight) {
      if (!append) _queued = generation;
      return;
    }
    tech.event(_query.isEmpty ? Op.radio : Op.audioSearch);
    _inFlight = true;
    setState(() => _refreshing = true);
    final int page = append ? _page + 1 : 0;
    try {
      final StationPage result = await widget.directory.search(
        _filter,
        page,
        shouldFetchRemote: () =>
            mounted && _visible && generation == _generation,
        cancellation: _searchCancel?.future,
        onBundled: (List<RadioStation> items) {
          if (mounted && generation == _generation && !append) {
            setState(() => _stations = items);
          }
        },
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _stations = append
            ? deduplicateStations(<RadioStation>[
                ..._stations,
                ...result.stations,
              ])
            : result.stations;
        _more = result.hasMore;
        _broadened = result.broadened;
        _page = page;
      });
    } on Object catch (error, stack) {
      tech.event(Op.radio, error: error, stack: stack);
      // Retain local results if a directory query fails.
    } finally {
      _inFlight = false;
      final int? queued = _queued;
      _queued = null;
      if (mounted && generation == _generation) {
        setState(() => _refreshing = false);
      }
      if (queued != null && queued == _generation && mounted) {
        unawaited(_load(queued));
      }
    }
  }

  bool _shown(RadioStation station) =>
      _searching || !widget.player.visibility.hidden.contains(station.item.id);

  List<_RadioRow> _buildRows() {
    final List<_RadioRow> rows = <_RadioRow>[];
    final Set<String> seenIds = <String>{};
    final List<RadioStation> recent =
        (_query.isEmpty && _category.isEmpty && _language.isEmpty)
        ? _recent.where(_shown).where(_filter.matches).toList()
        : <RadioStation>[];
    if (recent.isNotEmpty) {
      rows.add(_RadioHeader('Recently played'));
      for (final RadioStation station in recent) {
        if (seenIds.add(station.item.id)) rows.add(_RadioStationRow(station));
      }
    }
    // Temporary playback exclusions must never hide an entire local page.
    final usable = _stations.where(_shown);
    final List<RadioStation> mainList = (usable.isEmpty && recent.isEmpty ? _stations : usable)
        .where((RadioStation s) => seenIds.add(s.item.id))
        .take((_visibleCount - recent.length).clamp(0, _visibleCount))
        .toList();
    if (mainList.isNotEmpty) {
      rows.add(
        _RadioHeader(
          _query.isNotEmpty
              ? (_broadened ? 'Related results' : 'Search results')
              : (_category.isEmpty ? 'Popular' : _category),
        ),
      );
      for (final RadioStation station in mainList) {
        rows.add(_RadioStationRow(station));
      }
    }
    if (_more ||
        _stations.where(_shown).length >
            mainList.length +
                _stations.where(_shown)
                    .where(
                      (RadioStation station) => recent.any(
                        (RadioStation previous) =>
                            previous.item.id == station.item.id,
                      ),
                    )
                    .length) {
      rows.add(_RadioMoreRow());
    }
    return rows;
  }

  void _resetPage() {
    _page = 0;
    _visibleCount = 10;
    _more = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _showMore() {
    if (!_visible) return;
    final int count = _query.isEmpty && _category.isEmpty && _language.isEmpty
        ? deduplicateStations(<RadioStation>[..._recent, ..._stations]).length
        : _stations.length;
    if (_refreshing || _inFlight || (!_more && count <= _visibleCount)) return;
    setState(
      () => _visibleCount =
          ((_visibleCount < count ? _visibleCount : count) ~/ 10 + 1) * 10,
    );
    if (_more && count < _visibleCount) {
      unawaited(_load(_generation, append: true));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.player.visibility,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final List<_RadioRow> rows = _favorites
        ? const <_RadioRow>[]
        : _buildRows();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller:_queryController,
            textInputAction:TextInputAction.search,
            onSubmitted:(_)=>_schedule(immediate:true),
            maxLines: 1,
            decoration: InputDecoration(
              hintText: 'Search radio',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF343434)),
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable:_queryController,
                builder:(_,value,_)=>value.text.isNotEmpty ? IconButton(
                  tooltip:'Clear search',icon:const Icon(Icons.close),
                  onPressed:(){
                    _queryController.clear();
                    _query='';
                    setState(()=>_stations=[]);
                    _schedule(immediate:true);
                  },
                ):IconButton(
                tooltip: 'Add station',
                onPressed: _manual,
                icon: const Icon(Icons.add),
              )),
            ),
            onChanged: (String text) {
              _searchVisit = widget.player.visibility.visit;
              _query = text;
              _schedule(immediate: text.trim().isEmpty);
            },
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: <Widget>[
              _heartChip(_favorites, () {
                setState(() => _favorites = !_favorites);
                if (!_favorites) unawaited(_readLocal());
              }),
              for (final String value in <String>['', 'News', 'Music', 'Talk'])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: _filterChip(
                    label: value.isEmpty ? 'All' : value,
                    selected: !_favorites && _category == value,
                    onTap: () {
                      setState(() {
                        _favorites = false;
                        _category = value;
                      });
                      _schedule(immediate: true);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: <Widget>[
              AudioFilterMenu(
                selected: _language,
                onChanged: (String value) {
                  setState(() => _language = value);
                  _schedule(immediate: true);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (_refreshing)
          const LinearProgressIndicator(
            minHeight: 2,
            color: QuickiesColors.red,
          ),
        Expanded(
          child: _favorites
              ? widget.favoriteList
              : rows.isEmpty && !_refreshing
              ? Center(child: Text(_query.isEmpty?'Choose Audio Sources in Settings.':'No matching stations'))
              : ValueListenableBuilder<AudioSnapshot>(
                  valueListenable: widget.player.transport,
                  builder:
                      (
                        BuildContext context,
                        AudioSnapshot playback,
                        Widget? _,
                      ) => ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: rows.length,
                        itemBuilder: (BuildContext context, int index) {
                          final _RadioRow row = rows[index];
                          return switch (row) {
                            _RadioHeader(:final String title) => Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                bottom: 4,
                              ),
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: QuickiesColors.muted,
                                ),
                              ),
                            ),
                            _RadioMoreRow() => TextButton(
                              onPressed: _refreshing ? null : _showMore,
                              child: const Text('Show More'),
                            ),
                            _RadioStationRow(:final RadioStation station) =>
                              KeyedSubtree(
                                key: ValueKey(station.item.id),
                                child: _stationTile(station, playback, rows),
                              ),
                          };
                        },
                      ),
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

  Widget _stationTile(RadioStation row, AudioSnapshot playback, List<_RadioRow> rows) {
    final bool saved = _saved.any(
      (RadioStation item) => item.item.id == row.item.id,
    );
    final bool isCurrent = playback.current?.id == row.item.id;
    final bool isBuffering = isCurrent && playback.loading;
    final bool isPlaying = isCurrent && playback.playing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        InkWell(
          onTap: () async {
            if (isCurrent) {
              if (isPlaying) {
                await widget.player.pause();
              } else {
                await widget.player.play();
              }
              return;
            }
            await widget.directory.save(Buckets.recentStations, row);
            final stations = rows.whereType<_RadioStationRow>().map((entry) => entry.station).toList();
            final index = stations.indexOf(row);
            unawaited(widget.player.open(
              stations.take(index + 5).map((station) => station.playbackItem).toList(),
              index: index,
            ));
            await _readLocal();
          },
          onLongPress: row.item.id.startsWith('manual_')
              ? () => _manual(row)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 24,
                  height: 24,
                  child: isBuffering
                      ? const Padding(
                          padding: EdgeInsets.all(3),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          isPlaying ? Icons.pause : Icons.play_arrow,
                          size: 22,
                          color: isCurrent ? QuickiesColors.red : Colors.white,
                        ),
                ),
                const SizedBox(width: 8),
                SizedBox.square(
                  dimension: 38,
                  child: CachedArtwork(
                    radio: true, initialsLabel: row.item.title,
                    url: row.item.artwork,
                    alternateArtwork: row.alternateArtwork,
                    sourceId: row.item.id,
                    publisherSite: row.site,
                    logo: true,
                    fit: BoxFit.contain,
                    fallback: const Icon(
                      Icons.radio_outlined,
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
                        row.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                      if (playback.unavailable.contains(row.item.id))
                        const Text(streamRetry, style: TextStyle(color: Color(0xffff8080), fontSize: 12))
                      else if (row.subtitle.isNotEmpty)
                        Text(
                          row.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: QuickiesColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: saved ? 'Remove favorite' : 'Favorite',
                  color: saved ? QuickiesColors.red : Colors.white,
                  icon: Icon(
                    saved ? Icons.favorite : Icons.favorite_border,
                    size: 21,
                  ),
                  onPressed: () async {
                    if (saved) {
                      await widget.directory.remove(Buckets.stations, row);
                    } else {
                      await widget.directory.save(Buckets.stations, row);
                    }
                    await _readLocal();
                  },
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: Color(0xFF222226)),
      ],
    );
  }

  Future<void> _manual([RadioStation? existing]) async {
    final TextEditingController name = TextEditingController(
      text: existing?.item.title,
    );
    final TextEditingController url = TextEditingController(
      text: existing?.item.streams.firstOrNull?.toString(),
    );
    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(existing == null ? 'Add station' : 'Edit station'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Station name'),
            ),
            TextField(
              controller: url,
              decoration: const InputDecoration(labelText: 'Stream URL'),
              keyboardType: TextInputType.url,
            ),
          ],
        ),
        actions: <Widget>[
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final String title = name.text.trim();
    final Uri? stream = parseWebUri(url.text);
    name.dispose();
    url.dispose();
    if (action == 'delete' && existing != null) {
      await widget.directory.remove(Buckets.manualStations, existing);
    }
    if (action == 'save') {
      if (title.isEmpty || stream == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Enter a name and valid stream URL.')),
          );
        }
        return;
      }
      await widget.directory.save(
        Buckets.manualStations,
        RadioStation(
          AudioItem(
            id: existing?.item.id ?? 'manual_${articleId(stream)}',
            title: title,
            publisher: title,
            streams: <Uri>[stream],
            live: true,
          ),
        ),
      );
    }
    _schedule(immediate: true);
  }
}
