import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

class DemoFeedAd extends ChangeNotifier {
  static const bool enabled = bool.fromEnvironment('QUICKIES_DEMO_ADS');
  static const int articleInterval = 7;

  NativeAd? _ready;
  NativeAd? _loading;
  bool _disposed = false;
  bool _requested = false;

  bool get ready => _ready != null;

  Future<void> preload() async {
    if (!enabled || _requested || _disposed) return;
    final TargetPlatform platform = defaultTargetPlatform;
    if (platform != TargetPlatform.android && platform != TargetPlatform.iOS) return;
    _requested = true;

    try {
      final Completer<void> consent = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
          if (!consent.isCompleted) consent.complete();
        }),
        (FormError error) {
          if (!consent.isCompleted) consent.complete();
        },
      );
      await consent.future.timeout(const Duration(seconds: 20));
      if (_disposed || !await ConsentInformation.instance.canRequestAds()) return;
      await MobileAds.instance.initialize().timeout(const Duration(seconds: 15));
      if (_disposed) return;
      final NativeAd ad = NativeAd(
        adUnitId: platform == TargetPlatform.iOS
            ? 'ca-app-pub-3940256099942544/3986624511'
            : 'ca-app-pub-3940256099942544/2247696110',
        request: const AdRequest(),
        nativeTemplateStyle: NativeTemplateStyle(templateType: TemplateType.medium),
        listener: NativeAdListener(
          onAdLoaded: (Ad loaded) {
            if (_disposed || !identical(loaded, _loading)) return;
            _ready = _loading;
            _loading = null;
            notifyListeners();
          },
          onAdFailedToLoad: (Ad failed, LoadAdError error) {
            if (!identical(failed, _loading)) return;
            _loading = null;
            unawaited(failed.dispose());
          },
        ),
      );
      _loading = ad;
      await ad.load();
    } on Exception catch (error) {
      final NativeAd? loading = _loading;
      _loading = null;
      unawaited(loading?.dispose());
      debugPrint('Quickies demo ad: ${error.runtimeType}');
    }
  }

  Widget buildAd() {
    final NativeAd ad = _ready!;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 400),
        child: SizedBox.expand(child: AdWidget(ad: ad)),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_loading?.dispose());
    unawaited(_ready?.dispose());
    _loading = null;
    _ready = null;
    super.dispose();
  }
}
