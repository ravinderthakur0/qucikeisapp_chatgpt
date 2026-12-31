import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'setup_glass.dart';
import 'source_picker.dart';
import '../data/source_choices.dart';
import '../data/community_catalogue.dart';
import '../data/setup_scan.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import '../data/reader_settings.dart';

class RssSetup extends StatefulWidget {
  const RssSetup({
    super.key,
    this.onSaved,
    this.manageSources = false,
    this.audio,
    this.onCancel,
    this.scan,
    required this.settings,
    required this.regions,
    required this.platform,
    required this.sources,
  });
  final VoidCallback? onSaved, onCancel;
  final SetupScan? scan;
  final bool manageSources;
  final AudioChoices? audio;
  final ReaderSettings settings;
  final List<NewsRegion> regions;
  final PlatformServices platform;
  final NewsSources sources;
  @override
  State<RssSetup> createState() => _RssSetupState();
}

class _RssSetupState extends State<RssSetup> {
  static const red = Color(0xffa71313);
  static const flags = ['🇨🇦', '🇺🇸', '🇮🇳', '🇬🇧', '🇦🇺', '🇳🇿'];
  int step = 0;
  NewsChoices? choicesDraft;
  late final catalogue=CommunityCatalogue(widget.sources.http,widget.sources.store);
  late final audio = widget.audio;
  bool get chooseAudio => audio!=null && !widget.manageSources;
  bool busy = false;
  bool _detecting = false;
  int _detection = 0;
  String query = '', message = '';
  late String country;
  NewsRegion? region;
  LocationReading? detected;
  String? _topicsCountry;
  final topics = <String>{}, cities = <String>{};
  List<String> available = [];
  Future<List<SourceRow>?>? _catalogue;
  List<Map<String, Object?>>? _rows;
  List<String> supported = [];
  Future<void>? _citiesReady;

  Future<List<SourceRow>?> _load(String code) async {
    return catalogue.directory(code).timeout(const Duration(seconds: 9), onTimeout: () => null);
  }
  int _locationChange = 0;
  String? _scanningCountry;

  void _startCountry() {
    if (_scanningCountry == country) return;
    tech.event(Op.country);
    _locationChange++;
    _citiesReady = null;
    _scanningCountry = country;
    _rows = null;
    _catalogue = _load(country);
    // Firebase revisions still supply administrator restrictions, never picker entries.
    unawaited(widget.sources.priorityRows(country).then<void>((_) {},onError:(Object _){}));
    // Attach the failure handler immediately, even before a region is chosen.
    unawaited(_catalogue!.then<void>((_) {}, onError: (Object _) {}));
  }

  Future<void> _supportedCities({bool preferDetected = false}) async {
    final place = region;
    final revision = ++_locationChange;
    if (place == null) return;
    final List<Map<String, Object?>> rows;
    try {
      final index=await (_catalogue ??= _load(country));
      if(!mounted || revision!=_locationChange)return;
      _rows=index;
      rows=index??widget.settings.importsFor(country);
    } on Object catch (error, stack) {
      tech.event(Op.catalogue, error: error, stack: stack);
      if (mounted && revision == _locationChange) {
        _catalogue = null;
        _rows = null;
        choicesDraft = null;
      }
      return;
    }
    if (!mounted || revision != _locationChange) return;
    setState(() {
      // Keep saved local choices available during a GitHub outage.
      final supported = <String, String>{
        for (final row in rows)
          if (row['available'] != false && row['category'] == 'Local' &&
              NewsSources.matchesProvince(row, place.code, place.label))
            (row['city']! as String).trim().toLowerCase(): (row['city']! as String).trim(),
      }..remove('');
      available = supported.values.toList()..sort();
      final selected = _rows==null?cities.toList():cities.map((city) => supported[city.trim().toLowerCase()]).whereType<String>().toList();
      final suggested = preferDetected ? supported[detected?.city?.trim().toLowerCase()] : null;
      cities
        ..clear()
        ..addAll([
          ?suggested,
          ...selected,
          if (available.length == 1) available.single,
        ]);
    });
    choicesDraft = null;
  }

  void _cancelDetection() {
    _detection++;
    _detecting = false;
  }

