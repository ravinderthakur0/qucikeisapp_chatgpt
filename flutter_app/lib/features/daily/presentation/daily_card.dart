import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../audio/data/quickies_audio_handler.dart';
import '../../audio/data/spoken_directory.dart';
import '../../news/domain/story_cluster.dart';
import '../../settings/data/reader_settings.dart';
import '../data/daily_calendar.dart';
import '../data/daily_repository.dart';

class DailyCard extends StatefulWidget {
  const DailyCard({
    required this.repository, required this.settings, required this.platform, required this.briefings,
    required this.audio, required this.localStories, required this.onRead, required this.onContinue,
    super.key,
  });

  final DailyRepository repository;
  final ReaderSettings settings;
  final PlatformServices platform;
  final SpokenDirectory briefings;
  final QuickiesAudioHandler audio;
  final List<StoryCluster> localStories;
  final ValueChanged<NewsArticle> onRead;
  final VoidCallback onContinue;

  @override
  State<DailyCard> createState() => _DailyCardState();
}

class _DailyCardState extends State<DailyCard> {
  late final Timer _clock;
  DateTime _now = DateTime.now();
  late Future<DailyEditorial> _content;
  DailyForecast? _weather;
  bool _locating = false;
  bool _briefingLoading = false;
  Set<String> _briefingIds = <String>{};

  @override
  void initState() {
    super.initState();
    _content = widget.repository.read(_now);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.settings.automaticWeather && widget.settings.dailyEnabled('Weather')) {
        unawaited(_location(requestPermission: false));
      }
    });
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      final DateTime now = DateTime.now();
      setState(() {
        if (now.day != _now.day) _content = widget.repository.read(now);
        _now = now;
      });
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Future<void> _location({bool requestPermission = true}) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final LocationReading? position = await widget.platform.foregroundLocation(requestPermission: requestPermission);
      if (position == null) return;
      if (requestPermission) await widget.settings.setAutomaticWeather(true);
      final DailyForecast? forecast = await widget.repository.weather(position);
      if (mounted) setState(() => _weather = forecast);
    } on Exception {
      if (mounted) _message('Weather is unavailable.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _briefing() async {
    final AudioSnapshot playback = widget.audio.snapshot.value;
    if (_briefingIds.contains(playback.current?.id)) {
      if (playback.playing) {
        await widget.audio.pause();
      } else {
        await widget.audio.play();
      }
      return;
    }
    if (_briefingLoading) return;
    setState(() => _briefingLoading = true);
    try {
      final Locale locale = View.of(context).platformDispatcher.locale;
      final String? region = widget.settings.region;
      final String country = region == null ? locale.countryCode ?? '' : (region.startsWith('US') ? 'US' : 'CA');
      final tracks = await widget.briefings.latestForLocale(country: country, language: locale.languageCode);
      if (!mounted) return;
      if (tracks.isEmpty) {
        _message('No recent local-language briefing is available.');
      } else {
        _briefingIds = tracks.map((item) => item.id).toSet();
        await widget.audio.open(tracks);
      }
    } finally {
      if (mounted) setState(() => _briefingLoading = false);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final MaterialLocalizations dates = MaterialLocalizations.of(context);
    final ReaderSettings prefs = widget.settings;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: GlassSurface(
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: FutureBuilder<DailyEditorial>(
            future: _content,
            builder: (BuildContext context, AsyncSnapshot<DailyEditorial> editorial) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(dates.formatFullDate(_now), style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 6),
                Text(dailyGreeting(_now), style: Theme.of(context).textTheme.headlineMedium),
                if (prefs.dailyEnabled('Weather')) ...<Widget>[
                  const SizedBox(height: 12),
                  if (_weather case final DailyForecast weather)
                    _WeatherCard(forecast: weather)
                  else
                    TextButton(
                      onPressed: _locating ? null : () => _location(),
                      child: Text(_locating ? 'Finding a nearby forecast…' : 'Use my location for weather'),
                    ),
                ],
                if (prefs.dailyEnabled('Audio briefing')) ...<Widget>[
                  ValueListenableBuilder<AudioSnapshot>(
                    valueListenable: widget.audio.snapshot,
                    builder: (BuildContext context, AudioSnapshot state, Widget? _) {
                      final bool active = _briefingIds.contains(state.current?.id) && state.playing;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(backgroundColor: QuickiesColors.red,
                          child: Icon(active ? Icons.pause : Icons.play_arrow, color: Colors.white)),
                        title: Text(active ? 'Pause today’s news' : 'Listen to today’s news'),
                        subtitle: const Text('Your daily audio briefing'),
                        trailing: _briefingLoading ? const CircularProgressIndicator() : const Icon(Icons.graphic_eq),
                        onTap: _briefingLoading ? null : _briefing,
                      );
                    },
                  ),
                  const Divider(),
                ],
                if (prefs.dailyEnabled('Around you') && widget.localStories.isNotEmpty) ...<Widget>[
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[const Text('Around you'), if (prefs.regionLabel case final String label) Text(label)]),
                  for (final (int index, StoryCluster story) in widget.localStories.take(3).indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text('0${index + 1}', style: const TextStyle(color: QuickiesColors.red)),
                      title: Text(story.lead.headline, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right), onTap: () => widget.onRead(story.lead),
                    ),
                  const Divider(),
                ],
                if (prefs.dailyEnabled('Market snapshot')) ...<Widget>[
                  Row(children: <Widget>[
                    Expanded(child: _market('🇨🇦 TSX', '%5EGSPTSE')),
                    const SizedBox(width: 8),
                    Expanded(child: _market('🇺🇸 S&P 500', '%5EGSPC')),
                  ]),
                  const Divider(),
                ],
                if (prefs.dailyEnabled('Holidays and festivals'))
                  for (final DailyHoliday holiday in upcomingHolidays(_now, prefs.region))
                    ListTile(
                      contentPadding: EdgeInsets.zero, leading: Text(holiday.icon), title: Text(holiday.label),
                      subtitle: Text(dates.formatShortDate(holiday.date)),
                      trailing: Text('${holiday.date.difference(DateTime(_now.year, _now.month, _now.day)).inDays} days'),
                    ),
                if (editorial.data case final DailyEditorial content) ...<Widget>[
                  if (prefs.dailyEnabled('Did You Know') && content.fact.isNotEmpty)
                    _section('Did You Know', content.fact),
                  if (prefs.dailyEnabled('Word of the day') && content.word.isNotEmpty)
                    _section('Word of the day', '${content.word} · ${content.meaning}'),
                  if (prefs.dailyEnabled('Daily motivation') && content.motivation.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(content.motivation, textAlign: TextAlign.center,
                        style: const TextStyle(fontStyle: FontStyle.italic)),
                    ),
                ],
                TextButton.icon(onPressed: widget.onContinue, icon: const Icon(Icons.keyboard_double_arrow_up),
                  label: const Text('Swipe up or tap for news')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Text(title, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 5),
      Text(text),
      const Divider(),
    ]),
  );

  Widget _market(String label, String ticker) => GlassSurface(
    radius: 15, padding: const EdgeInsets.all(4),
    child: TextButton(
      onPressed: () => widget.platform.openLink(Uri.parse('https://finance.yahoo.com/quote/$ticker/')),
      child: Text(label),
    ),
  );
}

