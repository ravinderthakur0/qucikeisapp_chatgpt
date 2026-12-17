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
    super.key,
  });

  final RadioDirectory directory;
  final QuickiesAudioHandler player;
  final Widget favoriteList;
  final AudioFilterOptions filters;

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  Timer? _debounce;
  int _generation = 0;
  bool _refreshing = false;
  bool _more = false;
  bool _favorites = false;
  int _page = 0;
  String _query = '';
  String _category = '';
  String _language = '';
  String _country = '';
  List<RadioStation> _stations = <RadioStation>[];
  List<RadioStation> _saved = <RadioStation>[];
  List<RadioStation> _recent = <RadioStation>[];
  late AudioFilterOptions _sectionFilters = widget.filters;

  @override
  void initState() {
    super.initState();
    unawaited(_initLoad());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _initLoad() async {
    unawaited(widget.directory.filterOptions(widget.filters).then((AudioFilterOptions opts) {
      if (mounted) setState(() => _sectionFilters = opts);
    }));
    await _readLocal();
    if (!mounted) return;
    final List<RadioStation> initial = await widget.directory.bundled(_filter);
    if (mounted && _stations.isEmpty) {
      setState(() => _stations = initial);
    }
    await _load(++_generation);
  }

  Future<void> _readLocal() async {
    final List<RadioStation> saved = await widget.directory.local(Buckets.stations);
    final List<RadioStation> recent = await widget.directory.local(Buckets.recentStations);
    if (mounted) setState(() { _saved = saved; _recent = recent.take(8).toList(); });
  }

  void _schedule({bool immediate = false}) {
    _debounce?.cancel();
    final int generation = ++_generation;
    if (immediate) {
      unawaited(_load(generation));
    } else {
      _debounce = Timer(const Duration(milliseconds: 280), () => unawaited(_load(generation)));
    }
  }

  RadioFilter get _filter => RadioFilter(
    query: _query,
    category: _category,
    language: widget.filters.languageLabel(_language),
    languageCode: _language,
    country: _country,
  );

  Future<void> _load(int generation, {bool append = false}) async {
    if (!mounted) return;
    setState(() => _refreshing = true);
    final int page = append ? _page + 1 : 0;
    try {
      final StationPage result = await widget.directory.search(
        _filter,
        page,
        onBundled: (List<RadioStation> items) {
          if (mounted && generation == _generation && !append) {
            setState(() => _stations = items);
          }
        },
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _stations = append ? deduplicateStations(<RadioStation>[..._stations, ...result.stations]) : result.stations;
        _more = result.hasMore;
        _page = page;
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _refreshing = false);
    }
  }

  List<_RadioRow> _buildRows() {
    final List<_RadioRow> rows = <_RadioRow>[];
    final Set<String> seenIds = <String>{};
    final List<RadioStation> recent = (_query.isEmpty && _category.isEmpty && _language.isEmpty && _country.isEmpty)
        ? _recent.where(_filter.matches).toList()
        : <RadioStation>[];
    if (recent.isNotEmpty) {
      rows.add(_RadioHeader('Recently played'));
      for (final RadioStation station in recent) {
        if (seenIds.add(station.item.id)) rows.add(_RadioStationRow(station));
      }
    }
    final List<RadioStation> mainList = _stations.where((RadioStation s) => seenIds.add(s.item.id)).toList();
    if (mainList.isNotEmpty) {
      rows.add(_RadioHeader(_query.isNotEmpty ? 'Search results' : (_category.isEmpty ? 'Popular' : _category)));
      for (final RadioStation station in mainList) {
        rows.add(_RadioStationRow(station));
      }
    }
    if (_more) rows.add(_RadioMoreRow());
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final List<_RadioRow> rows = _favorites ? const <_RadioRow>[] : _buildRows();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            maxLines: 1,
            decoration: InputDecoration(
              hintText: 'Search radio',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF343434)),
              ),
              suffixIcon: IconButton(tooltip: 'Add station', onPressed: _manual, icon: const Icon(Icons.add)),
            ),
            onChanged: (String text) { _query = text; _schedule(); },
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: <Widget>[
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
                    setState(() { _favorites = false; _category = value; });
                    _schedule(immediate: true);
                  },
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: <Widget>[
            AudioFilterMenu(
              title: 'Language',
              selected: _language,
              groups: _sectionFilters.languages,
              shortcuts: const <AudioChoice>[AudioChoice('en', 'English'), AudioChoice('fr', 'French')],
              onChanged: (String value) { setState(() => _language = value); _schedule(immediate: true); },
            ),
            const SizedBox(width: 8),
            AudioFilterMenu(
              title: 'Country',
              selected: _country,
              groups: _sectionFilters.countries,
              onChanged: (String value) { setState(() => _country = value); _schedule(immediate: true); },
            ),
          ]),
        ),
        const SizedBox(height: 4),
        if (_refreshing) const LinearProgressIndicator(minHeight: 2, color: QuickiesColors.red),
        Expanded(
          child: _favorites
              ? widget.favoriteList
              : rows.isEmpty && !_refreshing
                  ? const Center(child: Text('No matching stations'))
                  : ValueListenableBuilder<AudioSnapshot>(
                      valueListenable: widget.player.snapshot,
                      builder: (BuildContext context, AudioSnapshot playback, Widget? _) => ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: rows.length,
                        itemBuilder: (BuildContext context, int index) {
                          final _RadioRow row = rows[index];
                          return switch (row) {
                            _RadioHeader(:final String title) => Padding(
                              padding: const EdgeInsets.only(top: 12, bottom: 4),
                              child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: QuickiesColors.muted)),
                            ),
                            _RadioMoreRow() => TextButton(
                              onPressed: _refreshing ? null : () => _load(_generation, append: true),
                              child: const Text('More stations'),
                            ),
                            _RadioStationRow(:final RadioStation station) => _stationTile(station, playback),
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
      side: BorderSide(color: selected ? QuickiesColors.red : const Color(0xFF343434)),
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

  Widget _filterChip({required String label, required bool selected, required VoidCallback onTap}) => Material(
    color: selected ? const Color(0xFF242426) : const Color(0xFF101012),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: selected ? const Color(0xFF55555A) : const Color(0xFF343434)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: selected ? Colors.white : QuickiesColors.muted)),
      ),
    ),
  );

  Widget _stationTile(RadioStation row, AudioSnapshot playback) {
    final bool saved = _saved.any((RadioStation item) => item.item.id == row.item.id);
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
            unawaited(widget.player.open(<AudioItem>[row.item]));
            await _readLocal();
          },
          onLongPress: row.item.id.startsWith('manual_') ? () => _manual(row) : null,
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
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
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
                    url: row.item.artwork,
                    logo: true,
                    fit: BoxFit.contain,
                    fallback: const Icon(Icons.radio_outlined, size: 20, color: QuickiesColors.muted),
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
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white),
                      ),
                      if (row.subtitle.isNotEmpty)
                        Text(
                          row.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: QuickiesColors.muted),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: saved ? 'Remove favorite' : 'Favorite',
                  color: saved ? QuickiesColors.red : Colors.white,
                  icon: Icon(saved ? Icons.favorite : Icons.favorite_border, size: 21),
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
    final TextEditingController name = TextEditingController(text: existing?.item.title);
    final TextEditingController url = TextEditingController(text: existing?.item.streams.firstOrNull?.toString());
    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(existing == null ? 'Add station' : 'Edit station'),
        content: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Station name')),
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Stream URL'), keyboardType: TextInputType.url),
        ]),
        actions: <Widget>[
          if (existing != null) TextButton(onPressed: () => Navigator.pop(context, 'delete'), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
        ],
      ),
    );
    final String title = name.text.trim();
    final Uri? stream = parseWebUri(url.text);
    name.dispose();
    url.dispose();
    if (action == 'delete' && existing != null) await widget.directory.remove(Buckets.manualStations, existing);
    if (action == 'save') {
      if (title.isEmpty || stream == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a name and valid stream URL.')));
        return;
      }
      await widget.directory.save(Buckets.manualStations, RadioStation(AudioItem(
        id: existing?.item.id ?? 'manual_${articleId(stream)}',
        title: title,
        publisher: title,
        streams: <Uri>[stream],
        live: true,
      )));
    }
    _schedule(immediate: true);
  }
}
