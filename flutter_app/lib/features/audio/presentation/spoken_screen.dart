import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../data/quickies_audio_handler.dart';
import '../data/spoken_directory.dart';
import '../domain/spoken_show.dart';
import '../domain/audio_filter_options.dart';
import 'audio_filter_menu.dart';

class SpokenScreen extends StatefulWidget {
  const SpokenScreen({required this.briefings, required this.directory, required this.player, required this.favoriteList, required this.filters, super.key});

  final bool briefings;
  final SpokenDirectory directory;
  final QuickiesAudioHandler player;
  final Widget favoriteList;
  final AudioFilterOptions filters;

  @override
  State<SpokenScreen> createState() => _SpokenScreenState();
}

class _SpokenScreenState extends State<SpokenScreen> {
  Timer? _debounce;
  String _query = '';
  String _category = '';
  String _country = '';
  String _language = '';
  bool _favoritesOnly = false;
  bool _loading = true;
  List<SpokenShow> _shows = <SpokenShow>[];
  List<SpokenShow> _favorites = <SpokenShow>[];
  int _revision = 0;
  int _limit = 30;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _schedule() {
    final int revision = ++_revision;
    _debounce?.cancel();
    _limit = 30;
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_load(revision)));
  }

  Future<void> _load(int revision) async {
    if (mounted) setState(() => _loading = true);
    try {
      final List<SpokenShow> favorites = await widget.directory.favorites();
      final List<SpokenShow> found = await widget.directory.search(
        _query, briefings: widget.briefings, country: _country, language: _language,
        onBundled: (List<SpokenShow> local) {
          if (mounted && _revision == revision) setState(() { _shows = local; _favorites = favorites; });
        },
      );
      if (!mounted || _revision != revision) return;
      setState(() { _shows = found; _favorites = favorites; });
    } finally {
      if (mounted && _revision == revision) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<SpokenShow> filtered = (_favoritesOnly ? _favorites : _shows)
        .where((SpokenShow show) => show.briefing == widget.briefings &&
          (_category.isEmpty || show.category.toLowerCase().contains(_category.toLowerCase()))).toList();
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            maxLines: 1,
            onChanged: (String value) { _query = value; _schedule(); },
            decoration: InputDecoration(
              hintText: widget.briefings ? 'Search news briefings' : 'Search podcasts, topics or hosts',
              border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: <Widget>[
              FilterChip(
                label: const Icon(Icons.favorite_border, semanticLabel: 'Favorites'),
                selected: _favoritesOnly,
                onSelected: (bool value) => setState(() => _favoritesOnly = value),
              ),
              if (widget.briefings)
                TextButton(onPressed: _recommended, child: const Text('Play latest news'))
              else
                for (final String label in <String>['', 'News', 'Comedy', 'Culture', 'Business', 'Sports',
                  'Education', 'Technology', 'True Crime', 'Health'])
                  Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: FilterChip(label: Text(label.isEmpty ? 'All' : label),
                      selected: _category == label, onSelected: (_) => setState(() => _category = label)),
                  ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: <Widget>[
            AudioFilterMenu(
              title: 'Language', selected: _language, groups: widget.filters.languages,
              shortcuts: const <AudioChoice>[AudioChoice('en', 'English'), AudioChoice('fr', 'French')],
              onChanged: (String value) { setState(() => _language = value); _schedule(); },
            ),
            const SizedBox(width: 8),
            AudioFilterMenu(
              title: 'Country', selected: _country, groups: widget.filters.countries,
              onChanged: (String value) { setState(() => _country = value); _schedule(); },
            ),
          ]),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _favoritesOnly ? widget.favoriteList : filtered.isEmpty && !_loading
              ? const Center(child: Text('No matching shows'))
              : ListView(
                  children: <Widget>[
                    for (final SpokenShow show in filtered.take(_limit)) ListTile(
                      leading: _artwork(show.artwork),
                      title: Text(show.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(show.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        tooltip: 'Toggle favorite',
                        icon: Icon(_favorites.any((SpokenShow item) => item.id == show.id) ? Icons.favorite : Icons.favorite_border),
                        onPressed: () async {
                          await widget.directory.toggleFavorite(show);
                          await _load(_revision);
                        },
                      ),
                      onTap: () => widget.briefings ? _latest(<SpokenShow>[show]) : _episodes(show),
                    ),
                    if (filtered.length > _limit)
                      TextButton(onPressed: () => setState(() => _limit += 30), child: const Text('More shows')),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _episodes(SpokenShow show) => openPodcastEpisodes(context, show, widget.directory, widget.player);

  Future<void> _recommended() {
    final Locale locale = View.of(context).platformDispatcher.locale;
    return _play(awaiting: widget.directory.latestForLocale(
      country: _country.isNotEmpty ? _country : locale.countryCode ?? '',
      language: _language.isNotEmpty ? _language : locale.languageCode,
    ));
  }

  Future<void> _latest(List<SpokenShow> shows) => _play(awaiting: widget.directory.latest(shows));

  Future<void> _play({required Future<List<AudioItem>> awaiting}) async {
    final List<AudioItem> tracks = await awaiting;
    if (!mounted) return;
    if (tracks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No recent briefings available')));
    } else {
      await widget.player.open(tracks);
    }
  }

}

Future<void> openPodcastEpisodes(
  BuildContext context, SpokenShow show, SpokenDirectory directory, QuickiesAudioHandler player,
) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(builder: (_) => _EpisodeScreen(show: show, directory: directory, player: player)),
);

class _EpisodeScreen extends StatefulWidget {
  const _EpisodeScreen({required this.show, required this.directory, required this.player});

  final SpokenShow show;
  final SpokenDirectory directory;
  final QuickiesAudioHandler player;

  @override
  State<_EpisodeScreen> createState() => _EpisodeScreenState();
}

class _EpisodeScreenState extends State<_EpisodeScreen> {
  late final Future<List<SpokenEpisode>> _episodes = widget.directory.episodes(widget.show);
  int _limit = 30;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.show.title)),
    body: FutureBuilder<List<SpokenEpisode>>(
      future: _episodes,
      builder: (BuildContext context, AsyncSnapshot<List<SpokenEpisode>> state) {
        if (state.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        final List<SpokenEpisode> episodes = state.data ?? <SpokenEpisode>[];
        if (episodes.isEmpty) return const Center(child: Text('Episodes are unavailable'));
        final List<AudioItem> queue = episodes.map((SpokenEpisode e) => e.item).toList();
        return ListView(
          children: <Widget>[
            for (final (int index, SpokenEpisode episode) in episodes.take(_limit).indexed)
              ListTile(
                leading: const Icon(Icons.play_circle_outline), title: Text(episode.item.title),
                subtitle: Text(episode.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => widget.player.open(queue, index: index),
              ),
            if (episodes.length > _limit)
              TextButton(onPressed: () => setState(() => _limit += 30), child: const Text('More episodes')),
          ],
        );
      },
    ),
  );
}

Widget _artwork(Uri? url) => SizedBox.square(
  dimension: 44,
  child: CachedArtwork(url: url, logo: true, fallback: const Icon(Icons.podcasts)),
);