class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.forecast});

  final DailyForecast forecast;

  @override
  Widget build(BuildContext context) {
    final MaterialLocalizations local = MaterialLocalizations.of(context);
    final String condition = forecast.condition.toLowerCase();
    final String icon = _conditionIcon(condition, forecast.isDaytime);
    return GlassSurface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(forecast.label, style: Theme.of(context).textTheme.titleMedium),
        if (forecast.regional) const Text('Regional forecast'),
        Row(
          children: <Widget>[
            Text('${forecast.temperature.round()}°C', style: Theme.of(context).textTheme.displayLarge),
            const Spacer(),
            if (condition.isNotEmpty) Text(icon, style: const TextStyle(fontSize: 44), semanticsLabel: forecast.condition),
          ],
        ),
        if (forecast.condition.isNotEmpty || forecast.feelsLike != null)
          Text(<String>[
            if (forecast.condition.isNotEmpty) forecast.predicted ? '${forecast.condition} forecast' : forecast.condition,
            if (forecast.feelsLike case final double value) 'Feels like ${value.round()}°',
          ].join(' · ')),
        Text(<String>[
          if (forecast.high case final double high) '↑${high.round()}°',
          if (forecast.low case final double low) '↓${low.round()}°',
        ].join('  ')),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            for (final WeatherHour hour in forecast.hourly)
              Flexible(child: Column(children: <Widget>[
                Text(local.formatTimeOfDay(TimeOfDay.fromDateTime(hour.time.toLocal())), maxLines: 1),
                if (hour.condition.isNotEmpty)
                  Text(_conditionIcon(hour.condition, hour.isDaytime), semanticsLabel: hour.condition),
                if (hour.precipitation case final int chance) Text('$chance%'),
                Text('${hour.temperature.round()}°'),
              ])),
          ],
        ),
        if (forecast.sunrise case final DateTime rise)
          Text('Sunrise ${local.formatTimeOfDay(TimeOfDay.fromDateTime(rise.toLocal()))}'),
        if (forecast.sunset case final DateTime set)
          Text('Sunset ${local.formatTimeOfDay(TimeOfDay.fromDateTime(set.toLocal()))}'),
        for (final String alert in forecast.alerts) Text(alert, style: const TextStyle(fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

String _conditionIcon(String description, bool? daylight) {
  final String status = description.toLowerCase();
  if (status.contains('thunder')) return '⛈️';
  if (status.contains('snow') || status.contains('flurr')) return '🌨️';
  if (status.contains('rain') || status.contains('shower') || status.contains('drizzle')) return '🌧️';
  if (status.contains('fog') || status.contains('mist')) return '🌫️';
  if (status.contains('partly') || status.contains('few clouds')) return daylight == false ? '☁️' : '⛅';
  if (status.contains('cloud') || status.contains('overcast')) return '☁️';
  if (status.contains('sun') || status.contains('clear')) return daylight == false ? '🌙' : '☀️';
  return '🌡️';
}
