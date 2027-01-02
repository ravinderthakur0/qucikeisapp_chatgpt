import 'dart:async';
import 'package:quickies/core/data/technical_log.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/news_article.dart';
import '../../../core/theme/quickies_theme.dart';
import '../../../core/platform/platform_services.dart';
import 'dashboard.dart' as design;
import '../../audio/data/quickies_audio_handler.dart';
import '../../audio/data/spoken_directory.dart';
import '../../news/domain/story_cluster.dart';
import '../../settings/data/reader_settings.dart';
import '../data/daily_calendar.dart';
import '../data/daily_repository.dart';

class DailyCard extends StatefulWidget {
  const DailyCard({
    required this.repository,
    required this.settings,
    required this.platform,
    required this.briefings,
    required this.audio,
    required this.localStories,
    required this.onRead,
    required this.onContinue,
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

class _DailyCardState extends State<DailyCard> with WidgetsBindingObserver {
  Timer? _clock;
  bool _visible = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (visible == _visible) return;
    _visible = visible;
    _clock?.cancel();
    if (visible) {
      _updateTime();
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreWeather());
      _clock = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        setState(_updateTime);
        _restoreWeather();
      });
    }
  }

  void _updateTime() {
    final now = DateTime.now();
    if (!DateUtils.isSameDay(now, _now)) _content = widget.repository.read(now);
    _now = now;
  }

  DateTime _now = DateTime.now();
  late Future<DailyEditorial> _content;
  DailyForecast? _weather;
  String? _city;
  Duration? _offset;
  DateTime get _local => _offset == null ? _now : _now.toUtc().add(_offset!);
  final _expired = <String, DateTime>{};

  WeatherDetails _details = const WeatherDetails();
  List<WeatherPhoto> _photos = const [];
  String? _photoConditions;
  DateTime? _lastAttempt;
  DateTime? _lastSuccess;
  int _request = 0;
  bool _weatherUnavailable = false;
  bool _locating = false;
  LocationReading? _weatherLocation;
  String? _resolvedLocation;
  bool _briefingLoading = false;
  Set<String> _briefingIds = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _content = widget.repository.read(_now);
    widget.settings.addListener(_restoreWeather);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restoreWeather();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_restoreWeather);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _visible) {
      setState(_updateTime);
      _restoreWeather();
    }
  }

  Future<void> _resolveConfiguredWeather() async {
    final settings = widget.settings;
    final country = settings.country;
    final region = settings.regionLabel;
    final city = settings.city;
    if ((!DailyRepository.usesWeatherProxy(country) &&
            country != 'US' &&
            country != 'CA') ||
        (region == null && city == null)) {
      return;
    }
    final key = '$country/$region/$city';
    if (_resolvedLocation == key) return;
    _resolvedLocation = key;
    try {
      final place = await widget.repository.resolveWeatherLocation(
        country,
        region,
        city,
      );
      if (mounted &&
          settings.country == country &&
          settings.regionLabel == region &&
          settings.city == city &&
          settings.savedLocation == null &&
          place != null) {
        await settings.chooseRegion(null, location: place);
      }
    } on Exception {
      // Manual location remains available if geocoding fails.
    } finally {
      if (_resolvedLocation == key) _resolvedLocation = null;
    }
  }

  void _restoreWeather() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted ||
        !_visible ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        !widget.settings.setupComplete && !widget.settings.automaticWeather ||
        !widget.settings.dailyEnabled('Weather')) {
      return;
    }
    final position = widget.settings.savedLocation;
    if (position == null && _weatherLocation != null) {
      setState(() {
        _request++;
        _weatherLocation = null;
        _weather = null;
        _offset = null;
        _expired.clear();
        _locating = false;
      });
    }
    if (position == null) {
      unawaited(_resolveConfiguredWeather());
    }
    if (position != null &&
        (_weatherLocation?.latitude != position.latitude ||
            _weatherLocation?.longitude != position.longitude ||
            _weatherLocation?.city != position.city ||
            _weatherLocation?.region != position.region ||
            _weatherLocation?.country != position.country ||
            (!_locating &&
                _lastAttempt != null &&
                DateTime.now().difference(_lastAttempt!).inMinutes >= 20))) {
      unawaited(_loadWeather(position));
    }
  }

  Future<void> _saveWeatherLocation(
    LocationReading position, {
    required bool automatic,
  }) async {
    final regions = await NewsRegion.all(widget.repository.assets);
    if (!mounted) return;
    final place = NewsRegion.detected(
      regions,
      position.country,
      position.region,
    );
    if (place == null) return;
    await widget.settings.chooseRegion(
      place,
      automatic: automatic,
      location: position,
    );
    await widget.settings.setAutomaticWeather(true);
  }

  Future<void> _enableLocation() async {
    try {
      final position = await widget.platform.foregroundLocation();
      if (position != null && mounted) {
        await _saveWeatherLocation(position, automatic: true);
      }
    } on Exception {
      if (mounted) setState(() => _weatherUnavailable = true);
    }
  }

  Future<void> _chooseWeatherCity() async {
    final choices = await widget.repository.canadianCities();
    if (!mounted) return;
    var query = '';
    final selected = await showDialog<LocationReading>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Choose a Canadian city'),
          content: SizedBox(
            width: 360,
            height: 320,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'City or province',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => query = value.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final place
                          in choices
                              .where(
                                (item) => '${item.city} ${item.region}'
                                    .toLowerCase()
                                    .contains(query),
                              )
                              .take(30))
                        ListTile(
                          title: Text(place.city ?? ''),
                          subtitle: Text(place.region ?? ''),
                          onTap: () => Navigator.pop(context, place),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      await _saveWeatherLocation(selected, automatic: false);
    }
  }

  Future<void> _loadWeather(
    LocationReading position, {
    bool retry = false,
  }) async {
    final request = ++_request;
    final same =
        position.latitude == _weatherLocation?.latitude &&
        position.longitude == _weatherLocation?.longitude &&
        position.country == _weatherLocation?.country &&
        position.city == _weatherLocation?.city &&
        position.region == _weatherLocation?.region;
    _weatherLocation = position;
    _lastAttempt = DateTime.now();
    setState(() {
      _locating = true;
      _weatherUnavailable = false;
      _city = position.city;
      if (!same) {
        _weather = null;
        _offset = null;
        _expired.clear();
        _lastSuccess = null;
        _photos = const [];
        _photoConditions = null;
        _details = const WeatherDetails();
      }
    });
    bool current() => mounted && request == _request;
    unawaited(
      widget.repository.localOffset(position, _now).then((offset) {
        if (current()) setState(() => _offset = offset);
      }),
    );
    var finished = false;
    if (_weather == null) {
      unawaited(widget.repository.cachedWeather(position).then<void>((cached) {
        if (current() && !finished && cached != null) {
          setState(() {
            _weather = cached;
            _lastSuccess = DateTime.now();
          });
        }
      }).onError<Object>((error, stack) {
        tech.event(Op.weather, source: Origin.cache, error: error, stack: stack);
      }));
    }
    final forecastJob = widget.repository.weather(position, retry: retry);
    unawaited(
      widget.repository.weatherDetails(position).then((details) {
        if (current()) setState(() => _details = details);
      }),
    );
    DailyForecast? forecast;
    try {
      forecast = await forecastJob;
    } on Object catch (error, stack) {
      tech.event(Op.weather, error: error, stack: stack);
    } finally {
      finished = forecast != null;
    }
    if (!current()) return;
    setState(() {
      _locating = false;
      if (forecast != null) _lastSuccess = DateTime.now();
      if (forecast != null ||
          _lastSuccess == null ||
          DateTime.now().difference(_lastSuccess!).inMinutes >= 120) {
        if (same && forecast != null) _expired.addAll(_weather?.expiry ?? {});
        _weather = forecast;
      }
      _weatherUnavailable = _weather == null;
    });
    if (_weather == null) return;
    final slot = _weatherSlot(_weather!);
    final conditions = [
      if (slot.night) 'night',
      switch (slot.scene) {
        design.WeatherScene.snow => 'snow',
        design.WeatherScene.storm || design.WeatherScene.rain => 'rain',
        design.WeatherScene.dusk => 'sunset',
        _ => '',
      },
    ].join(' ').trim();
    if (conditions == _photoConditions && _photos.isNotEmpty) return;
    final photos = await widget.repository.photos(
      position,
      conditions: conditions,
    );
    if (current()) {
      setState(() {
        _photoConditions = conditions;
        if (photos.isNotEmpty) _photos = photos;
      });
    }
  }

  Future<List<WeatherPhoto>> _morePhotos(int batch) async {
    final point = _weatherLocation;
    if (point == null) return const [];
    return widget.repository.photos(
      point,
      conditions: _photoConditions ?? '',
      batch: batch,
    );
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
      final tracks = await widget.briefings.latestForLocale(
        country: widget.settings.country,
        places: widget.settings.audioCities,
        province: widget.settings.regionLabel,
      );
      if (!mounted) return;
      if (tracks.isEmpty) {
        _message(
          'No recent briefing available. Choose News Briefs in Audio Sources.',
        );
      } else {
        _briefingIds = tracks.map((item) => item.id).toSet();
        await widget.audio.open(tracks);
      }
    } finally {
      if (mounted) setState(() => _briefingLoading = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  design.DailyWeatherSlot _weatherSlot(DailyForecast weather) {
    final condition = weather.condition.toLowerCase();
    final solar = solarDay(_weatherLocation!, _now);
    final rise = weather.sunrise ?? solar.rise;
    final sunset = weather.sunset ?? solar.set;
    final night = !(weather.isDaytime ?? solar.day);
    final dusk =
        !night &&
        sunset != null &&
        sunset.isAfter(_now) &&
        sunset.difference(_now).inMinutes <= 50;
    final scene = switch (condition) {
      _ when condition.contains('thunder') => design.WeatherScene.storm,
      _ when RegExp('snow|flurr|blizzard|sleet').hasMatch(condition) =>
        design.WeatherScene.snow,
      _ when RegExp('rain|drizzle|shower').hasMatch(condition) =>
        design.WeatherScene.rain,
      _ when RegExp('wind|gust|breez').hasMatch(condition) =>
        design.WeatherScene.wind,
      _ when dusk => design.WeatherScene.dusk,
      _ when RegExp('sunny|clear|fair').hasMatch(condition) =>
        night ? design.WeatherScene.night : design.WeatherScene.sunny,
      _ => design.WeatherScene.partlyCloudy,
    };
    final endedNotice = RegExp(
      r'\b(ended|cancelled|canceled|expired|lifted)\s*[.!]?$',
      caseSensitive: false,
    );
    return design.DailyWeatherSlot(
      locationLabel: _city ?? weather.label,
      region:
          widget.settings.regionLabel == _weatherLocation?.region &&
              widget.settings.region != null &&
              widget.settings.region != widget.settings.country
          ? widget.settings.region!.split('-').last
          : _weatherLocation?.region,
      utcOffset: _offset,
      point: _weatherLocation,
      orbit: widget.repository.orbit,
      ended:
          weather.alerts.where(endedNotice.hasMatch).firstOrNull ??
          {..._expired, ...weather.expiry}.entries
              .where(
                (e) =>
                    e.key.isNotEmpty &&
                    !e.value.isAfter(_now) &&
                    _now.difference(e.value).inHours < 4,
              )
              .map((e) => e.key)
              .firstOrNull,
      readings: weather.readings,
      details: _details,
      sunrise: rise,
      sunset: sunset,
      alerts: weather.alerts
          .where(
            (a) =>
                !endedNotice.hasMatch(a) &&
                (weather.expiry[a]?.isAfter(_now) ?? true),
          )
          .toList(),
      photos: _photos,
      morePhotos: _morePhotos,
      week: weather.week,
      temperature: weather.temperature,
      condition: weather.condition,
      attribution: weather.attribution,
      feelsLike: weather.feelsLike,
      high: weather.high,
      low: weather.low,
      scene: scene,
      night: night,
      dusk: dusk,
      hourly: [
        for (final h
            in weather.hourly.where((h) => h.time.isAfter(_now)).take(24))
          design.DailyHourSlot(
            time: h.time,
            temperature: h.temperature,
            precipitationChance: h.precipitation,
            isDaytime: h.isDaytime,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ReaderSettings prefs = widget.settings;

    final stories = widget.localStories.map((s) => s.lead).toList()
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    final weather = _weather;
    return FutureBuilder<DailyEditorial>(
      future: _content,
      builder: (context, editorial) {
        return ValueListenableBuilder<AudioSnapshot>(
          valueListenable: widget.audio.transport,
          builder: (context, state, child) {
            return Theme(
              data: quickiesTheme(
                prefs.darkReading ? Brightness.dark : Brightness.light,
              ),
              child: design.DailyCard(
                now: _now,
                showWeather: prefs.dailyEnabled('Weather'),
                weatherPrompt: _locating || prefs.savedLocation != null && !_weatherUnavailable
                    ? Text(prefs.city ?? prefs.regionLabel ?? 'Loading forecast…')
                    : Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    if (prefs.savedLocation case final LocationReading position
                        when _weatherUnavailable)
                      TextButton(
                        onPressed: () => _loadWeather(position, retry: true),
                        child: const Text('Retry forecast'),
                      ),
                    if (prefs.savedLocation == null && prefs.country == 'CA')
                      TextButton(
                        onPressed: _locating ? null : _chooseWeatherCity,
                        child: const Text('Choose city'),
                      ),
                    if (prefs.savedLocation == null)
                      TextButton(
                      onPressed: _locating ? null : _enableLocation,
                      child: const Text('Use device location'),
                    ),
                  ],
                ),
                data: design.DailyCardData(
                  dateLabel: dailyDateLabel(weather == null ? _now : _local),
                  greeting: dailyGreeting(_local),
                  regionLabel: prefs.regionLabel,
                  weather: weather == null
                      ? const design.DailyWeatherSlot()
                      : _weatherSlot(weather),
                  audioPlaying:
                      _briefingIds.contains(state.current?.id) && state.playing,
                  audioLoading: _briefingLoading,
                  events: [
                    if (prefs.dailyEnabled('Around you'))
                      for (final article in stories.take(40))
                        if (_localEvent(article.headline, _local))
                          design.DailyNewsSlot(
                            id: article.id,
                            headline: article.headline,
                          ),
                  ],
                  localStories: [
                    if (prefs.dailyEnabled('Around you'))
                      for (final story in stories.take(3))
                        design.DailyNewsSlot(
                          id: story.id,
                          headline: story.headline,
                        ),
                  ],
                  holidays: [
                    if (prefs.dailyEnabled('Holidays and festivals'))
                      for (final h in upcomingHolidays(_local, prefs.region))
                        design.DailyHolidaySlot(
                          icon: h.icon,
                          label: h.label,
                          date: h.date,
                          daysLeft: h.date
                              .difference(
                                DateTime(_local.year, _local.month, _local.day),
                              )
                              .inDays,
                        ),
                  ],
                  quote: prefs.dailyEnabled('Daily motivation')
                      ? editorial.data?.motivation
                      : null,
                ),
                onContinue: widget.onContinue,
                onStoryTap: (slot) =>
                    widget.onRead(stories.firstWhere((s) => s.id == slot.id)),
                onAudioTap: prefs.dailyEnabled('Audio briefing')
                    ? _briefing
                    : null,
              ),
            );
          },
        );
      },
    );
  }
}

bool _localEvent(String headline, DateTime date) {
  final text = headline.toLowerCase();
  if (!RegExp(
        r'\b(festival|concert|parade|market|fair|fireworks|carnival|marathon|exhibition)\b',
      ).hasMatch(text) ||
      RegExp('cancel|postpon|ended').hasMatch(text)) {
    return false;
  }
  const months = [
    'jan',
    'feb',
    'mar',
    'apr',
    'may',
    'jun',
    'jul',
    'aug',
    'sep',
    'oct',
    'nov',
    'dec',
  ];
  for (int i = 0; i <= 14; i++) {
    final day = DateTime.utc(date.year, date.month, date.day + i);
    if (RegExp(
          r'\b'
          '${months[day.month - 1]}'
          r'[a-z]*\.?\s+'
          '${day.day}'
          r'\b',
        ).hasMatch(text) &&
        !RegExp(r'\b20\d\d\b')
            .allMatches(text)
            .any((m) => m[0] != day.year.toString())) {
      return true;
    }
  }
  return false;
}