  void _chooseRegion(NewsRegion? place, {LocationReading? location}) {
    final changed = region?.code != place?.code;
    if (!changed && location == null) {
      message = '';
      return;
    }
    if (changed) {
      cities.clear();
      available = [];
    }
    tech.event(Op.region);
    region = place;
    detected = location;
    message = '';
    choicesDraft = null;
    _citiesReady = _supportedCities(preferDetected: location != null);
  }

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
      if (settings.savedLocation?.country == country) detected = settings.savedLocation;
      cities.addAll(settings.cities);
    }
    if(widget.manageSources && region != null){
      step = 1;
      _startCountry();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted) unawaited(next());
      });
    }
    if (settings.setupComplete) {
      topics.addAll(settings.selectedInterests);
    }
  }

  Future<void> detect() async {
    if (_detecting) return;
    final attempt = ++_detection;
    setState(() {
      _detecting = true;
      message = '';
    });
    LocationReading? location;
    try {
      location = await widget.platform.foregroundLocation().timeout(
        const Duration(seconds: 50),
      );
    } on Object {
      // Keep manual selection available after a platform error or timeout.
    }
    if (!mounted || attempt != _detection) return;
    final match = NewsRegion.detected(widget.regions, location?.country, location?.region);
    setState(() {
      _detecting = false;
      final code = location?.country?.trim().toUpperCase();
      if (code != null && code.isNotEmpty && code != country) {
        message = 'Your current location is outside the selected country. Please choose your region manually.';
      } else if (location == null || match == null || match.country != country || match.code == country) {
        message = 'Location unavailable. Check location access, retry, or choose a region below.';
      } else {
        query = '';
        _chooseRegion(match, location: location);
      }
    });
  }

  Future<void> next() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    _cancelDetection();
    if (step == 0) {
      _startCountry();
      if (region != null && _citiesReady == null) {
        choicesDraft = null;
        _citiesReady = _supportedCities();
      }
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
        await (_citiesReady ??= _supportedCities());
        if (!mounted) return;
        choicesDraft ??= NewsChoices(widget.sources, NewsSelection(
          scoped: true, country: country, region: place.code, province: place.label,
          cities: cities.toList(),
        ), _rows, widget.settings);
        final options = choicesDraft!.options.values;
        supported = rssInterests.where((topic) => options.any((row) =>
          row['category'] == topic || topic == 'World' && row['ref'] == null &&
          row['category'] == 'National' && row['custom'] != true)).toList();
        if (_topicsCountry != country && (!widget.settings.setupComplete ||
            country != widget.settings.country || widget.settings.allInterests)) {
          topics.addAll(supported);
        }
        _topicsCountry = country;
        topics.retainAll(supported);
        step++;
        return;
      }
      if (step == 2) {
        choicesDraft!.interests = {...topics};
        step++;
        return;
      }
      if (step == 3) {
        final draft = choicesDraft!;
        if(!await draft.prepare(catalogue)){
          message='Some selected publishers are unavailable. Retry or change your choices.';
          return;
        }
        if(!mounted)return;
        if (draft.picked.isEmpty && (draft.options.isNotEmpty || widget.settings.setupComplete)) {
          message='Choose an available news source or add a custom RSS feed.';
          return;
        }
        for (final row in draft.picked.where((r) => r['custom'] == true)) {
          final topic = row['category'] as String;
          if (!supported.contains(topic)) supported.add(topic);
          topics.add(topic);
        }
      }
      if(step>=3 && step<6 && chooseAudio){
          step++;
          return;
        }
        final editing = widget.settings.setupComplete;
        tech.event(Op.interests);
        await widget.settings.saveSetup(
          place,
          supported.where(topics.contains).toList(),
          cities.toList(),
          detected,
          sources: choicesDraft!.snapshot(),
          audio:chooseAudio?audio!.snapshot():null,
          selectAll: supported.isNotEmpty && topics.length == supported.length,
        );
        if (!mounted) return;
        if(chooseAudio)audio!.apply();
        widget.settings.updateCatalogue(country, choicesDraft!.picked);
        if (widget.onSaved != null) {
          widget.onSaved!();
        } else if (editing) {
          Navigator.pop(context);
        }
    } on Object catch (error, stack) {
      tech.event(Op.settingsSave, error: error, stack: stack);
      debugPrint('Setup step $step failed: ${error.runtimeType}');
      message = step == 1 ? 'Could not load this catalogue. Try again.'
          : 'Could not save to device storage. Check free space and retry.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  void back() {
    if (busy) return;
    if (step == 0 || widget.manageSources && step <= 2) {
      if (widget.onCancel != null) {
        widget.onCancel!();
      } else {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _cancelDetection();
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
              if (identical(group, cities)) {
                _cancelDetection();
                choicesDraft = null;
              }
            }),
    );
    return PopScope(
      canPop: widget.onCancel == null && step == 0 && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy && (step > 0 || widget.onCancel != null)) back();
      },
      child: Scaffold(
        body: SetupCanvas(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if(!widget.settings.setupComplete) SetupHeader(
                step: step,
                busy: busy,
                back: step > 0 || widget.settings.setupComplete ? back : null,
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: step==3||step>=4?8:16),
                child: Row(children:[
                  if(widget.settings.setupComplete) IconButton(icon:const Icon(Icons.arrow_back),onPressed:busy?null:back),
                  Expanded(child:Text(
                  ['Your country', 'Your region', 'Your interests', 'News Sources',...audioKinds.values][step],
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ))]),
              ),
              if (step == 3 || step >= 4)
                Expanded(child: IgnorePointer(ignoring: busy, child: SourcePicker(
                  key:ValueKey(step),news:step==3?choicesDraft:null,
                  audio:step>=4?audio:null,kind:step>=4?audioKinds.keys.elementAt(step-4):'radio',platform: widget.platform,
                  onChange: () => setState(() => message = ''),
                  onConfirm: next, busy:busy,
                )))
              else Flexible(
                child: SetupGlass(
                  child: ListView(
                    key: ValueKey(step),
                    shrinkWrap: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (step == 0)
                        for (final code in rssCountries.keys) ...[
                          if (code != 'CA') Divider(height: 1, color: line),
                          option(
                            rssCountries[code]!,
                            flags[rssCountries.keys.toList().indexOf(code)],
                            country == code,
                            () => setState(() {
                              if (country != code) {
                                country = code;
                                _chooseRegion(null);
                              }
                              _startCountry();
                            }),
                          ),
                        ],
                      if (step == 1) ...[
                        TextButton.icon(
                          onPressed: busy || _detecting ? null : detect,
                          icon: _detecting
                              ? SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: tint),
                                )
                              : Icon(Icons.my_location_rounded, color: tint),
                          label: Text(
                            _detecting ? 'Detecting location…' : 'Detect location',
                            style: TextStyle(color: tint),
                          ),
                        ),
                        if (region != null)
                          Text(
                            region!.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        if (available.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [for (final city in available) pill(city, cities)],
                            ),
                          ),
                        const SizedBox(height: 8),
                        TextField(
                          key: ValueKey(detected),
                          enabled: !busy,
                          onChanged: (s) => setState(() => query = s.trim()),
                          decoration: InputDecoration(
                            hintText: 'Find province, state or region',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: ink.withValues(alpha: .055),
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(16),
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
                            () => setState(() {
                              _cancelDetection();
                              _chooseRegion(r);
                            }),
                          ),
                      ],
                      if (step == 2) ...[
                        if (supported.isNotEmpty) Row(
                          children: [
                            Expanded(child: Text('${topics.length} selected')),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(() {
                                      if (topics.length == supported.length) {
                                        topics.clear();
                                      } else {
                                        topics.addAll(supported);
                                      }
                                    }),
                              child: Text(
                                topics.length == supported.length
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
                            for (final topic in supported)
                              pill(topic, topics),
                          ],
                        ),
                        if (supported.isEmpty)
                          const Text('No catalogue available. Add a custom feed on the next screen.')
                        else if (topics.isEmpty)
                          const Text(
                            'Choose at least one interest to see news sources.',
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (message.isNotEmpty)
                Text(message, textAlign: TextAlign.center),
              if (step < 3) ...[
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
                onPressed: busy || step == 1 && region == null || step == 2 && supported.isNotEmpty && topics.isEmpty ? null : next,
                child: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        step < 3 || step==3 && chooseAudio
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
            ],
          ),
        ),
      ),
    );
  }
}
