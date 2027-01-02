import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/platform/platform_services.dart' show LocationReading;

import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/daily_repository.dart';

part 'insights.dart';

enum WeatherScene { partlyCloudy, storm, rain, snow, sunny, wind, dusk, night }

enum TimeOfDayBand { morning, afternoon, dusk, night }

class DailyHourSlot {
  const DailyHourSlot({
    this.time,
    this.temperature,
    this.precipitationChance,
    this.isDaytime,
  });

  final DateTime? time;
  final double? temperature;
  final int? precipitationChance;
  final bool? isDaytime;
}

class DailyWeatherSlot {
  const DailyWeatherSlot({
    this.locationLabel,
    this.point,
    this.orbit,
    this.ended,
    this.region,
    this.utcOffset,
    this.temperature,
    this.feelsLike,
    this.high,
    this.low,
    this.condition,
    this.attribution,
    this.readings = const WeatherReadings(),
    this.details = const WeatherDetails(),
    this.sunrise,
    this.sunset,
    this.alerts = const [],
    this.photos = const [],
    this.morePhotos,
    this.week = const [],
    this.night = false,
    this.dusk = false,
    this.scene = WeatherScene.partlyCloudy,
    this.hourly = const <DailyHourSlot>[],
  });

  final LocationReading? point;
  final Future<List<String>?> Function()? orbit;
  final String? ended;
  final String? locationLabel;
  bool get mist =>
      RegExp('fog|mist|haze', caseSensitive: false).hasMatch(condition ?? '');
  bool get clear =>
      !mist &&
      (scene == WeatherScene.night ||
          scene == WeatherScene.sunny ||
          scene == WeatherScene.dusk);
  bool get aurora =>
      details.kp != null &&
      point != null &&
      details.kp! >= math.max(3, (66 - point!.latitude.abs()) / 3);

  final String? region;
  final Duration? utcOffset;
  DateTime displayTime(DateTime instant) =>
      utcOffset == null ? instant.toLocal() : instant.toUtc().add(utcOffset!);
  final double? temperature;
  final double? feelsLike;
  final double? high;
  final double? low;
  final String? condition;
  final String? attribution;
  final WeatherReadings readings;
  final WeatherDetails details;
  final DateTime? sunrise, sunset;
  final List<String> alerts;
  final List<WeatherPhoto> photos;
  final List<WeatherDay> week;
  final Future<List<WeatherPhoto>> Function(int)? morePhotos;
  final bool night, dusk;
  final WeatherScene scene;
  final List<DailyHourSlot> hourly;
}

class DailyNewsSlot {
  const DailyNewsSlot({this.id, this.headline});
  final String? id;
  final String? headline;
}

class DailyHolidaySlot {
  const DailyHolidaySlot({this.icon, this.label, this.date, this.daysLeft});
  final String? icon;
  final String? label;
  final DateTime? date;
  final int? daysLeft;
}

class DailyCardData {
  const DailyCardData({
    this.dateLabel,
    this.greeting,
    this.regionLabel,
    this.weather = const DailyWeatherSlot(),
    this.audioPlaying = false,
    this.audioLoading = false,
    this.events = const [],
    this.localStories = const <DailyNewsSlot>[],
    this.holidays = const <DailyHolidaySlot>[],
    this.quote,
  });

  final String? dateLabel;
  final String? greeting;
  final String? regionLabel;
  final DailyWeatherSlot weather;
  final bool audioPlaying;
  final bool audioLoading;
  final List<DailyNewsSlot> events, localStories;
  final List<DailyHolidaySlot> holidays;
  final String? quote;
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    required this.isDark,
    this.radius = 24,
    this.padding = const EdgeInsets.all(14),
    super.key,
  });

  final Widget child;
  final bool isDark;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.11),
                const Color(0xFF141D30).withValues(alpha: 0.80),
                const Color(0xFF0C1220).withValues(alpha: 0.90),
              ]
            : [
                Colors.white.withValues(alpha: 0.78),
                Colors.white.withValues(alpha: 0.62),
                const Color(0xFFEFF5FC).withValues(alpha: 0.72),
              ],
      ),
      border: Border.all(
        color: isDark
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.90),
        width: 1.2,
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        padding: padding,
        decoration: decoration,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

class DailyCard extends StatelessWidget {
  const DailyCard({
    required this.data,
    required this.now,
    this.onAudioTap,
    this.onStoryTap,
    this.onContinue,
    required this.showWeather,
    required this.weatherPrompt,
    super.key,
  });

  final bool showWeather;
  final Widget weatherPrompt;
  final DailyCardData data;
  final DateTime now;
  final VoidCallback? onAudioTap;
  final ValueChanged<DailyNewsSlot>? onStoryTap;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dates = MaterialLocalizations.of(context);
    final primaryText = isDark ? Colors.white : const Color(0xFF0F172A);
    final mutedText = isDark
        ? const Color(0xFF9CA3AF)
        : const Color(0xFF475569);

