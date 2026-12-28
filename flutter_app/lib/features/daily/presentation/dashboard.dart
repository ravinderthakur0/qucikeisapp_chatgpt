import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/daily_repository.dart';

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
    this.night = false,
    this.dusk = false,
    this.scene = WeatherScene.partlyCloudy,
    this.hourly = const <DailyHourSlot>[],
  });

  final String? locationLabel;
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
  final List<DailyNewsSlot> localStories;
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
                    _GlassOverGlassWeatherCard(
                      weather: data.weather,
                      daily: data,
                      play: onAudioTap,
                      now: now,
                      viewportHeight: bounds.hasBoundedHeight
                          ? bounds.maxHeight
                          : bounds.maxWidth * 1.8,
                    ),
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
                                style: const TextStyle(
                                  color: Color(0xFFA71313),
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
                                style: const TextStyle(
                                  color: QuickiesColors.red,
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
  bool _motion = false;
  int _photoIndex = 0;
  final _failedImages = <String>{};
  @override
  void didUpdateWidget(_GlassOverGlassWeatherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weather.photos != widget.weather.photos ||
        oldWidget.weather.scene != widget.weather.scene ||
        oldWidget.weather.night != widget.weather.night) {
      _photoIndex = 0;
      _failedImages.clear();
    }
  }

  void _photoFailed(WeatherPhoto failed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.weather.photos.contains(failed) &&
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
    final base = night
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
    final tiles = _readings(w);
    final pool = _matchingPhotos(w)
        .where((p) => !_failedImages.contains(p.image))
        .toList();
    final interval =
        widget.now.millisecondsSinceEpoch ~/
        const Duration(hours: 6).inMilliseconds;
    final photo = pool.isEmpty || _failedImages.length >= 2
        ? null
        : pool[(interval + _photoIndex) % pool.length];
    final daily = widget.daily;
    final provider = switch (w.attribution) {
      'Environment and Climate Change Canada' => 'ECCC',
      'National Weather Service' => 'NWS',
      null => '',
      _ => 'MET Norway',
    };
    final region = w.region;
    final caption = [
      if (region != null &&
          region.isNotEmpty &&
          !(w.locationLabel ?? '').contains(region))
        region,
      if (provider.isNotEmpty) provider,
    ].join(' · ');
    final height = math.min(widget.viewportHeight, 900.0);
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
                child: FractionallySizedBox(
                  heightFactor: .76,
                  alignment: Alignment.topCenter,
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
                              base.withValues(alpha: .42),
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
                                    Wrap(
                                      spacing: 5,
                                      children: [
                                        if (daily.greeting != null)
                                          Text(
                                            daily.greeting!,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        if (daily.dateLabel != null)
                                          Text(
                                            daily.dateLabel!,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.location_on_rounded,
                                          color: Color(0xffe7f1ff),
                                          size: 18,
                                        ),
                                        const SizedBox(width: 3),
                                        Expanded(
                                          child: Text(
                                            w.locationLabel ?? '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (pool.length > 1 && photo != null)
                                IconButton(
                                  tooltip: 'Next local photo',
                                  color: Colors.white,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black38,
                                  ),
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () =>
                                      setState(() => _photoIndex++),
                                ),
                              if (widget.play != null)
                                IconButton(
                                  tooltip: daily.audioPlaying
                                      ? 'Pause news'
                                      : 'Play news',
                                  style: IconButton.styleFrom(
                                    backgroundColor: QuickiesColors.red,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: daily.audioLoading
                                      ? const SizedBox.square(
                                          dimension: 15,
                                          child: CircularProgressIndicator(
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
                            ],
                          ),
                          if (caption.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                caption,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xffdde9fc),
                                ),
                              ),
                            ),
                          for (final alert in w.alerts)
                            Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: _WeatherAlert(alert),
                            ),
                          const SizedBox(height: 13),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${w.temperature!.round()}°C',
                              style: const TextStyle(
                                fontSize: 54,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                letterSpacing: -2,
                                shadows: [
                                  Shadow(blurRadius: 12, color: Colors.black38),
                                ],
                              ),
                            ),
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
                          if (range.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                range,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xffe3edf9),
                                  shadows: [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 5,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < tiles.length; i += 2)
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
                                      child: i + 1 < tiles.length
                                          ? tiles[i + 1]
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (w.hourly.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: _WeatherGlass(child: _HourlyStrip(w)),
                            ),
                          if (w.attribution != null || photo != null) ...[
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

  List<Widget> _readings(DailyWeatherSlot w) {
    final r = w.readings;
    final d = w.details;
    final rise = w.sunrise;
    final set = w.sunset;
    final daylight = rise != null && set != null ? set.difference(rise) : null;
    const mint = Color(0xff84efca);
    const gold = Color(0xffffd783);
    const ice = Color(0xff91daff);
    const lilac = Color(0xffd4bbff);
    Widget tile(IconData icon, Color color, String label, String value) =>
        _WeatherEffect(
          icon: icon,
          animation: _anim,
          weather: w,
          now: widget.now,
          child: _WeatherGlass(
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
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
                      Text(
                        value,
                        style: const TextStyle(
                          color: Color(0xffdbe6f6),
                          fontSize: 11,
                        ),
                      ),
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
      if (d.quake case final quake?)
        tile(
          Icons.show_chart_rounded,
          gold,
          'Quake · past 24h',
          'M${quake.magnitude.toStringAsFixed(1)} · ${quake.km} km',
        ),
    ];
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

class _WeatherEffect extends StatefulWidget {
  const _WeatherEffect({
    required this.icon,
    required this.animation,
    required this.weather,
    required this.now,
    required this.child,
  });
  final IconData icon;
  final Animation<double> animation;
  final DailyWeatherSlot weather;
  final DateTime now;
  final Widget child;
  @override
  State<_WeatherEffect> createState() => _WeatherEffectState();
}

class _WeatherEffectState extends State<_WeatherEffect> {
  double? started;
  Timer? reset;
  @override
  void dispose() {
    reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = widget.icon;
    final w = widget.weather;
    final wind = icon == Icons.air_rounded;
    if (!wind &&
        !const [
          Icons.water_drop_outlined,
          Icons.wb_twilight,
          Icons.light_mode_outlined,
          Icons.dark_mode_outlined,
          Icons.speed_outlined,
          Icons.public_rounded,
        ].contains(icon)) {
      return widget.child;
    }
    final effect = Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ReadingPainter(
                  icon,
                  widget.animation,
                  w,
                  widget.now,
                  started,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (wind) return effect;
    return GestureDetector(
      onTap: () {
        setState(() => started = widget.animation.value);
        reset?.cancel();
        reset = Timer(const Duration(milliseconds: 1450), () {
          if (mounted && started != null) setState(() => started = null);
        });
      },
      child: effect,
    );
  }
}

class _ReadingPainter extends CustomPainter {
  _ReadingPainter(this.icon, this.clock, this.weather, this.now, this.start)
    : super(repaint: icon == Icons.air_rounded || start != null ? clock : null);
  final IconData icon;
  final Animation<double> clock;
  final DailyWeatherSlot weather;
  final DateTime now;
  final double? start;
  @override
  void paint(Canvas canvas, Size size) {
    final progress = start == null
        ? 0.0
        : ((clock.value - start!) % 1 * 5).clamp(0.0, 1.0);
    final pulse = math.sin(progress * math.pi);
    final paint = Paint()
      ..color = const Color(0xaa98ddff)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final x = size.width - 17;
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
    );
    if (icon == Icons.air_rounded) {
      final speed = weather.readings.wind ?? weather.readings.gust ?? 0;
      if (speed <= 0) return;
      for (var i = 0; i < 3; i++) {
        final dx =
            x -
            21 +
            ((clock.value * (1 + speed ~/ 6).clamp(1, 12) + i * .32) % 1) * 34;
        final p = Offset(dx, 10 + i * 4.0);
        canvas.drawLine(p, p + Offset(6 + i * 2.0, 0), paint);
      }
    } else if (icon == Icons.water_drop_outlined) {
      final frost = (weather.readings.humidity ?? 0).clamp(0, 100) / 100;
      paint.shader = RadialGradient(
        radius: .72,
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: .36 * frost * (1 - pulse)),
        ],
      ).createShader(Offset.zero & size);
      canvas.drawRect(Offset.zero & size, paint);
    } else if (icon == Icons.speed_outlined) {
      final center = Offset(x, 17);
      paint.style = PaintingStyle.stroke;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 8),
        math.pi,
        math.pi,
        false,
        paint,
      );
      final v = ((weather.readings.pressure ?? 1013) - 960) / 100;
      canvas.drawLine(
        center,
        center +
            Offset.fromDirection(math.pi * (1 + v.clamp(0, 1)) + pulse * .5, 6),
        paint,
      );
    } else if (icon == Icons.public_rounded) {
      final kp = weather.details.kp ?? 0;
      paint.color = const Color(0xff83efc9).withValues(alpha: .3 + .5 * pulse);
      for (var i = 0; i < 9; i++) {
        final bottom = Offset(x - 10 + i * 2.4, 18);
        canvas.drawLine(
          bottom,
          bottom - Offset(0, i < kp ? 6 + pulse * 4 : 1),
          paint,
        );
      }
    } else if (icon == Icons.dark_mode_outlined) {
      final phase =
          now.difference(DateTime.utc(2000, 1, 6, 18, 14)).inSeconds /
          86400 %
          29.530588853 /
          29.530588853;
      final center = Offset(x, 13);
      final radius = 6 + pulse * 2;
      paint.color = const Color(0xffe1d9fe);
      canvas.drawCircle(center, radius, paint);
      final shadow = Path()..moveTo(center.dx, center.dy - radius);
      final sign = phase < .5 ? 1.0 : -1.0;
      for (int j = 0; j <= 24; j++) {
        final angle = math.pi * j / 24;
        shadow.lineTo(
          center.dx +
              sign * radius * math.sin(angle) * math.cos(phase * 2 * math.pi),
          center.dy - radius * math.cos(angle),
        );
      }
      shadow.arcToPoint(
        Offset(center.dx, center.dy - radius),
        radius: Radius.circular(radius),
        clockwise: sign > 0,
      );
      canvas.drawPath(shadow, paint..color = const Color(0xff30425c));
    } else {
      final rise = weather.sunrise, set = weather.sunset;
      if (rise == null || set == null || !set.isAfter(rise)) return;
      final fraction =
          (now.difference(rise).inSeconds / set.difference(rise).inSeconds)
              .clamp(0.0, 1.0);
      final center = Offset(x, 17);
      paint.color = const Color(0xffffd982);
      paint.style = PaintingStyle.stroke;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 8),
        math.pi,
        math.pi,
        false,
        paint,
      );
      final position = start == null ? fraction : progress;
      canvas.drawCircle(
        center + Offset.fromDirection(math.pi * (1 + position), 8),
        2.8,
        paint..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(_ReadingPainter old) =>
      old.start != start ||
      old.weather != weather ||
      old.icon != icon ||
      old.now != now;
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
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x93435972), Color(0x9f203043)],
      ),
    ),
    child: child,
  );
}

