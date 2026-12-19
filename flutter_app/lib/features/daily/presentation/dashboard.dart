import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';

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
    this.temperature,
    this.feelsLike,
    this.high,
    this.low,
    this.condition,
    this.night = false,
    this.dusk = false,
    this.scene = WeatherScene.partlyCloudy,
    this.hourly = const <DailyHourSlot>[],
  });

  final String? locationLabel;
  final double? temperature;
  final double? feelsLike;
  final double? high;
  final double? low;
  final String? condition;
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
    this.onMarketTap,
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
  final ValueChanged<String>? onMarketTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dates = MaterialLocalizations.of(context);
    final primaryText = isDark ? Colors.white : const Color(0xFF0F172A);
    final mutedText = isDark
        ? const Color(0xFF9CA3AF)
        : const Color(0xFF475569);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: GlassSurface(
        isDark: isDark,
        padding: EdgeInsets.zero,
        child: NotificationListener<OverscrollNotification>(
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                if (showWeather)
                  if (data.weather.temperature == null)
                    weatherPrompt
                  else
                    _GlassOverGlassWeatherCard(
                      weather: data.weather,
                      now: now,
                      isDark: isDark,
                    ),
                const SizedBox(height: 12),
                if (onAudioTap != null) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: QuickiesColors.red,
                      child: Icon(
                        data.audioPlaying ? Icons.pause : Icons.play_arrow,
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
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.graphic_eq, color: mutedText),
                    onTap: onAudioTap,
                  ),
                  Divider(color: primaryText.withValues(alpha: 0.1)),
                ],
                if (data.localStories.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Around you',
                        style: const TextStyle(
                          color: Color(0xFFB80000),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          data.regionLabel ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: mutedText, fontSize: 12),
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
                        style: TextStyle(color: primaryText, fontSize: 14),
                      ),
                      trailing: Icon(Icons.chevron_right, color: mutedText),
                      onTap: onStoryTap == null
                          ? null
                          : () => onStoryTap!(story),
                    ),
                  Divider(color: primaryText.withValues(alpha: 0.1)),
                ],
                const SizedBox(height: 8),
                if (onMarketTap != null) ...[
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      const Text(
                        'Markets',
                        style: TextStyle(
                          color: QuickiesColors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      for (final label in ['S&P/TSX', 'S&P 500'])
                        TextButton.icon(
                          onPressed: () => onMarketTap!(label),
                          label: Text(label),
                          icon: const Icon(Icons.open_in_new_rounded, size: 14),
                          style: TextButton.styleFrom(
                            foregroundColor: primaryText,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                        ),
                    ],
                  ),
                  Divider(color: primaryText.withValues(alpha: .1)),
                ],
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
        ),
      ),
    );
  }
}

class _GlassOverGlassWeatherCard extends StatefulWidget {
  const _GlassOverGlassWeatherCard({
    required this.weather,
    required this.now,
    required this.isDark,
  });

  final DailyWeatherSlot weather;
  final DateTime now;
  final bool isDark;

  @override
  State<_GlassOverGlassWeatherCard> createState() =>
      _GlassOverGlassWeatherCardState();
}

