import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../domain/radio_station.dart';

class RadioScreen extends StatefulWidget {
  const RadioScreen({required this.directory, required this.player, required this.favoriteList, super.key});

  final RadioDirectory directory;
  final QuickiesAudioHandler player;
  final Widget favoriteList;

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  Timer? _debounce;
  int _generation = 0;
  bool _loading = false;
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

  @override
  void initState() {
    super.initState();
    unawaited(_readLocal());
    _schedule();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _readLocal() async {
    final List<RadioStation> saved = await widget.directory.local(Buckets.stations);
    final List<RadioStation> recent = await widget.directory.local(Buckets.recentStations);
    if (mounted) setState(() { _saved = saved; _recent = recent.take(8).toList(); });
  }

  void _schedule() {
    _debounce?.cancel();
    final int generation = ++_generation;
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_load(generation)));
  }

  RadioFilter get _filter => RadioFilter(query: _query, category: _category, language: _language, country: _country);

  Future<void> _load(int generation, {bool append = false}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    final int page = append ? _page + 1 : 0;
    try {
      final StationPage result = await widget.directory.search(_filter, page, onBundled: (List<RadioStation> items) {
        if (mounted && generation == _generation) setState(() => _stations = items);
      });
      if (!mounted || generation != _generation) return;
      setState(() {
        _stations = append ? deduplicateStations(<RadioStation>[..._stations, ...result.stations]) : result.stations;
        _more = result.hasMore;
        _page = page;
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<RadioStation> stations = _stations;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            maxLines: 1,
            decoration: InputDecoration(
              hintText: 'Search radio', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(),
              suffixIcon: IconButton(tooltip: 'Add station', onPressed: _manual, icon: const Icon(Icons.add)),
            ),
            onChanged: (String text) { _query = text; _schedule(); },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: <Widget>[
            FilterChip(label: const Icon(Icons.favorite_border, semanticLabel: 'Favorites'),
              selected: _favorites, onSelected: (bool value) {
                setState(() => _favorites = value);
                if (!value) unawaited(_readLocal());
              }),
            for (final String value in <String>['', 'News', 'Music', 'Talk'])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: FilterChip(
                  label: Text(value.isEmpty ? 'All' : value), selected: _category == value,
                  onSelected: (bool active) { setState(() => _category = value); _schedule(); },
                ),
              ),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: <Widget>[
            _dropdown('Language', _language, <String, String>{
              '': 'Language', 'English': 'English', 'French': 'French', 'Hindi': 'Hindi',
              'Punjabi': 'Punjabi', 'Spanish': 'Spanish', 'Mandarin': 'Mandarin',
            }, (String value) { setState(() => _language = value); _schedule(); }),
            const SizedBox(width: 8),
            _dropdown('Country', _country, <String, String>{
              '': 'Country', 'CA': 'Canada', 'US': 'United States', 'GB': 'United Kingdom',
              'IN': 'India', 'FR': 'France', 'AU': 'Australia',
            }, (String value) { setState(() => _country = value); _schedule(); }),
          ]),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _favorites ? widget.favoriteList : stations.isEmpty && !_loading
              ? const Center(child: Text('No matching stations'))
              : ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: <Widget>[
                    if (!_favorites && _query.isEmpty && _recent.isNotEmpty) ...<Widget>[
                      const ListTile(title: Text('Recently played')),
                      for (final RadioStation row in _recent.where(_filter.matches)) _station(row),
                    ],
                    for (final RadioStation row in stations) _station(row),
                    if (!_favorites && _more)
                      TextButton(onPressed: _loading ? null : () => _load(_generation, append: true),
                        child: const Text('More stations')),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _dropdown(String title, String selected, Map<String, String> values, ValueChanged<String> change) =>
      DropdownButton<String>(
        value: selected, hint: Text(title),
        items: values.entries.map((MapEntry<String, String> item) =>
          DropdownMenuItem<String>(value: item.key, child: Text(item.value))).toList(),
        onChanged: (String? value) { if (value != null) change(value); },
      );

  Widget _station(RadioStation row) {
    final bool saved = _saved.any((RadioStation item) => item.item.id == row.item.id);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.play_circle_outline, size: 23),
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: 40,
            child: CachedArtwork(
              url: row.item.artwork, logo: true, fit: BoxFit.contain,
              fallback: const Icon(Icons.radio_outlined),
            ),
          ),
        ],
      ),
      title: Text(row.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(row.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: saved ? 'Remove favorite' : 'Favorite',
        color: saved ? QuickiesColors.active : null,
        icon: Icon(saved ? Icons.favorite : Icons.favorite_border),
        onPressed: () async {
          if (saved) {
            await widget.directory.remove(Buckets.stations, row);
          } else {
            await widget.directory.save(Buckets.stations, row);
          }
          await _readLocal();
        },
      ),
      onTap: () async {
        await widget.directory.save(Buckets.recentStations, row);
        unawaited(widget.player.open(<AudioItem>[row.item]));
        await _readLocal();
      },
      onLongPress: row.item.id.startsWith('manual_') ? () => _manual(row) : null,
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
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Stream URL'),
            keyboardType: TextInputType.url),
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
        title: title, publisher: title, streams: <Uri>[stream], live: true,
      )));
    }
    _schedule();
  }
}
