import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import '../data/reader_settings.dart';

Future<void> showRssSetup(
  BuildContext context,
  List<NewsRegion> regions,
  ReaderSettings settings,
  NewsSources sources,
  PlatformServices platform,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => RssSetup(
      settings: settings,
      regions: regions,
      sources: sources,
      platform: platform,
    ),
  ),
);

class RssSetup extends StatefulWidget {
  const RssSetup({
    super.key,
    required this.settings,
    required this.regions,
    required this.platform,
    required this.sources,
  });
  final ReaderSettings settings;
  final List<NewsRegion> regions;
  final PlatformServices platform;
  final NewsSources sources;
  @override
  State<RssSetup> createState() => _RssSetupState();
}

class _RssSetupState extends State<RssSetup> {
  static const red = Color(0xffb80000);
  static const flags = ['🇨🇦', '🇺🇸', '🇮🇳', '🇬🇧', '🇦🇺', '🇳🇿'];
  int step = 0;
  bool busy = false;
  String query = '', message = '';
  late String country;
  NewsRegion? region;
  LocationReading? detected;
  final topics = <String>{}, cities = <String>{};
  List<String> available = [];
  Future<List<Map<String, Object?>>>? _catalogue;
  @override
  void initState() {
    super.initState();
    final settings = widget.settings;
    final locale =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    country = settings.setupComplete || settings.region != null
        ? settings.country
        : locale ?? 'CA';
    if (!rssCountries.containsKey(country)) country = 'CA';
    region = widget.regions
        .where(
          (r) =>
              r.country == country &&
              r.code == settings.region &&
              r.code != country,
        )
        .firstOrNull;
    if (region != null) {
      detected = settings.savedLocation;
      autoCity = !settings.setupComplete && detected != null;
      cities.addAll(settings.cities);
    }
    topics.addAll(
      settings.setupComplete
          ? settings.categories.where(rssInterests.contains)
          : rssInterests,
    );
  }

  void choose(NewsRegion? next) {
    if (region?.code != next?.code) {
      detected = null;
      cities.clear();
    }
    region = next;
    message = '';
  }

  Future<void> detect() async {
    setState(() {
      busy = true;
      message = '';
    });
    LocationReading? result;
    try {
      result = await widget.platform.foregroundLocation().timeout(
        const Duration(seconds: 15),
      );
    } on Exception {
      result = null;
    }
    if (!mounted) return;
    final location = result;
    final match = NewsRegion.detected(
      widget.regions,
      location?.country,
      location?.region,
    );
    setState(() {
      busy = false;
      if (match == null || match.country != country || match.code == country) {
        message = 'Choose a region below or change your country.';
      } else {
        choose(match);
        detected = location;
        autoCity = true;
        query = '';
        cities.clear();
      }
    });
  }

