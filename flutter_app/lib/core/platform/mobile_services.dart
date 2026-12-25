import 'package:quickies/core/data/technical_log.dart';
import 'dart:ui' show PlatformDispatcher, Rect;

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'platform_services.dart';

class MobilePlatformServices extends MethodChannelPlatformServices {
  MobilePlatformServices();

  late final geocoding.Geocoding _geocoder = geocoding.Geocoding();
  final FlutterTts _speech = FlutterTts();
  String? _spokenText;
  LocationReading? _cachedLocation;
  DateTime? _locationTime;

  bool _requestingPermission = false;
  Future<LocationReading?>? _locationRequest;
  @override
  Future<LocationReading?> foregroundLocation({
    bool requestPermission = true,
  }) async {
    final pending = _locationRequest;
    if (pending != null) {
      final requested = _requestingPermission;
      final result = await pending;
      if (result != null || !requestPermission || requested) return result;
    }
    _requestingPermission = requestPermission;
    return _locationRequest ??= _locate(requestPermission: requestPermission)
        .timeout(const Duration(seconds: 48), onTimeout: () => null)
        .whenComplete(() {
          _locationRequest = null;
        });
  }

  Future<LocationReading?> _locate({bool requestPermission = true}) async {
    LocationPermission permission = await Geolocator.checkPermission().timeout(const Duration(seconds: 3));
    if (requestPermission && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission().timeout(const Duration(seconds: 30));
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      return null;
    }
    if (!await Geolocator.isLocationServiceEnabled().timeout(const Duration(seconds: 3))) return null;
    final DateTime now = DateTime.now();
    if (_locationTime case final DateTime time
        when now.difference(time) < const Duration(minutes: 5)) {
      return _cachedLocation;
    }

    Position? position;
    try {
      final Position? last = await Geolocator.getLastKnownPosition().timeout(const Duration(seconds: 2));
      if (last != null &&
          now.difference(last.timestamp) < const Duration(minutes: 15)) {
        position = last;
      }
    } on Exception {
      // A current fix is still available on platforms without last-known position.
    }
    try {
      position ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on Exception {
      return null;
    }
    geocoding.Placemark? mark;
    try {
      final List<geocoding.Placemark> results = await _geocoder
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 4));
      mark = results.firstOrNull;
    } on Object {
      // The platform geocoder may itself be unavailable.
      mark = null;
    }
    _cachedLocation = LocationReading(
      latitude: position.latitude,
      longitude: position.longitude,
      country: mark?.isoCountryCode,
      region: mark?.administrativeArea,
      city: mark?.locality,
    );
    if (mark != null) _locationTime = now;
    return _cachedLocation;
  }

  @override
  Future<void> openLink(Uri url) => tech.run(Op.externalLink, () => _openLink(url));

  Future<void> _openLink(Uri url) async {
    if (!<String>{'https', 'http', 'mailto'}.contains(url.scheme) ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw PlatformException(
        code: 'open_link',
        message: 'Unable to open the link',
      );
    }
  }

  @override
  Future<void> share(String text) => tech.run(Op.share, () => _share(text));

  Future<void> _share(String text) async {
    final view = PlatformDispatcher.instance.views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    await SharePlus.instance.share(ShareParams(
      text: text,
      sharePositionOrigin: Rect.fromLTWH(size.width / 2, size.height / 2, 1, 1),
    ));
  }

  @override
  Future<void> readAloud(String text, {String? language}) async {
    if (_spokenText == text) {
      await stopReading();
      return;
    }
    await _speech.stop();
    _spokenText = text;
    if (language != null) await _speech.setLanguage(language);
    _speech.setCompletionHandler(() => _spokenText = null);
    await _speech.speak(text);
  }

  @override
  Future<void> stopReading() async {
    _spokenText = null;
    await _speech.stop();
  }
}
