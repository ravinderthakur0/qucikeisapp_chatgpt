part of 'dashboard.dart';

IconData _symbol(String text) {
  final name = text.toLowerCase();
  if (name.contains('thunder')) return Icons.thunderstorm_outlined;
  if (RegExp('snow|sleet|flurr').hasMatch(name)) return Icons.ac_unit;
  if (RegExp('rain|drizzle|shower').hasMatch(name)) return Icons.umbrella;
  if (RegExp('fog|mist').hasMatch(name)) return Icons.foggy;
  if (name.contains('cloud')) return Icons.cloud_outlined;
  if (RegExp('sun|clear|fair').hasMatch(name)) return Icons.wb_sunny_outlined;
  return Icons.thermostat;
}

void _atmosphere(
  Canvas c,
  Size size,
  DailyWeatherSlot w,
  DateTime now,
  double t,
) {
  final rad = t * math.pi * 2;
  void glow(Offset center, double radius, Color color) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    c.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withAlpha(0)])
            .createShader(rect),
    );
  }

  if ([
    w.sunrise,
    w.sunset,
  ].whereType<DateTime>().any((v) => v.difference(now).inMinutes.abs() < 40)) {
    glow(
      Offset(size.width * .7, size.height * .42),
      size.width * .65,
      const Color(0x77ff984a),
    );
  }
  if (w.mist) {
    for (int i = 0; i < 4; i++) {
      c.save();
      c.translate(
        size.width * (.45 + .28 * math.sin(rad + i)),
        size.height * (.14 + i * .13),
      );
      c.scale(1, .24);
      glow(Offset.zero, size.width * .8, const Color(0x65dcefff));
      c.restore();
    }
  }
  if (!w.night || !w.clear) return;
  if (w.aurora) {
    for (int i = 0; i < 6; i++) {
      glow(
        Offset(i * size.width / 5, 65 + 30 * math.sin(rad + i)),
        size.width * .29,
        i.isEven ? const Color(0x5500ffaf) : const Color(0x428e6cff),
      );
    }
  }
  final angle =
      2 *
      math.pi *
      (now.difference(DateTime.utc(2000, 1, 6, 18, 14)).inSeconds /
          86400 /
          29.530588853 %
          1);
  final center = Offset(size.width * .72, 98);
  final paint = Paint()
    ..color = const Color(0xeafff6dc)
    ..strokeWidth = 1.1;
  final sign =
      (angle < math.pi ? 1 : -1) * ((w.point?.latitude ?? 0) < 0 ? -1 : 1);
  glow(center, 38, Colors.white.withValues(alpha: .12 * (1 - math.cos(angle))));
  for (int i = -13; i <= 13; i++) {
    final x = math.sqrt(196 - i * i) * sign;
    c.drawLine(
      center + Offset(x, i.toDouble()),
      center + Offset(x * math.cos(angle), i.toDouble()),
      paint,
    );
  }
}

void _explain(
  BuildContext context,
  DailyWeatherSlot w,
  String label,
  String value,
) {
  final info = switch (label) {
    'Wind' => 'Wind is the sustained speed. Gusts are short bursts that can be much stronger.',
    'Humidity' => 'The percentage of moisture in the air compared with what it can hold at this temperature.',
    'Pressure' => 'Air pressure in hectopascals. Falling pressure often comes before unsettled weather.',
    'Visibility' =>
      'Estimated distance at which objects can be seen near the ground.',
    'Geomagnetic' => 'Kp measures global magnetic activity on a scale of 0 to 9. Higher values favour auroras near the poles. Darkness and clear skies also matter.',
    'AQHI' => 'Canada’s Air Quality Health Index combines several pollutants. Higher numbers indicate greater health risk.',
    'UV forecast' =>
      'The UV index measures the strength of ultraviolet radiation.',
    'Moon' => 'The percentage estimates the illuminated fraction of the Moon. Open Tonight’s Sky for rise and set times.',
    'High tide' || 'Low tide' =>
      'Predicted water level at ${w.details.tides.first.station}. Local conditions may differ. Unsuitable for navigation.',
    'Quake · past 24h' =>
      'Magnitude and approximate distance to a recent recorded earthquake.',
    'Daylight' => 'Time between local sunrise and sunset. Terrain can change when the Sun comes into view.',
    _ => 'Local time when the upper edge of the Sun crosses the horizon.',
  };
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$label  ·  $value',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(info),
          ],
        ),
      ),
    ),
  );
}