  Future<void> next() async {
    FocusScope.of(context).unfocus();
    if (step == 0) {
      _catalogue = widget.sources.priorityRows(country);
      setState(() {
        step++;
        query = '';
        message = '';
      });
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final place = region!;
      if (step == 1) {
        final rows = await (_catalogue ?? widget.sources.priorityRows(country));
        if (!mounted) return;
        available =
            rows
                .where(
                  (r) =>
                      r['category'] == 'Local' &&
                      NewsSources.matchesProvince(r, place.code, place.label),
                )
                .map((r) => r['city']! as String)
                .where((s) => s.isNotEmpty)
                .toSet()
                .toList()
              ..sort();
        cities.retainAll(available);
        final match = available
            .where((s) => s.toLowerCase() == detected?.city?.toLowerCase())
            .firstOrNull;
        if (match != null && autoCity) cities.add(match);
        autoCity = false;
        step++;
      } else {
        final editing = widget.settings.setupComplete;
        await widget.settings.saveSetup(
          place,
          rssInterests.where(topics.contains).toList(),
          cities.toList(),
          detected,
        );
        if (mounted && editing) Navigator.pop(context);
      }
    } on Exception {
      message = 'Could not save your choices. Please try again.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  bool autoCity = false;
  void back() {
    if (step == 0) {
      Navigator.maybePop(context);
      return;
    }
    setState(() {
      step--;
      query = '';
      message = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : Colors.black;
    final tint = dark ? const Color(0xffff655d) : red;
    final line = ink.withValues(alpha: .11);
    final choices =
        widget.regions
            .where(
              (r) =>
                  r.country == country &&
                  r.code != country &&
                  r.label.toLowerCase().contains(query.toLowerCase()),
            )
            .toList()
          ..sort((a, b) => a.label.compareTo(b.label));
    Widget option(
      String title,
      String? flag,
      bool selected,
      VoidCallback tap,
    ) => ListTile(
      minTileHeight: 52,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      leading: flag == null
          ? null
          : Text(flag, style: const TextStyle(fontSize: 23)),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      trailing: Icon(
        selected ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: selected ? tint : ink.withValues(alpha: .25),
        size: 21,
      ),
      onTap: busy ? null : tap,
    );
    Widget pill(String label, Set<String> group) => FilterChip(
      label: Text(label),
      selected: group.contains(label),
      checkmarkColor: tint,
      labelStyle: TextStyle(
        color: ink,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: group.contains(label) ? tint.withValues(alpha: .36) : line,
      ),
      shape: const StadiumBorder(),
      backgroundColor: ink.withValues(alpha: .035),
      selectedColor: tint.withValues(alpha: .10),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      labelPadding: const EdgeInsets.symmetric(horizontal: 5),
      onSelected: busy
          ? null
          : (v) => setState(() {
              if (v) {
                group.add(label);
              } else {
                group.remove(label);
              }
            }),
    );
    return PopScope(
      canPop: step == 0 && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && step > 0 && !busy) back();
      },
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(.94, -.85),
              radius: 1.05,
              colors: [
                dark ? const Color(0xff4b161c) : const Color(0xffffdeda),
                dark ? const Color(0xff0b0b0e) : const Color(0xfff4f4f8),
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 500,
                  maxHeight: 750,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (step > 0 || widget.settings.setupComplete)
                            IconButton(
                              onPressed: busy ? null : back,
                              icon: const Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 18,
                              ),
                            ),
                          const Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Quickies',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 22,
                                    letterSpacing: -1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Text(
                            'STEP ${step + 1} OF 3',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              fontSize: 11,
                              color: ink.withValues(alpha: .66),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        spacing: 5,
                        children: [
                          for (int i = 0; i < 3; i++)
                            Expanded(
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: i <= step ? tint : line,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          [
                            'Your country',
                            'Your region',
                            'Your interests',
                          ][step],
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ),
                      Flexible(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(26),
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(color: line),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Colors.white.withValues(
                                      alpha: dark ? .11 : .86,
                                    ),
                                    Colors.white.withValues(
                                      alpha: dark ? .04 : .52,
                                    ),
                                  ],
                                ),
                              ),
                              child: ListView(
                                key: ValueKey(step),
                                shrinkWrap: true,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding: const EdgeInsets.all(12),
                                children: [
                                  if (step == 0)
                                    for (final code in rssCountries.keys) ...[
                                      if (code != 'CA')
                                        Divider(height: 1, color: line),
                                      option(
                                        rssCountries[code]!,
                                        flags[rssCountries.keys
                                            .toList()
                                            .indexOf(code)],
                                        country == code,
                                        () => setState(() {
                                          if (country != code) {
                                            country = code;
                                            choose(null);
                                          }
                                        }),
                                      ),
                                    ],
                                  if (step == 1) ...[
                                    TextButton.icon(
                                      onPressed: busy ? null : detect,
                                      icon: Icon(
                                        Icons.my_location_rounded,
                                        color: tint,
                                      ),
                                      label: Text(
                                        'Detect location',
                                        style: TextStyle(color: tint),
                                      ),
                                    ),
                                    if (region != null)
                                      Text(
                                        region!.label,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      key: ValueKey(detected),
                                      enabled: !busy,
                                      onChanged: (s) =>
                                          setState(() => query = s.trim()),
                                      decoration: InputDecoration(
                                        hintText:
                                            'Find province, state or region',
                                        prefixIcon: const Icon(
                                          Icons.search_rounded,
                                        ),
                                        filled: true,
                                        fillColor: ink.withValues(alpha: .055),
                                        border: OutlineInputBorder(
                                          borderSide: BorderSide.none,
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (choices.isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.all(18),
                                        child: Text('No matching regions'),
                                      ),
                                    for (final r in choices)
                                      option(
                                        r.label,
                                        null,
                                        r.code == region?.code,
                                        () => setState(() => choose(r)),
                                      ),
                                  ],
                                  if (step == 2) ...[
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${topics.length} selected',
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: busy
                                              ? null
                                              : () => setState(() {
                                                  if (topics.length ==
                                                      rssInterests.length) {
                                                    topics.clear();
                                                  } else {
                                                    topics.addAll(rssInterests);
                                                  }
                                                }),
                                          child: Text(
                                            topics.length == rssInterests.length
                                                ? 'Clear all'
                                                : 'Select all',
                                            style: TextStyle(color: tint),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        for (final topic in rssInterests)
                                          pill(topic, topics),
                                      ],
                                    ),
                                    if (topics.contains('Local')) ...[
                                      Divider(height: 24, color: line),
                                      const Text(
                                        'Local coverage',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          Icons.place_outlined,
                                          color: tint,
                                        ),
                                        title: Text(region!.label),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                        onTap: busy ? null : back,
                                      ),
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          for (final city in available)
                                            pill(city, cities),
                                        ],
                                      ),
                                    ] else if (topics.isEmpty)
                                      const Text(
                                        'Your feed will be empty until you select an interest.',
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (message.isNotEmpty)
                        Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: red,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: busy || step == 1 && region == null
                            ? null
                            : next,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                step < 2
                                    ? 'Continue'
                                    : widget.settings.setupComplete
                                    ? 'Save changes'
                                    : 'Get started',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