List<WeatherPhoto> _matchingPhotos(DailyWeatherSlot weather) {
  final night = RegExp('night|twilight|dusk|evening|moonlight|after dark');
  final precipitation = RegExp('snow|blizzard|rain|storm');
  final match = switch (weather.scene) {
    WeatherScene.snow => RegExp('snow|blizzard|winter'),
    WeatherScene.storm || WeatherScene.rain => RegExp('rain|storm|shower'),
    WeatherScene.dusk => RegExp('sunset|dusk|twilight'),
    _ => null,
  };
  return weather.photos.where((p) {
    final name = p.title.toLowerCase();
    if (!weather.dusk && night.hasMatch(name) != weather.night) return false;
    return match?.hasMatch(name) ?? !precipitation.hasMatch(name);
  }).toList();
}

class _CityPhoto extends StatelessWidget {
  const _CityPhoto({required this.photo, required this.onError});
  final VoidCallback onError;
  final WeatherPhoto photo;
  static final _cache = CacheManager(
    Config(
      'quickies-city-scenes',
      stalePeriod: const Duration(days: 14),
      maxNrOfCacheObjects: 8,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(640, 1920);
    return Image(
      image: ResizeImage(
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
      ),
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
    Widget link(String label, String url) => GestureDetector(
      onTap: () => unawaited(
        launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        ).onError<Object>((_, _) => false),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          decoration: TextDecoration.underline,
          decorationColor: Colors.white54,
        ),
      ),
    );
    return DefaultTextStyle(
      style: DefaultTextStyle.of(context).style
          .copyWith(fontSize: 10.5, color: const Color(0xffc8d8ed)),
      child: Column(
        children: [
          if (d.tides.isNotEmpty)
            Text(
              '${d.tides.first.station} · MLLW · Not for navigation',
              textAlign: TextAlign.center,
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              if (weather.attribution case final source?)
                if (met)
                  link(source, 'https://creativecommons.org/licenses/by/4.0/')
                else
                  Text(source, textAlign: TextAlign.center),
              if (d.aqhi != null && met) const Text('ECCC AQHI'),
              if (d.kp != null || d.tides.isNotEmpty) const Text('NOAA'),
              if (d.quake != null) const Text('USGS'),
            ],
          ),
          if (photo case final p?)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              children: [
                link(
                  'Photo · ${p.artist.isEmpty ? "Commons" : p.artist} (cropped)',
                  p.page,
                ),
                if (p.terms.isEmpty)
                  Text(p.license)
                else
                  link(p.license, p.terms),
              ],
            ),
        ],
      ),
    );
  }
}

class _HourlyStrip extends StatelessWidget {
  const _HourlyStrip(this.weather);
  final DailyWeatherSlot weather;
  List<DailyHourSlot> get hours => weather.hourly;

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
                        color: Color(0xff85dbff),
                      ),
                      Text(
                        '${h.precipitationChance}%',
                        style: const TextStyle(
                          color: Color(0xffbfeaff),
                          fontSize: 11,
                        ),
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
  _WeatherFxPainter({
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
    if (band == TimeOfDayBand.night) {
      for (var i = 0; i < 14; i++) {
        canvas.drawCircle(
          Offset(i * 53.0 % size.width, i * 23.0 % (size.height * .65)),
          1.4 + math.sin(progress * 2 * math.pi + i) * .6,
          _starPaint,
        );
      }
    }
    if (scene == WeatherScene.partlyCloudy || scene == WeatherScene.storm) {
      final cloud = Paint()..color = Colors.white.withValues(alpha: .055);
      for (var i = 0; i < 3; i++) {
        final x =
            (progress * (size.width + 120) + i * (size.width + 120) / 3) %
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
      old.scene != scene ||
      old.band != band ||
      old.animation != animation ||
      old.tiltPosition != tiltPosition;
}