class _Glance extends StatefulWidget {
  const _Glance(this.data, this.now, this.open);
  final DailyCardData data;
  final DateTime now;
  final ValueChanged<DailyNewsSlot>? open;
  @override
  State<_Glance> createState() => _GlanceState();
}

class _GlanceState extends State<_Glance> {
  bool more = false;
  @override
  Widget build(BuildContext context) {
    final data = widget.data,
        w = data.weather,
        r = w.readings,
        now = widget.now,
        point = w.point;
    final h = w.displayTime(now).hour;
    final band = h < 5 || h >= 22
        ? 'night'
        : h < 12
        ? 'morning'
        : h < 17
        ? 'afternoon'
        : 'evening';
    final rows = <Widget>[];
    void add(IconData icon, String title, String detail, [VoidCallback? tap]) {
      rows.add(
        GestureDetector(
          onTap: tap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.only(top: 11),
            child: Row(
              children: [
                Icon(icon, size: 21, color: const Color(0xff9adfff)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        detail,
                        style: const TextStyle(
                          color: Color(0xffbdd0e5),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (tap != null)
                  const Icon(
                    Icons.chevron_right,
                    color: Colors.white54,
                    size: 17,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    String time(DateTime t) =>
        TimeOfDay.fromDateTime(w.displayTime(t)).format(context);
    if (w.alerts.isNotEmpty) {
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 11),
          child: _WeatherAlert(w.alerts.first),
        ),
      );
    } else if (w.ended != null) {
      add(Icons.check_circle_outline, 'Weather alert expired', w.ended!);
    }
    if ((r.gust ?? 0) >= 40) {
      add(Icons.air, 'Windy $band', 'Gusts reaching ${r.gust!.round()} km/h.');
    }
    final wet = w.hourly
        .take(8)
        .where((a) => (a.precipitationChance ?? 0) >= 50)
        .firstOrNull;
    if (wet?.time != null) {
      add(
        Icons.umbrella,
        '${wet!.precipitationChance}% chance of precipitation at ${time(wet.time!)}',
        w.scene == WeatherScene.snow
            ? 'Wear waterproof boots.'
            : 'Take rain protection if you head out.',
      );
    }
    final temp = w.feelsLike ?? w.temperature!;
    add(
      Icons.thermostat,
      w.feelsLike != null
          ? 'Feels like ${temp.round()}°C'
          : '${temp.round()}°C outside',
      temp < 0
          ? 'Bundle up with gloves and a warm coat.'
          : temp < 14
          ? 'Bring a jacket for the chill.'
          : temp < 23
          ? 'A light layer should be comfortable.'
          : 'Choose light, breathable clothing.',
    );
    if (w.details.aqhi case final a?) {
      add(
        Icons.eco_outlined,
        'Air quality',
        'AQHI $a · ${a < 4
            ? "Low"
            : a < 7
            ? "Moderate"
            : a <= 10
            ? "High"
            : "Very high"} risk',
      );
    }
    if (w.night || h >= 16) {
      add(
        Icons.auto_awesome_rounded,
        'Tonight’s sky',
        w.clear
            ? 'Currently clear. Check the sky map for visible planets.'
            : '${w.condition} · Viewing may be limited.',
        () => _sky(context, w),
      );
    }
    for (final day in data.holidays.take(1)) {
      final n = day.daysLeft ?? 99;
      if (n <= 14) {
        add(
          Icons.calendar_month_outlined,
          day.label!,
          n == 0
              ? 'Today'
              : n == 1
              ? 'Tomorrow'
              : 'In $n days',
        );
      }
    }
    for (final story in data.events.take(2)) {
      add(
        Icons.event_outlined,
        'Local event coverage',
        story.headline!,
        () => widget.open?.call(story),
      );
    }
    if (w.alerts.isEmpty) {
      final dry =
          w.hourly
              .take(12)
              .where(
                (a) =>
                    a.time != null &&
                    (a.precipitationChance ?? 100) < 30 &&
                    (a.isDaytime ??
                        (point != null && solarDay(point, a.time!).day)),
              )
              .toList()
            ..sort(
              (a, b) =>
                  a.precipitationChance!.compareTo(b.precipitationChance!),
            );
      if (dry.isNotEmpty) {
        add(
          Icons.directions_walk,
          'Drier daylight around ${time(dry.first.time!)}',
          '${dry.first.precipitationChance}% chance of precipitation.',
        );
      }
    }
    for (final a in w.hourly.take(12)) {
      if (a.temperature != null &&
          a.time != null &&
          (a.temperature! - w.temperature!).abs() >= 6) {
        add(
          Icons.timeline,
          a.temperature! > w.temperature! ? "Warming up" : "Cooling down",
          'Expect ${a.temperature!.round()}°C by ${time(a.time!)}.',
        );
        break;
      }
    }
    if (point != null) {
      int? minutes(DateTime date) {
        final sun = solarDay(point, date);
        return sun.set?.difference(sun.rise!).inMinutes;
      }

      final today = minutes(now),
          before = minutes(now.subtract(const Duration(days: 1)));
      if (today != null && before != null) {
        final n = today - before;
        add(
          Icons.wb_twilight,
          'Daylight today',
          n == 0
              ? 'About the same as yesterday.'
              : '${n.abs()} min ${n > 0 ? "more" : "less"} than yesterday.',
        );
      }
      final b = solarDay(point, now, 96),
          g = solarDay(point, now, 94),
          e = solarDay(point, now, 84);
      if (b.rise != null && g.rise != null && e.rise != null) {
        add(
          Icons.photo_camera_outlined,
          'Golden hour',
          '${time(g.rise!)} – ${time(e.rise!)}  ·  ${time(e.set!)} – ${time(g.set!)}',
        );
        add(
          Icons.wb_twilight,
          'Blue hour',
          '${time(b.rise!)} – ${time(g.rise!)}  ·  ${time(g.set!)} – ${time(b.set!)}',
        );
      }
    }
    if (w.photos.isNotEmpty) {
      final p =
          w.photos[w.displayTime(now).difference(DateTime.utc(2020)).inDays %
              w.photos.length];
      add(
        Icons.image_outlined,
        'Local photo of the day',
        '${p.artist} · ${p.license}',
        () => showDialog<void>(
          context: context,
          builder: (_) => Dialog(
            backgroundColor: const Color(0xff102037),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 1.2,
                  child: _CityPhoto(photo: p, onError: () {}),
                ),
                _Credits(weather: w, photo: p),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xff192f4b), Color(0xff0d192c)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your $band at a glance',
            style: const TextStyle(
              color: Color(0xffffa18f),
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
          ...rows.take(more ? rows.length : 3),
          if (rows.length > 3)
            Center(
              child: TextButton(
                onPressed: () => setState(() => more = !more),
                child: Text(
                  more ? 'Show less' : 'More about today',
                  style: const TextStyle(color: Color(0xffabd9ff)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _sky(BuildContext context, DailyWeatherSlot w) async {
  if (w.point == null) return;
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => _SkyView(w)));
}

class _SkyView extends StatefulWidget {
  const _SkyView(this.w);
  final DailyWeatherSlot w;
  @override
  State<_SkyView> createState() => _SkyState();
}

class _SkyState extends State<_SkyView> {
  WebViewController? browser;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final w = widget.w, p = w.point!;
      final html = await rootBundle.loadString('assets/daily/sky.html');
      if (!mounted) return;
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(const Color(0xff081526));
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) {
            final uri = Uri.tryParse(r.url);
            if (uri?.scheme == 'https' &&
                const {
                  'https://github.com/cosinekitty/astronomy',
                  'https://github.com/shashwatak/satellite-js',
                  'https://github.com/darkskyapp/tz-lookup',
                  'https://wheretheiss.at/',
                }.contains(r.url)) {
              unawaited(
                launchUrl(
                  uri!,
                  mode: LaunchMode.externalApplication,
                ).catchError((_) => false),
              );
            }
            return r.url.startsWith('data:text/html') || r.url == 'about:blank'
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) async {
            try {
              final orbit = await w.orbit?.call();
              if (mounted) {
                await web.runJavaScript('window.passes(${jsonEncode(orbit)})');
              }
            } catch (_) {}
          },
        ),
      );
      await web.loadHtmlString(
        html.replaceFirst(
          '__PLACE__',
          jsonEncode([p.latitude, p.longitude, w.clear, w.details.kp]),
        ),
      );
      if (mounted) setState(() => browser = web);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: quickiesTheme(Brightness.dark),
    child: Scaffold(
      backgroundColor: const Color(0xff081526),
      appBar: AppBar(title: const Text('Tonight’s Sky')),
      body: SafeArea(
        child: failed
            ? Center(child: Text(moonPhase(DateTime.now())))
            : browser == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: browser!),
      ),
    ),
  );
}
