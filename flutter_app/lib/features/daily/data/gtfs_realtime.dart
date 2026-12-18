import 'dart:convert';
import 'dart:typed_data';

typedef GtfsArrival = ({String route, String stop, int time});
typedef GtfsAlert = ({
  String title,
  Set<String> routes,
  bool ferry,
  bool construction,
});

class GtfsRealtime {
  GtfsRealtime(Uint8List bytes, DateTime now)
    : _feed = _Fields(bytes),
      _seconds = now.millisecondsSinceEpoch ~/ 1000;

  final _Fields _feed;
  final int _seconds;

  bool _fresh(int maxAge) {
    final header = _feed.messages(1).firstOrNull;
    final timestamp = header?.integer(3);
    return header?.integer(2) != 1 &&
        timestamp != null &&
        timestamp <= _seconds + 60 &&
        timestamp >= _seconds - maxAge;
  }

  Iterable<GtfsArrival> arrivals(Set<String> nearby) sync* {
    if (!_fresh(180)) return;
    for (final entity in _feed.messages(2)) {
      if (entity.integer(2) == 1) continue;
      for (final trip in entity.messages(3)) {
        final descriptor = trip.messages(1).firstOrNull;
        final relation = descriptor?.integer(4);
        if (relation == 3 || relation == 7) continue;
        final route = descriptor?.text(5) ?? '';
        if (route.isEmpty) continue;
        for (final stop in trip.messages(2)) {
          final id = stop.text(4);
          final relation = stop.integer(5);
          if (!nearby.contains(id) || relation == 1 || relation == 2) continue;
          final time =
              stop.messages(2).firstOrNull?.integer(2) ??
              stop.messages(3).firstOrNull?.integer(2);
          if (time != null && time > _seconds && time < _seconds + 7200) {
            yield (route: route, stop: id, time: time);
          }
        }
      }
    }
  }

  Iterable<GtfsAlert> alerts() sync* {
    if (!_fresh(1800)) return;
    for (final entity in _feed.messages(2)) {
      if (entity.integer(2) == 1) continue;
      for (final alert in entity.messages(5)) {
        final periods = alert.messages(1).toList();
        if (periods.isNotEmpty &&
            !periods.any(
              (period) =>
                  (period.integer(1) ?? 0) <= _seconds &&
                  (period.integer(2) ?? _seconds + 1) > _seconds,
            )) {
          continue;
        }
        final translations = alert
            .messages(10)
            .expand((value) => value.messages(1))
            .toList();
        final translated =
            translations
                .where((value) => value.text(2).startsWith('en'))
                .firstOrNull ??
            translations.firstOrNull;
        final title = translated?.text(1).trim() ?? '';
        if (title.isEmpty) continue;
        final affected = alert.messages(5).toList();
        yield (
          title: title,
          routes: affected
              .map((item) => item.text(2))
              .where((id) => id.isNotEmpty)
              .toSet(),
          ferry: affected.any((item) => item.integer(3) == 4),
          construction: alert.integer(6) == 10,
        );
      }
    }
  }
}

// GTFS message reader for the integer and length-delimited fields used above.
class _Fields {
  _Fields(Uint8List bytes) {
    var cursor = 0;
    int varint() {
      var value = 0;
      for (var shift = 0; shift < 64 && cursor < bytes.length; shift += 7) {
        final byte = bytes[cursor++];
        value |= (byte & 127) << shift;
        if (byte < 128) return value;
      }
      throw const FormatException('Invalid GTFS-RT varint');
    }

    while (cursor < bytes.length) {
      final tag = varint();
      if (tag <= 0) throw const FormatException('Invalid GTFS-RT field');
      Object? value;
      switch (tag & 7) {
        case 0:
          value = varint();
        case 1:
          cursor += 8;
        case 2:
          final size = varint();
          final end = cursor + size;
          if (size < 0 || end > bytes.length) {
            throw const FormatException('Invalid GTFS-RT field length');
          }
          value = Uint8List.sublistView(bytes, cursor, end);
          cursor = end;
        case 5:
          cursor += 4;
        default:
          throw const FormatException('Unknown GTFS-RT wire type');
      }
      if (cursor > bytes.length) {
        throw const FormatException('Truncated GTFS-RT field');
      }
      if (value != null) (_values[tag >> 3] ??= []).add(value);
    }
  }

  final Map<int, List<Object>> _values = {};
  int? integer(int field) => _values[field]?.whereType<int>().firstOrNull;
  String text(int field) {
    final bytes = _values[field]?.whereType<Uint8List>().firstOrNull;
    return bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
  }

  Iterable<_Fields> messages(int field) =>
      (_values[field] ?? []).whereType<Uint8List>().map(_Fields.new);
}
