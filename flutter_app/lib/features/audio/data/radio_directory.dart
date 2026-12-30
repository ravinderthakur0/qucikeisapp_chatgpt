import 'package:quickies/core/data/technical_log.dart';

import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../news/data/rss_health.dart';
import '../domain/audio_filter_options.dart';
import '../domain/audio_normalization.dart';
import '../domain/radio_station.dart';
import '../domain/spoken_search.dart';
import 'published_audio.dart';

class StationPage {
  const StationPage(
    this.stations, {
    this.hasMore = false,
    this.broadened = false,
  });

  final List<RadioStation> stations;
  final bool hasMore;
  final bool broadened;
}

class RadioDirectory {
  RadioDirectory(
    this.http,
    this.store,
    this.assets,
    this.published, {
    this.filters,
    this.health,
  });

  final BoundedHttp http;
  final RssHealth? health;
  final DocumentStore store;
  final AssetBundle assets;
  final PublishedAudio published;
  final AudioFilterOptions? filters;
  static const int _localLimit = 12;
  Future<List<RadioStation>> selectedStations() async {
    await published.loaded;
    return deduplicateStations(
      [
        ...published.importedRadio,
        ...await local(Buckets.manualStations),
      ].where(published.visibleStation),
    );
  }

  Future<List<RadioStation>> previewStations(String country) async =>
      (await selectedStations()).take(6).toList();

  Future<AudioFilterOptions> filterOptions(AudioFilterOptions base) async {
    final Set<String> countries = <String>{};
    final Set<String> languages = <String>{};
    for (final RadioStation station in await selectedStations()) {
      if (station.country.isNotEmpty) {
        countries.add(station.country.toUpperCase());
      }
      languages.addAll(splitLanguageCodes(station.language));
    }
    return base.filtered(
      allowedCountries: countries,
      allowedLanguages: languages,
    );
  }

  Future<StationPage> search(
    RadioFilter filter,
    int page, {
    void Function(List<RadioStation>)? onBundled,
    bool Function()? shouldFetchRemote,
    Future<void>? cancellation,
  }) async {
    List<RadioStation> visible(List<RadioStation> rows) =>
        rows.where(published.visibleStation).toList();
    StationPage filtered(StationPage page) => StationPage(
      visible(page.stations),
      hasMore: page.hasMore,
      broadened: page.broadened,
    );
    final exact = filtered(
      await _search(
        filter,
        page,
        onBundled: (rows) => onBundled?.call(visible(rows)),
        shouldFetchRemote: shouldFetchRemote,
        cancellation: cancellation,
      ),
    );
    if (page > 0 || filter.query.trim().isEmpty || exact.stations.isNotEmpty) {
      return exact;
    }
    final unfiltered = RadioFilter(query: filter.query);
    if (filter.category.isNotEmpty ||
        filter.language.isNotEmpty ||
        filter.languageCode.isNotEmpty ||
        filter.country.isNotEmpty) {
      final broad = await _search(
        unfiltered,
        0,
        shouldFetchRemote: shouldFetchRemote,
        cancellation: cancellation,
      );
      if (broad.stations.isNotEmpty) {
        return StationPage(visible(broad.stations), broadened: true);
      }
    }
    // Only use approximate metadata matches when the strict query found nothing.
    if (cancellation != null && shouldFetchRemote?.call() == false) return exact;
    final candidates = await selectedStations();
    final fuzzy = await _rank(visible(candidates), filter.query, matchedOnly: true, current: cancellation == null ? null : shouldFetchRemote);
    return StationPage(fuzzy.take(20).toList(), broadened: fuzzy.isNotEmpty);
  }

  Future<List<RadioStation>> _rank(
    Iterable<RadioStation> stations,
    String term, {
    bool matchedOnly = false,
    bool Function()? current,
    RadioFilter? filter,
  }) async {
    final search = SpokenSearch(term);
    final rows = <(RadioStation,int,int)>[];
    for (final (index, station) in stations.indexed) {
      if (index % 128 == 127) {
        await Future<void>.delayed(Duration.zero);
        if (current != null && !current()) return [];
      }
      if (filter != null && !filter.matches(station)) continue;
      final score = term.trim().isEmpty ? 0 : search.relevanceFor(
        station.item.title, station.item.publisher, station.subtitle);
      rows.add((station,score,index));
    }
    rows.sort(
          (a, b) => a.$2 == b.$2 ? a.$3.compareTo(b.$3) : b.$2.compareTo(a.$2),
        );
    return [
      for (final row in rows)
        if (!matchedOnly || row.$2 > 0) row.$1,
    ];
  }

  Future<StationPage> _search(
    RadioFilter filter,
    int page, {
    void Function(List<RadioStation>)? onBundled,
    bool Function()? shouldFetchRemote,
    Future<void>? cancellation,
  }) async {
    await published.loaded;
    if (filter.query.isEmpty && filter.category.isEmpty && filter.country.isEmpty &&
        filter.language.isEmpty && filter.languageCode.isEmpty) {
      final end = (page + 1) * _localLimit;
      final items = deduplicateStations(published.importedRadio.where(published.visibleStation).take(end + 1));
      if (items.length > end) {
        final result = items.skip(page * _localLimit).take(_localLimit).toList();
        if (page == 0) onBundled?.call(result);
        return StationPage(result, hasMore: true);
      }
    }
    final selected = await selectedStations();
    final rows =
        filter.query.isEmpty &&
            filter.category.isEmpty &&
            filter.country.isEmpty &&
            filter.language.isEmpty &&
            filter.languageCode.isEmpty
        ? selected
        : await _rank(selected, filter.query, filter: filter, current: cancellation == null ? null : shouldFetchRemote);
    final offset = page * _localLimit;
    final result = rows.skip(offset).take(_localLimit).toList();
    if (page == 0) onBundled?.call(result);
    return StationPage(result, hasMore: rows.length > offset + result.length);
  }

  Future<List<RadioStation>> local(String bucket) => audioCache(() async {
    final stations = <RadioStation>[];
    for (final row in await store.read(bucket)) {
      try {
        stations.add(RadioStation.fromJson(row.payload));
      } on Object catch (error, stack) {
        tech.event(Op.radio, source: Origin.cache, error: error, stack: stack);
      }
    }
    return bucket == Buckets.manualStations
        ? stations
        : stations.where(published.visibleStation).toList();
  }, <RadioStation>[]);

  Future<void> save(String bucket, RadioStation station) => store.put(
    bucket,
    StoredDocument(station.item.id, station.toJson(), DateTime.now()),
  );

  Future<void> remove(String bucket, RadioStation station) =>
      store.delete(bucket, station.item.id);
}