class _GlassOverGlassWeatherCardState extends State<_GlassOverGlassWeatherCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _motion = false;
  ScrollPosition? _scroll;
  bool _inView = true;
  void _checkVisibility() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final y = box.localToGlobal(Offset.zero).dy;
    final visible =
        y + box.size.height > 0 &&
        y <
            View.of(context).physicalSize.height /
                View.of(context).devicePixelRatio;
    if (_inView != visible) {
      _inView = visible;
      _syncMotion();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_checkVisibility);
      _scroll = position;
      _scroll?.addListener(_checkVisibility);
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
    }
    _motion =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncMotion();
  void _syncMotion() {
    if (_motion &&
        _inView &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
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
    final local = MaterialLocalizations.of(context);
    final weather = widget.weather;
    final band = _bandFor(widget.now, weather.scene);
    final tempText = weather.temperature == null
        ? ''
        : '${weather.temperature!.round()}°C';

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, 200);

        return Listener(
          onPointerDown: (d) {
            if (_motion) _updateTilt(d.localPosition, size);
          },
          onPointerCancel: (_) => _tilt.value = Offset.zero,
          onPointerUp: (_) => _tilt.value = Offset.zero,
          child: ValueListenableBuilder<Offset>(
            valueListenable: _tilt,
            builder: (context, tilt, child) {
              final swayX = math.sin(_anim.value * math.pi * 2) * 0.12;
              final swayY = math.cos(_anim.value * math.pi * 2) * 0.08;
              final rotY = (tilt.dx * 0.07) + swayX * 0.28;
              final rotX = (-tilt.dy * 0.07) + swayY * 0.28;
              final matrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..rotateX(rotX)
                ..rotateY(rotY);
              return Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: child,
              );
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: widget.isDark ? 0.48 : 0.16,
                    ),
                    blurRadius: 22,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: RepaintBoundary(
                  child: CustomPaint(
                    foregroundPainter: _WeatherFxPainter(
                      scene: weather.scene,
                      band: band,
                      animation: _anim,
                      tiltPosition: _tilt,
                      isDark: widget.isDark,
                      motion: _weatherMotion,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: _skyGradient(band, widget.isDark),
                        ),
                      ),
                      child: RepaintBoundary(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(
                                  alpha: widget.isDark ? 0.22 : 0.42,
                                ),
                                Colors.white.withValues(
                                  alpha: widget.isDark ? 0.06 : 0.14,
                                ),
                              ],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: widget.isDark ? 0.48 : 0.85,
                              ),
                              width: 1.35,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      weather.locationLabel ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    band.name,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.88,
                                      ),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: FittedBox(
                                      alignment: Alignment.centerLeft,
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        tempText,
                                        maxLines: 1,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 48,
                                          fontWeight: FontWeight.w700,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _sceneEmoji(weather.scene),
                                    style: const TextStyle(fontSize: 40),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _metaLine(weather),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 12.5,
                                ),
                              ),
                              if (weather.hourly.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    for (final h in weather.hourly)
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Column(
                                            children: [
                                              Text(
                                                h.time == null
                                                    ? ''
                                                    : local.formatTimeOfDay(
                                                        TimeOfDay.fromDateTime(
                                                          h.time!.toLocal(),
                                                        ),
                                                      ),
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.8),
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                              Text(
                                                h.precipitationChance == null
                                                    ? ''
                                                    : '${h.precipitationChance}%',
                                                style: const TextStyle(
                                                  color: Color(0xFFBAE6FD),
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                h.temperature == null
                                                    ? ''
                                                    : '${h.temperature!.round()}°',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _metaLine(DailyWeatherSlot w) {
    final parts = <String>[
      if ((w.condition ?? '').isNotEmpty) w.condition!,
      if (w.feelsLike != null) 'Feels ${w.feelsLike!.round()}°',
      if (w.high != null && w.low != null)
        '(↑${w.high!.round()}° ↓${w.low!.round()}°)',
    ];
    return parts.join(' · ');
  }

  List<Color> _skyGradient(TimeOfDayBand band, bool isDark) {
    switch (band) {
      case TimeOfDayBand.morning:
        return isDark
            ? const [Color(0xFF234876), Color(0xFF0E1A2E)]
            : const [Color(0xFF60A5FA), Color(0xFF0284C7)];
      case TimeOfDayBand.afternoon:
        return isDark
            ? const [Color(0xFF2563EB), Color(0xFF0F172A)]
            : const [Color(0xFF38BDF8), Color(0xFF2563EB)];
      case TimeOfDayBand.dusk:
        return isDark
            ? const [Color(0xFF9A3412), Color(0xFF4C1D95), Color(0xFF0F172A)]
            : const [Color(0xFFFB923C), Color(0xFFC084FC)];
      case TimeOfDayBand.night:
        return isDark
            ? const [Color(0xFF111827), Color(0xFF1E1B4B)]
            : const [Color(0xFF334155), Color(0xFF0F172A)];
    }
  }

  String _sceneEmoji(WeatherScene s) {
    switch (s) {
      case WeatherScene.storm:
        return '⛈️';
      case WeatherScene.rain:
        return '🌦️';
      case WeatherScene.snow:
        return '🌨️';
      case WeatherScene.sunny:
        return '☀️';
      case WeatherScene.wind:
        return '💨';
      case WeatherScene.dusk:
        return '🌇';
      case WeatherScene.night:
        return '🌙';
      case WeatherScene.partlyCloudy:
        return '⛅';
    }
  }
}

class _WeatherFxPainter extends CustomPainter {
  _WeatherFxPainter({
    required this.scene,
    required this.band,
    required this.animation,
    required this.tiltPosition,
    required this.isDark,
    required Listenable motion,
  }) : super(repaint: motion);

  final WeatherScene scene;
  final TimeOfDayBand band;
  final Animation<double> animation;
  final ValueNotifier<Offset> tiltPosition;
  final bool isDark;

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

  static final Paint _sunPaint = Paint()
    ..color = const Color(0xFFFDE047).withValues(alpha: 0.18);

  static final Paint _starPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.65);

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    final tilt = tiltPosition.value;
    final rect = Offset.zero & size;
    final topBand = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.24 : 0.44),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.34));
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.34),
      topBand,
    );

    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(tilt.dx * 0.7, tilt.dy * 0.7),
          radius: 0.9,
          colors: [
            Colors.white.withValues(alpha: isDark ? 0.14 : 0.24),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    if (band == TimeOfDayBand.night) {
      canvas.drawCircle(Offset(size.width * .76, 31), 13, _starPaint);
      for (var i = 0; i < 14; i++) {
        canvas.drawCircle(
          Offset(i * 53.0 % size.width, i * 23.0 % (size.height * .65)),
          1.4 + math.sin(progress * 2 * math.pi + i) * .6,
          _starPaint,
        );
      }
    }
    if (scene == WeatherScene.partlyCloudy || scene == WeatherScene.storm) {
      final cloud = Paint()..color = Colors.white.withValues(alpha: .16);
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

      for (var i = 0; i < 18; i++) {
        final seed = i * 47.0;
        final x = ((seed + tilt.dx * 18) % (size.width + 20)) - 10;
        final y =
            ((seed * 1.7 + progress * size.height * 1.45) %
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
      for (var i = 0; i < 24; i++) {
        final seed = i * 29.0;
        final drift = math.sin(progress * math.pi * 2 + i) * 10 + tilt.dx * 16;
        final x = ((seed + drift) % size.width + size.width) % size.width;
        final y = (seed * 2.3 + progress * size.height * 1.2) % size.height;
        canvas.drawCircle(Offset(x, y), (i % 3) * 0.8 + 1.4, _snowPaint);
      }
    } else if (scene == WeatherScene.wind) {
      for (var i = 0; i < 5; i++) {
        final y = size.height * (0.18 + i * 0.14);
        final startX =
            ((progress * size.width * 1.35 + i * 60) % (size.width + 120)) -
            120;
        canvas.drawLine(
          Offset(startX, y),
          Offset(startX + 76, y - 4),
          _windPaint,
        );
      }
    } else if (scene == WeatherScene.sunny || band == TimeOfDayBand.dusk) {
      canvas.drawCircle(
        Offset(size.width * 0.86 + tilt.dx * 14, size.height * 0.16),
        50 + math.sin(progress * math.pi * 2) * 8,
        _sunPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherFxPainter old) =>
      old.scene != scene ||
      old.band != band ||
      old.animation != animation ||
      old.tiltPosition != tiltPosition ||
      old.isDark != isDark;
}
