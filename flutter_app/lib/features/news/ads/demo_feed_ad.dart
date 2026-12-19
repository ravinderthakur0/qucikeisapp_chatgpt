import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';

// Only reserve a page once its ad is ready. Missing anchors leave consecutive articles.
Map<int, T> feedAdSlots<T>(
  int articleCount,
  int introCount,
  int interval,
  Map<int, T> ready,
) {
  final slots = <int, T>{};
  if (interval < 3 || interval > 30) return slots;
  for (var after = interval; after < articleCount; after += interval) {
    final ad = ready[after];
    if (ad != null) slots[introCount + after + slots.length] = ad;
  }
  return slots;
}

class DemoFeedAd extends ChangeNotifier {
  static const demo = bool.fromEnvironment('QUICKIES_DEMO_ADS');
  static const _production = bool.fromEnvironment('QUICKIES_PRODUCTION_ADS');
  static const bool enabled = demo || _production;
  static const primaryAndroidUnit = 'ca-app-pub-7539401624128726/4267008795';
  static const alternateAndroidUnit = 'ca-app-pub-7539401624128726/7709512394';
  DemoFeedAd({required this.colors, this.useAlternateAndroidUnit = false});
  final ColorScheme colors;
  final bool useAlternateAndroidUnit;

  static Future<bool>? _consent;
  static final privacyRequired = ValueNotifier<bool>(false);
  static void privacyOptions() => ConsentForm.showPrivacyOptionsForm((error) {
    _consent = null;
  });
  static Future<bool> _initialize() async {
    final consent = Completer<void>();
    void finish(FormError? error) {
      if (!consent.isCompleted) consent.complete();
    }

    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired(finish),
      finish,
    );
    await consent.future.timeout(const Duration(seconds: 20));
    privacyRequired.value =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    if (!await ConsentInformation.instance.canRequestAds()) return false;
    await MobileAds.instance.initialize().timeout(const Duration(seconds: 15));
    return true;
  }

  NativeAd? _ready;
  NativeAd? _loading;
  bool _disposed = false;
  bool _requested = false;

  bool placed = false;
  bool get ready => _ready != null;

  Future<void> preload() async {
    if (!enabled || _requested || _disposed) return;
    final TargetPlatform platform = defaultTargetPlatform;
    if (platform != TargetPlatform.android &&
        (platform != TargetPlatform.iOS || !demo)) {
      return;
    }
    _requested = true;

    try {
      if (!await (_consent ??= _initialize()) || _disposed) return;
      final NativeAd ad = NativeAd(
        adUnitId: platform == TargetPlatform.iOS
            ? 'ca-app-pub-3940256099942544/3986624511'
            : demo
            ? 'ca-app-pub-3940256099942544/2247696110'
            : useAlternateAndroidUnit
            ? alternateAndroidUnit
            : primaryAndroidUnit,
        request: const AdRequest(),
        nativeTemplateStyle: NativeTemplateStyle(
          templateType: TemplateType.medium,
          mainBackgroundColor: colors.surface,
          primaryTextStyle: NativeTemplateTextStyle(textColor: colors.onSurface, size: 20),
          secondaryTextStyle: NativeTemplateTextStyle(textColor: colors.onSurfaceVariant, size: 15),
          tertiaryTextStyle: NativeTemplateTextStyle(textColor: colors.onSurfaceVariant, size: 13),
          callToActionTextStyle: NativeTemplateTextStyle(
            textColor: Colors.white, backgroundColor: QuickiesColors.red,
          ),
        ),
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
      _consent = null;
      debugPrint('Quickies demo ad: ${error.runtimeType}');
    }
  }

  Widget buildAd(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400, maxHeight: 400),
            child: SizedBox.expand(child: AdWidget(ad: _ready!)),
          ),
        ),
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
