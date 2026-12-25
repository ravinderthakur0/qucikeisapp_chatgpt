import 'package:quickies/core/data/technical_log.dart';
import 'package:flutter/services.dart';

class LocationReading {
  const LocationReading({
    required this.latitude,
    required this.longitude,
    this.country,
    this.region,
    this.city,
  });

  final double latitude;
  final double longitude;
  final String? country;
  final String? region;
  final String? city;
}

abstract interface class PlatformServices {
  Future<LocationReading?> foregroundLocation({bool requestPermission = true});
  Future<void> openLink(Uri url);
  Future<void> share(String text);
  Future<void> copyText(String text);
  Future<void> readAloud(String text, {String? language});
  Future<void> stopReading();
  Future<Map<String, Object?>?> legacySnapshot();
}

class MethodChannelPlatformServices implements PlatformServices {
  const MethodChannelPlatformServices();

  static const MethodChannel _channel = MethodChannel('online.quickies/platform');

  @override
  Future<LocationReading?> foregroundLocation({bool requestPermission = true}) async {
    final Map<String, Object?>? reading =
        await _channel.invokeMapMethod<String, Object?>('foregroundLocation');
    final Object? latitude = reading?['latitude'];
    final Object? longitude = reading?['longitude'];
    if (latitude is! num || longitude is! num) return null;
    return LocationReading(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      country: reading?['country'] as String?,
      region: reading?['region'] as String?,
      city: reading?['city'] as String?,
    );
  }

  @override
  Future<void> openLink(Uri url) => tech.run(Op.externalLink, () => _channel.invokeMethod<void>('openLink', url.toString()));

  @override
  Future<void> share(String text) => tech.run(Op.share, () => _channel.invokeMethod<void>('share', text));

  @override
  Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));

  @override
  Future<void> readAloud(String text, {String? language}) => _channel.invokeMethod<void>(
    'readAloud', <String, Object?>{'text': text, 'language': language},
  );

  @override
  Future<void> stopReading() => _channel.invokeMethod<void>('stopReading');

  @override
  Future<Map<String, Object?>?> legacySnapshot() =>
      _channel.invokeMapMethod<String, Object?>('legacySnapshot');
}