    final ready = showWeather && data.weather.temperature != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: LayoutBuilder(
        builder: (context, bounds) {
          return NotificationListener<OverscrollNotification>(
            onNotification: (event) {
              if (event.depth == 0 &&
                  event.metrics.axis == Axis.vertical &&
                  event.overscroll > 0 &&
                  event.dragDetails != null &&
                  event.metrics.extentAfter == 0 &&
                  event.dragDetails!.delta.dy < -12) {
                onContinue?.call();
                return true;
              }
              return false;
            },
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ready) ...[
                    Theme(
                      data: quickiesTheme(Brightness.dark),
                      child: _GlassOverGlassWeatherCard(
                        weather: data.weather,
                        daily: data,
                        play: onAudioTap,
                        now: now,
                        viewportHeight: bounds.hasBoundedHeight
                            ? bounds.maxHeight
                            : bounds.maxWidth * 1.8,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Glance(data, now, onStoryTap),
                    const SizedBox(height: 12),
                  ],
                  GlassSurface(
                    isDark: isDark,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!ready) ...[
                          Text(
                            data.dateLabel ?? '',
                            style: TextStyle(color: mutedText, fontSize: 13),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            data.greeting ?? '',
                            style: TextStyle(
                              color: primaryText,
                              fontSize: 27,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (showWeather && !ready) weatherPrompt,
                          const SizedBox(height: 12),
                          if (onAudioTap != null) ...[
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: QuickiesColors.red,
                                child: Icon(
                                  data.audioPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  color: Colors.white,
                                ),
                              ),
                              title: Text(
                                data.audioPlaying
                                    ? 'Pause today’s news'
                                    : 'Listen to today’s news',
                                style: TextStyle(
                                  color: primaryText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                'Your daily audio briefing',
                                style: TextStyle(color: mutedText),
                              ),
                              trailing: data.audioLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(Icons.graphic_eq, color: mutedText),
                              onTap: onAudioTap,
                            ),
                            Divider(color: primaryText.withValues(alpha: 0.1)),
                          ],
                        ],
                        if (data.localStories.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Around you',
                                style: TextStyle(
                                  color: isDark
                                      ? const Color(0xffff9898)
                                      : const Color(0xffa71313),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  data.regionLabel ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: mutedText,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          for (final (int index, DailyNewsSlot story)
                              in data.localStories.indexed)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Text(
                                '0${index + 1}',
                                style: TextStyle(
                                  color: isDark
                                      ? const Color(0xffff9898)
                                      : const Color(0xffa71313),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              title: Text(
                                story.headline ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 14,
                                ),
                              ),
                              trailing: Icon(
                                Icons.chevron_right,
                                color: mutedText,
                              ),
                              onTap: onStoryTap == null
                                  ? null
                                  : () => onStoryTap!(story),
                            ),
                          Divider(color: primaryText.withValues(alpha: 0.1)),
                        ],
                        const SizedBox(height: 8),
                        for (final holiday in data.holidays)
                          ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            contentPadding: EdgeInsets.zero,
                            leading: Text(
                              holiday.icon ?? '',
                              style: const TextStyle(fontSize: 20),
                            ),
                            title: Text(
                              holiday.label ?? '',
                              style: TextStyle(
                                color: primaryText,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              holiday.date == null
                                  ? ''
                                  : dates.formatShortDate(holiday.date!),
                              style: TextStyle(color: mutedText, fontSize: 12),
                            ),
                            trailing: Text(
                              holiday.daysLeft == null
                                  ? ''
                                  : '${holiday.daysLeft} days',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF93C5FD)
                                    : const Color(0xFF1D4ED8),
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        if ((data.quote ?? '').isNotEmpty) ...[
                          const SizedBox(height: 28),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              data.quote!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontStyle: FontStyle.italic,
                                fontSize: 13.5,
                                height: 1.4,
                                color: primaryText.withValues(
                                  alpha: isDark ? 0.36 : 0.44,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onContinue != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.keyboard_arrow_up_rounded, color: mutedText, size: 21),
                          const SizedBox(width: 4),
                          Flexible(child: Text('Swipe up for your feed',
                            style: TextStyle(color: mutedText, fontSize: 13, fontWeight: FontWeight.w600))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GlassOverGlassWeatherCard extends StatefulWidget {
  const _GlassOverGlassWeatherCard({
    required this.weather,
    required this.viewportHeight,
    required this.daily,
    required this.play,
    required this.now,
  });

  final DailyWeatherSlot weather;
  final double viewportHeight;
  final DailyCardData daily;
  final VoidCallback? play;
  final DateTime now;

  @override
  State<_GlassOverGlassWeatherCard> createState() =>
      _GlassOverGlassWeatherCardState();
}

class _GlassOverGlassWeatherCardState extends State<_GlassOverGlassWeatherCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _expanded = false;
  bool _motion = false;
  String? _prefetched;
  String? _picked;
  int? _pickedInterval;
  int _batch = 0, _generation = 0;
  bool _loadingPhotos = false;
  final _extra = <WeatherPhoto>[];
  final _visited = <String>{};

  void _pick(WeatherPhoto p, int interval) {
    _picked = p.image;
    _pickedInterval = interval;
    _visited.add(p.image);
  }

  Future<void> _nextPhoto(
    List<WeatherPhoto> pool,
    int interval,
    WeatherPhoto? current,
  ) async {
    if (_loadingPhotos) return;
    if (_pickedInterval != interval) _visited.clear();
    if (current != null) _visited.add(current.image);
    final next = pool.where((p) => !_visited.contains(p.image)).firstOrNull;
    if (next != null) {
      setState(() => _pick(next, interval));
      return;
    }
    final fetch = widget.weather.morePhotos;
    final revision = _generation;
    setState(() => _loadingPhotos = true);
    try {
      if (fetch != null) {
        final incoming = await fetch(_batch = _batch % 16 + 1);
        if (!mounted || revision != _generation) return;
        final seen = [
          ...widget.weather.photos,
          ..._extra,
        ].map((p) => p.image).toSet();
        final fresh = _matchingPhotos(widget.weather, incoming)
            .where((p) => !_failedImages.contains(p.image) && seen.add(p.image))
            .toList();
        if (fresh.isNotEmpty) {
          _extra.addAll(fresh);
          if (_extra.length > 24) _extra.removeRange(0, _extra.length - 24);
          _pick(fresh.first, interval);
          return;
        }
      }
      _visited.clear();
      final fallback = pool.where((p) => p.image != current?.image).firstOrNull;
      if (fallback != null) {
        _pick(fallback, interval);
      } else {
        _photoNotice();
      }
    } catch (_) {
      if (mounted && revision == _generation) _photoNotice();
    } finally {
      if (mounted && revision == _generation) {
        setState(() => _loadingPhotos = false);
      }
    }
  }

  void _photoNotice() {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('No new local photo available right now.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  final _failedImages = <String>{};
  @override
  void didUpdateWidget(_GlassOverGlassWeatherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weather.locationLabel != widget.weather.locationLabel ||
        !listEquals(oldWidget.weather.photos, widget.weather.photos) ||
        oldWidget.weather.scene != widget.weather.scene ||
        oldWidget.weather.night != widget.weather.night) {
      _picked = null;
      _pickedInterval = null;
      _visited.clear();
      _generation++;
      _batch = 0;
      _loadingPhotos = false;
      _extra.clear();
      _failedImages.clear();
    }
  }

  void _photoFailed(WeatherPhoto failed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          (widget.weather.photos.contains(failed) || _extra.contains(failed)) &&
          _failedImages.add(failed.image)) {
        setState(() {});
      }
    });
  }

  ScrollPosition? _scroll;
  bool _inView = false;
  Size _viewSize = Size.zero;
  void _checkVisibility() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final viewport = _scroll?.context.notificationContext?.findRenderObject();
    final bounds = viewport is RenderBox && viewport.hasSize
        ? viewport.localToGlobal(Offset.zero) & viewport.size
        : Offset.zero & MediaQuery.sizeOf(context);
    final visible = (box.localToGlobal(Offset.zero) & box.size).overlaps(
      bounds,
    );
    if (_inView != visible) {
      _inView = visible;
      _syncMotion();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = MediaQuery.sizeOf(context);
    if (_viewSize != view) {
      _viewSize = view;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
    }
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_checkVisibility);
      _scroll = position;
      _scroll?.addListener(_checkVisibility);
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
    }
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncMotion();
  void _syncMotion() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (_motion &&
        _inView &&
        (state == null || state == AppLifecycleState.resumed)) {
      if (!_anim.isAnimating) _anim.repeat();
    } else {
      _anim.stop();
    }
  }

  late final AnimationController _anim;
  final ValueNotifier<Offset> _tilt = ValueNotifier<Offset>(Offset.zero);
  late final Listenable _weatherMotion = Listenable.merge([_anim, _tilt]);

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
      duration: const Duration(seconds: 7),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_checkVisibility);
    _anim.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _updateTilt(Offset local, Size size) {
    final dx = ((local.dx / size.width) - 0.5) * 2;
    final dy = ((local.dy / size.height) - 0.5) * 2;
    _tilt.value = Offset(dx.clamp(-1, 1), dy.clamp(-1, 1));
  }

  TimeOfDayBand _bandFor(DateTime now, WeatherScene scene) {
    if (widget.weather.night) return TimeOfDayBand.night;
    if (widget.weather.dusk) return TimeOfDayBand.dusk;
    return now.hour < 12 ? TimeOfDayBand.morning : TimeOfDayBand.afternoon;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.weather;
    final band = _bandFor(widget.now, w.scene);
    final night = band == TimeOfDayBand.night;
    final light = Theme.of(context).brightness == Brightness.light;
    final base = light
        ? const Color(0xffdce7f3)
        : night
        ? const Color(0xff102037)
        : switch (w.scene) {
            WeatherScene.sunny => const Color(0xff15578a),
            WeatherScene.dusk => const Color(0xff382f52),
            WeatherScene.snow => const Color(0xff365572),
            _ => const Color(0xff203d59),
          };
    final description = [
      if (w.condition?.isNotEmpty == true) w.condition!,
      if (w.feelsLike != null) 'Feels like ${w.feelsLike!.round()}°C',
    ].join(' · ');
    final range = [
      if (w.high != null) 'High ${w.high!.round()}°C',
      if (w.low != null) 'Low ${w.low!.round()}°C',
    ].join(' · ');
    final tiles = _readings(w, range);
    final pool = _matchingPhotos(w, [
      ...w.photos,
      ..._extra,
    ]).where((p) => !_failedImages.contains(p.image)).toList();
    final interval =
        widget.now.millisecondsSinceEpoch ~/
        const Duration(hours: 6).inMilliseconds;
    final selected = _pickedInterval == interval
        ? pool.indexWhere((p) => p.image == _picked)
        : -1;
    final photo = pool.isEmpty
        ? null
        : pool[selected < 0 ? 0 : selected];
    final next = pool
        .where(
          (p) =>
              p != photo &&
              (_pickedInterval != interval || !_visited.contains(p.image)),
        )
        .firstOrNull;
    if (next != null && _motion && _inView) {
      if (next.image != _prefetched) {
        _prefetched = next.image;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _motion && _inView && _prefetched == next.image) {
            unawaited(
              precacheImage(
                _CityPhoto.provider(context, next),
                context,
                onError: (_, _) {},
              ),
            );
          }
        });
      }
    }
    final daily = widget.daily;
    final region = w.region;
    final caption = [
      if (region != null &&
          region.isNotEmpty &&
          !(w.locationLabel ?? '').contains(region))
        region,
    ].join(' · ');
    final location = [w.locationLabel, if (caption.isNotEmpty) caption]
        .whereType<String>().join(', ');
    const locationStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    final height = math.min(widget.viewportHeight * .62, 570.0);
    return DefaultTextStyle(
      style: DefaultTextStyle.of(context).style
          .copyWith(color: Colors.white, fontSize: 13, height: 1.2),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Listener(
          onPointerDown: (event) {
            final box = context.findRenderObject();
            if (_motion && box is RenderBox) {
              _updateTilt(event.localPosition, box.size);
            }
          },
          onPointerUp: (_) => _tilt.value = Offset.zero,
          onPointerCancel: (_) => _tilt.value = Offset.zero,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: base)),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: math.max(315.0, height * .76),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _SceneBackdrop(scene: w.scene, night: night),
                              if (photo != null)
                                _CityPhoto(
                                  photo: photo,
                                  onError: () => _photoFailed(photo),
                                ),
                              if (photo != null && night)
                                const ColoredBox(color: Color(0x62011532)),
                            ],
                          ),
                        ),
                        RepaintBoundary(
                          child: CustomPaint(
                            painter: _WeatherFxPainter(
                              weather: w,
                              now: widget.now,
                              scene: w.scene,
                              band: band,
                              animation: _anim,
                              tiltPosition: _tilt,
                              motion: _weatherMotion,
                            ),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, .32, .53, .7, 1],
                              colors: [
                                const Color(0xae08121f),
                                const Color(0x54091727),
                                night
                                    ? const Color(0x33061628)
                                    : Colors.transparent,
                                light
                                    ? const Color(0xa0102037)
                                    : base.withValues(alpha: .42),
                                base,
                              ],
                            ),
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(-.88, -.36),
                              radius: .75,
                              colors: [Color(0x99061525), Colors.transparent],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 13, 13, 10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (daily.greeting != null)
                                      Text(
                                        daily.greeting!,
                                        style: const TextStyle(
                                          fontSize: 21,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    if (daily.dateLabel case final date?)
                                      Text(
                                        date,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    Text(
                                      location,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: locationStyle,
                                    ),
                                  ],
                                ),
                              ),

                              IconButton(
                                tooltip: 'Next local photo',
                                color: Colors.white,
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black38,
                                ),
                                icon: _loadingPhotos
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.refresh_rounded,
                                        size: 20,
                                      ),
                                onPressed: _loadingPhotos
                                    ? null
                                    : () => _nextPhoto(pool, interval, photo),
                              ),
                            ],
                          ),
                          for (final alert in w.alerts)
                            Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: _WeatherAlert(alert),
                            ),
                          const SizedBox(height: 13),
                          Row(
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${w.temperature!.round()}°C',
                                    style: const TextStyle(
                                      fontSize: 48,
                                      fontWeight: FontWeight.w800,
                                      height: 1,
                                      letterSpacing: -2,
                                      shadows: [
                                        Shadow(
                                          blurRadius: 12,
                                          color: Colors.black38,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (widget.play != null)
                                Flexible(
                                  flex: 2,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: FilledButton.icon(
                                        label: Text(
                                          daily.audioPlaying
                                              ? 'Pause news'
                                              : 'Play latest news',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          backgroundColor: QuickiesColors.red,
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: daily.audioLoading
                                            ? const SizedBox.square(
                                                dimension: 15,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : Icon(
                                                daily.audioPlaying
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                              ),
                                        onPressed: daily.audioLoading
                                            ? null
                                            : widget.play,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          if (description.isNotEmpty)
                            Text(
                              description,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                shadows: [
                                  Shadow(color: Colors.black87, blurRadius: 5),
                                ],
                              ),
                            ),
                          const SizedBox(height: 12),
                          _RainNowPanel(weather: w),
                          const SizedBox(height: 12),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (w.hourly.isNotEmpty)
                            _WeatherGlass(child: _HourlyStrip(w)),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(child: tiles[tiles.length - 2]),
                              const SizedBox(width: 7),
                              Expanded(child: tiles.last),
                            ],
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _expanded = !_expanded),
                            icon: Icon(
                              _expanded ? Icons.expand_less : Icons.expand_more,
                              color: Colors.white,
                            ),
                            label: Text(
                              _expanded
                                  ? 'Hide details'
                                  : 'Weather details & forecast',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          if (_expanded) ...[
                            for (var i = 0; i < tiles.length - 2; i += 2)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(child: tiles[i]),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: i + 1 < tiles.length - 2
                                            ? tiles[i + 1]
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (w.week.length >= 3) ...[
                              const SizedBox(height: 6),
                              _WeatherGlass(
                                child: Column(
                                  children: [
                                    for (final day in w.week)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 3,
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 42,
                                              child: Text(day.day),
                                            ),
                                            Icon(
                                              _symbol(day.condition),
                                              size: 18,
                                              color: const Color(0xffb7ddff),
                                            ),
                                            const SizedBox(width: 7),
                                            Expanded(
                                              child: Text(
                                                day.condition,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (day.high != null)
                                              Text(' ↑ ${day.high}°'),
                                            if (day.low != null)
                                              Text('  ↓ ${day.low}°'),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                          if (_expanded && w.details.tides.isNotEmpty)
                            Text(
                              '${w.details.tides.first.station} · ${w.point?.country == 'CA' ? 'Chart datum' : 'MLLW'} · Not for navigation',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11),
                            ),
                          if (_expanded && (w.attribution != null || photo != null)) ...[
                            const SizedBox(height: 7),
                            _Credits(weather: w, photo: photo),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0x45ffffff)),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _readings(DailyWeatherSlot w, String range) {
    final r = w.readings;
    final d = w.details;
    final rise = w.sunrise;
    final set = w.sunset;
    final daylight = rise != null && set != null ? set.difference(rise) : null;
    final light = Theme.of(context).brightness == Brightness.light;
    const mint = Color(0xff84efca);
    const gold = Color(0xffffd783);
    const ice = Color(0xff91daff);
    const lilac = Color(0xffd4bbff);
    Widget tile(IconData icon, Color color, String label, String value) =>
        GestureDetector(
          onTap: label == 'Tonight’s Sky' ? () => _sky(context, w) : null,
          child: _WeatherGlass(
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: light ? const Color(0xff25587f) : color,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(value, style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    String time(DateTime instant) =>
        TimeOfDay.fromDateTime(w.displayTime(instant)).format(context);
    return [
      if (r.wind != null || r.gust != null)
        tile(
          Icons.air_rounded,
          ice,
          'Wind',
          [
            if (r.wind != null) '${r.wind!.round()} km/h',
            if (r.gust != null) 'Gusts ${r.gust!.round()} km/h',
          ].join(' · '),
        ),
      if (d.aqhi case final int a)
        tile(
          Icons.eco_outlined,
          a <= 3 ? mint : gold,
          'AQHI',
          '${a > 10 ? "10+" : a} · ${a <= 3
              ? "Low"
              : a <= 6
              ? "Moderate"
              : a <= 10
              ? "High"
              : "Very high"}',
        ),
      if (r.humidity != null)
        tile(
          Icons.water_drop_outlined,
          ice,
          'Humidity',
          '${r.humidity!.round()}%',
        ),
      if (r.uv != null)
        tile(
          Icons.wb_sunny_outlined,
          gold,
          'UV forecast',
          r.uv!.round().toString(),
        ),
      if (rise != null && set != null)
        tile(
          Icons.wb_twilight,
          gold,
          'Sunrise · Sunset',
          '${time(rise)} · ${time(set)}',
        )
      else if (rise != null)
        tile(Icons.wb_twilight, gold, 'Sunrise', time(rise))
      else if (set != null)
        tile(Icons.nights_stay_outlined, lilac, 'Sunset', time(set)),
      if (daylight != null && !daylight.isNegative)
        tile(
          Icons.light_mode_outlined,
          gold,
          'Daylight',
          '${daylight.inHours}h ${daylight.inMinutes % 60}m',
        ),
      if (d.kp != null || range.isNotEmpty)
        tile(Icons.dark_mode_outlined, lilac, 'Moon', moonPhase(widget.now)),
      if (r.pressure != null)
        tile(
          Icons.speed_outlined,
          ice,
          'Pressure',
          '${r.pressure!.round()} hPa',
        ),
      if (r.visibility != null)
        tile(
          Icons.visibility_outlined,
          ice,
          'Visibility',
          '${r.visibility!.toStringAsFixed(1)} km',
        ),
      for (final tide in d.tides.where((t) => t.time.isAfter(widget.now)))
        tile(
          Icons.waves_rounded,
          ice,
          tide.high ? 'High tide' : 'Low tide',
          '${time(tide.time)} · ${tide.meters.toStringAsFixed(1)} m',
        ),
      if (d.quake case final quake?)
        tile(
          Icons.show_chart_rounded,
          gold,
          'Quake · past 24h',
          'M${quake.magnitude.toStringAsFixed(1)} · ${quake.km} km',
        ),
      if (d.kp != null)
        tile(
          Icons.public_rounded,
          mint,
          'Geomagnetic',
          '${d.kp! < 4
              ? "Quiet"
              : d.kp! < 5
              ? "Active"
              : "Storm"} · Kp ${d.kp!.toStringAsFixed(1)}',
        ),
      if (range.isNotEmpty)
        tile(Icons.thermostat_rounded, gold, 'Today', range)
      else if (d.kp == null)
        tile(Icons.dark_mode_outlined, lilac, 'Moon', moonPhase(widget.now)),
      tile(
        Icons.auto_awesome_rounded,
        ice,
        'Tonight’s Sky',
        'Explore sky map ›',
      ),
    ];
  }
}

class _RainNowPanel extends StatefulWidget {
  const _RainNowPanel({required this.weather});
  final DailyWeatherSlot weather;
  @override
  State<_RainNowPanel> createState() => _RainNowPanelState();
}

class _RainNowPanelState extends State<_RainNowPanel> {
  int _index = 0;
  bool _playing = false;
  Timer? _timer;

  String _label(DailyHourSlot h) {
    final t = h.time;
    if (t == null) return '';
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$hour ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  List<DailyHourSlot> get _hours => widget.weather.hourly.take(6).toList();

  void _toggle() {
    if (_hours.isEmpty) return;
    setState(() => _playing = !_playing);
    _timer?.cancel();
    if (_playing) {
      _timer = Timer.periodic(const Duration(milliseconds: 900), (_) {
        if (!mounted) return;
        setState(() => _index = (_index + 1) % _hours.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hours = _hours;
    if (hours.isEmpty) return const SizedBox.shrink();
    final selected = hours[_index.clamp(0, hours.length - 1)];
    final chance = selected.precipitationChance ?? 0;
    final wet = chance >= 40;
    final firstWet = hours.indexWhere((h) => (h.precipitationChance ?? 0) >= 40);
    final headline = wet
        ? 'Rain likely at ${_label(selected)}'
        : firstWet > 0
        ? 'Dry until ${_label(hours[firstWet])}'
        : 'No rain in next ${hours.length} hours';
    final advice = wet
        ? 'Take umbrella. Leave after this hour if you can.'
        : firstWet > 0
        ? 'Best time to go out is before ${_label(hours[firstWet])}.'
        : 'Good time to go out. No umbrella needed.';
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .28),
            border: Border.all(color: Colors.white.withValues(alpha: .22)),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    wet ? Icons.umbrella_rounded : Icons.wb_sunny_rounded,
                    color: wet ? const Color(0xff8fd3ff) : const Color(0xffffd166),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      headline,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.05),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: _playing ? 'Pause rain timeline' : 'Play rain timeline',
                    onPressed: _toggle,
                    style: IconButton.styleFrom(backgroundColor: QuickiesColors.red),
                    icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(advice, style: const TextStyle(fontSize: 13, color: Color(0xd9ffffff))),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var i = 0; i < hours.length; i++)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _index = i),
                        child: Column(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              height: 34,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: ((hours[i].precipitationChance ?? 0) / 100).clamp(.08, 1),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: i == _index
                                        ? const Color(0xff57b6ff)
                                        : Colors.white.withValues(alpha: .28),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(_label(hours[i]), maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: i == _index ? FontWeight.w800 : FontWeight.w500)),
                            Text('${hours[i].precipitationChance ?? 0}%', style: const TextStyle(fontSize: 10, color: Color(0xffb7ddff))),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SceneBackdrop extends StatelessWidget {
  const _SceneBackdrop({required this.scene, required this.night});
  final WeatherScene scene;
  final bool night;
  @override
  Widget build(BuildContext context) {
    // Select one square in the original two-by-two scene atlas. Overscan
    // keeps adjacent pixels outside the clip even at fractional scales.
    final tile = switch (scene) {
      WeatherScene.rain || WeatherScene.storm => Alignment.bottomRight,
      WeatherScene.snow when !night => Alignment.bottomLeft,
      _ => night ? Alignment.topLeft : Alignment.topRight,
    };
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) {
          final side = math.max(box.maxWidth, box.maxHeight);
          return OverflowBox(
            alignment: Alignment(
              tile == Alignment.topLeft
                  ? -(box.maxWidth + .012 * side) / (side * 2.02 - box.maxWidth)
                  : tile.x < 0
                  ? -.998
                  : .998,
              tile.y < 0 ? -.998 : .998,
            ),
            minWidth: side * 2.02,
            maxWidth: side * 2.02,
            minHeight: side * 2.02,
            maxHeight: side * 2.02,
            child: Image.asset(
              'assets/daily/weather-scenes.png',
              fit: BoxFit.fill,
              excludeFromSemantics: true,
            ),
          );
        },
      ),
    );
  }
}

class _WeatherAlert extends StatelessWidget {
  const _WeatherAlert(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final level = text.toLowerCase();
    final accent = level.startsWith('red')
        ? const Color(0xffff9695)
        : level.startsWith('orange')
        ? const Color(0xffffb36d)
        : const Color(0xffffd577);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withValues(alpha: .65)),
        color: Color.alphaBlend(
          accent.withValues(alpha: .2),
          const Color(0xcd100c0a),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_rounded, size: 17, color: accent),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: accent,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeatherGlass extends StatelessWidget {
  const _WeatherGlass({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0x40ffffff), width: .8),
      gradient: Theme.of(context).brightness == Brightness.light
          ? const LinearGradient(colors: [Color(0xf0ffffff), Color(0xeaf2f7ff)])
          : const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x93435972), Color(0x9f203043)],
            ),
    ),
    child: DefaultTextStyle.merge(
      style: TextStyle(
        color: Theme.of(context).brightness == Brightness.light
            ? const Color(0xff142d47)
            : Colors.white,
      ),
      child: child,
    ),
  );
}

List<WeatherPhoto> _matchingPhotos(
  DailyWeatherSlot weather,
  List<WeatherPhoto> candidates,
) {
  final night = RegExp(
    'night|twilight|dusk|evening|moonlight|after dark|blue hour|after sunset|at sunset|city lights',
  );
  final precipitation = RegExp('snow|blizzard|rain|storm');
  final match = switch (weather.scene) {
    WeatherScene.snow => RegExp('snow|blizzard|winter'),
    WeatherScene.storm || WeatherScene.rain => RegExp('rain|storm|shower'),
    WeatherScene.dusk => RegExp('sunset|dusk|twilight'),
    _ => null,
  };
  bool matches(WeatherPhoto p) {
    final name = p.title.toLowerCase();
    if (!weather.dusk && night.hasMatch(name) != weather.night) return false;
    return match?.hasMatch(name) ?? !precipitation.hasMatch(name);
  }

  return [
    ...candidates.where(matches),
    ...candidates.where((p) => !matches(p)),
  ];
}

class _CityPhoto extends StatelessWidget {
  const _CityPhoto({required this.photo, required this.onError});
  final VoidCallback onError;
  final WeatherPhoto photo;
  static final _cache = CacheManager(
    Config(
      'quickies-city-scenes',
      stalePeriod: const Duration(days: 14),
      maxNrOfCacheObjects: 30,
    ),
  );

  static ImageProvider provider(BuildContext context, WeatherPhoto photo) {
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(640, 1920);
    return ResizeImage(
      CachedNetworkImageProvider(
        photo.image,
        cacheManager: _cache,
        headers: const {
          'User-Agent': 'Quickies/2.1 (+https://quickies.online)',
        },
      ),
      width: 1920,
      height: width,
      policy: ResizeImagePolicy.fit,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      image: provider(context, photo),
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) {
        onError();
        return const SizedBox.shrink();
      },
    );
  }
}

class _Credits extends StatelessWidget {
  const _Credits({required this.weather, required this.photo});
  final DailyWeatherSlot weather;
  final WeatherPhoto? photo;

  @override
  Widget build(BuildContext context) {
    final d = weather.details;
    final met = weather.attribution?.startsWith('MET Norway') == true;
    Widget link(String label, String url) => Semantics(
      link: true,
      child: GestureDetector(
        onTap: () => unawaited(
          launchUrl(
            Uri.parse(url),
            mode: LaunchMode.externalApplication,
          ).onError<Object>((_, _) => false),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xff8bd4ff), height: 2.5, fontSize: 11),
        ),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
              if (weather.attribution case final source?)
                if (met)
                  link(source, 'https://creativecommons.org/licenses/by/4.0/')
                else
                  source.startsWith('Environment')
                      ? link('ECCC', 'https://weather.gc.ca/')
                      : link('NWS', 'https://www.weather.gov/'),
              if (d.tides.isNotEmpty && weather.point?.country == 'CA')
                link('CHS', 'https://www.tides.gc.ca/'),
              if (weather.point?.country == 'CA')
                link(
                  'Licence',
                  'https://open.canada.ca/en/open-government-licence-canada',
                ),
              if (d.kp != null ||
                  d.tides.isNotEmpty && weather.point?.country == 'US')
                link('NOAA', 'https://www.swpc.noaa.gov/'),
              if (d.quake != null) link('USGS', 'https://earthquake.usgs.gov/'),
          if (photo case final p?) ...[
            Tooltip(
              message: '${p.artist.isEmpty ? "Photo credit" : p.artist} · ${p.license} · Cropped',
              child: link('Photo', p.page),
            ),
            if (p.license.startsWith('CC BY') && p.terms.isNotEmpty)
              link('Photo licence', p.terms),
          ],
        ],
      ),
    );
  }
}

class _HourlyStrip extends StatelessWidget {
  const _HourlyStrip(this.weather);
  final DailyWeatherSlot weather;
  List<DailyHourSlot> get hours => weather.hourly.take(4).toList();

  @override
  Widget build(BuildContext context) {
    Widget row(Widget Function(DailyHourSlot) label) => Row(
      children: [
        for (final h in hours)
          Expanded(
            child: Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: label(h)),
            ),
          ),
      ],
    );
    return Column(
      children: [
        row(
          (h) => Text(
            h.time == null
                ? ''
                : TimeOfDay.fromDateTime(weather.displayTime(h.time!))
                      .format(context),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        if (hours.any((h) => h.precipitationChance != null))
          row(
            (h) => h.precipitationChance == null
                ? const SizedBox.shrink()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.water_drop_rounded,
                        size: 11,
                        color: Color(0xff368cc4),
                      ),
                      Text(
                        '${h.precipitationChance}%',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
          ),
        if (hours.length > 1 && hours.every((h) => h.temperature != null))
          SizedBox(
            width: double.infinity,
            height: 23,
            child: CustomPaint(
              painter: _Trend([for (final h in hours) h.temperature!]),
            ),
          ),
        row(
          (h) => Text(
            h.temperature == null ? '' : '${h.temperature!.round()}°',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _Trend extends CustomPainter {
  const _Trend(this.values);
  final List<double> values;
  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce(math.min);
    final span = values.reduce(math.max) - low;
    final points = [
      for (final (i, value) in values.indexed)
        Offset(
          (i + .5) * size.width / values.length,
          span == 0
              ? size.height / 2
              : size.height - 6 - (value - low) * (size.height - 12) / span,
        ),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = const LinearGradient(
          colors: [Color(0xff86dafa), Color(0xff88f3d7), Color(0xffffda94)],
        ).createShader(Offset.zero & size),
    );
    final dot = Paint()..color = Colors.white;
    for (final point in points) {
      canvas.drawCircle(point, 3, dot);
    }
  }

  @override
  bool shouldRepaint(_Trend oldDelegate) =>
      !listEquals(values, oldDelegate.values);
}

class _WeatherFxPainter extends CustomPainter {
  final DailyWeatherSlot weather;
  final DateTime now;
  _WeatherFxPainter({
    required this.weather,
    required this.now,
    required this.scene,
    required this.band,
    required this.animation,
    required this.tiltPosition,
    required Listenable motion,
  }) : super(repaint: motion);

  final WeatherScene scene;
  final TimeOfDayBand band;
  final Animation<double> animation;
  final ValueNotifier<Offset> tiltPosition;
  static final Paint _dropPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.32)
    ..style = PaintingStyle.fill;

  static final Paint _snowPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.72);

  static final Paint _windPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.28)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;

  static final Paint _starPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.65);

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    final tilt = tiltPosition.value;
    final rect = Offset.zero & size;
    _atmosphere(canvas, size, weather, now, progress);
    if (band == TimeOfDayBand.night && weather.clear) {
      for (var i = 0; i < 38; i++) {
        canvas.drawCircle(
          Offset(i * 53.0 % size.width, i * 23.0 % (size.height * .65)),
          1.4 + math.sin(progress * 2 * math.pi + i) * .6,
          _starPaint,
        );
      }
    }
    if (!weather.mist &&
        (scene == WeatherScene.partlyCloudy || scene == WeatherScene.storm)) {
      final cloud = Paint()..color = Colors.white.withValues(alpha: .055);
      for (var i = 0; i < 3; i++) {
        final x =
            (progress * (size.width + 120) / 3 + i * (size.width + 120) / 3) %
                (size.width + 120) -
            60;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, 30 + i * 16.0),
            width: 104,
            height: 26,
          ),
          cloud,
        );
        canvas.drawCircle(Offset(x + 7, 22 + i * 16.0), 21, cloud);
      }
    }
    if (scene == WeatherScene.storm && progress < .13) {
      final bolt = Path()
        ..moveTo(size.width * .68, 18)
        ..relativeLineTo(-16, 29)
        ..relativeLineTo(14, 0)
        ..relativeLineTo(-7, 23)
        ..relativeLineTo(23, -32)
        ..relativeLineTo(-14, 0)
        ..close();
      canvas.drawPath(
        bolt,
        Paint()
          ..color = Colors.white.withValues(
            alpha: .65 * math.sin(progress / .13 * math.pi),
          ),
      );
    }
    if (scene == WeatherScene.rain || scene == WeatherScene.storm) {
      final mist = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF93C5FD).withValues(alpha: 0.18),
            Colors.transparent,
          ],
        ).createShader(rect);
      canvas.drawRect(rect, mist);

      for (var i = 0; i < 34; i++) {
        final seed = i * 47.0;
        final x = ((seed + tilt.dx * 18) % (size.width + 20)) - 10;
        final y =
            ((seed * 1.7 + progress * (size.height + 20) * 5) %
                (size.height + 20)) -
            10;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, y), width: 2.2, height: 8.5),
            const Radius.circular(2),
          ),
          _dropPaint,
        );
      }
    } else if (scene == WeatherScene.snow) {
      for (var i = 0; i < 46; i++) {
        final seed = i * 29.0;
        final drift = math.sin(progress * math.pi * 2 + i) * 10 + tilt.dx * 16;
        final x = ((seed + drift) % size.width + size.width) % size.width;
        final y =
            (seed * 2.3 + progress * size.height * (1 + i % 2)) % size.height;
        canvas.drawCircle(Offset(x, y), (i % 3) * 0.8 + 1.4, _snowPaint);
      }
    } else if (scene == WeatherScene.wind) {
      for (var i = 0; i < 5; i++) {
        final y = size.height * (0.18 + i * 0.14);
        final startX =
            ((progress * (size.width + 120) + i * 60) % (size.width + 120)) -
            120;
        canvas.drawLine(
          Offset(startX, y),
          Offset(startX + 76, y - 4),
          _windPaint,
        );
      }
    } else if (scene == WeatherScene.sunny || band == TimeOfDayBand.dusk) {
      final center = Offset(size.width * .81 + tilt.dx * 12, size.height * .14);
      final radius = 78 + math.sin(progress * math.pi * 2) * 16;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0x70ffefbf), Color(0x00fff5cc)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherFxPainter old) =>
      old.weather != weather ||
      old.scene != scene ||
      old.band != band ||
      old.animation != animation ||
      old.tiltPosition != tiltPosition;
}
