import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'platform_services.dart';

class MobilePlatformServices extends MethodChannelPlatformServices {
  MobilePlatformServices();

  final geocoding.Geocoding _geocoder = geocoding.Geocoding();
  final FlutterTts _speech = FlutterTts();
  String? _spokenText;

  @override
  Future<LocationReading?> foregroundLocation({bool requestPermission = true}) async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (requestPermission && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) return null;
    if (!await Geolocator.isLocationServiceEnabled()) return null;

    Position? position;
    try {
      position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 8),
      ));
    } on Exception {
      final Position? previous = await Geolocator.getLastKnownPosition();
      if (previous != null && DateTime.now().difference(previous.timestamp) < const Duration(minutes: 3)) {
        position = previous;
      }
    }
    if (position == null) return null;
    geocoding.Placemark? mark;
    try {
      final List<geocoding.Placemark> results = await _geocoder.placemarkFromCoordinates(
        position.latitude, position.longitude,
      ).timeout(const Duration(seconds: 4));
      mark = results.firstOrNull;
    } on Exception {
      mark = null;
    }
    return LocationReading(
      latitude: position.latitude, longitude: position.longitude,
      country: mark?.isoCountryCode, region: mark?.administrativeArea, city: mark?.locality,
    );
  }

  @override
  Future<void> openLink(Uri url) async {
    if (!<String>{'https', 'http', 'mailto'}.contains(url.scheme) ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw PlatformException(code: 'open_link', message: 'Unable to open the link');
    }
  }

  @override
  Future<void> share(String text) async {
    await SharePlus.instance.share(ShareParams(text: text));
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
