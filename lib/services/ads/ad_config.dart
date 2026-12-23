import 'dart:io';

import 'package:flutter/foundation.dart';

/// Central place for AdMob unit IDs and global ad behavior.
///
/// Release builds serve the real units below; everything else gets Google's
/// official test units (see [useTestAds]). Never click your own live ads — it violates AdMob
/// policy and can get the account banned.
class AdConfig {
  AdConfig._();

  /// Debug/profile builds always use Google's test units so running the app
  /// on your own phone never generates live (invalid) impressions or clicks.
  /// Only release builds serve real ads, unless [testerMode] is on.
  static bool get useTestAds => !kReleaseMode || _testBuild || testerMode;

  /// Set by CI for the public "latest build" APK, which testers sideload:
  /// `flutter build apk --release --dart-define=TEST_ADS=true`.
  static const bool _testBuild = bool.fromEnvironment('TEST_ADS');

  /// Per-phone switch for using a live release build safely (long-press the
  /// app logo on the About screen). Loaded by `AdsManager.init`.
  static bool testerMode = false;

  /// Hashed IDs of your own phones / testers' phones. Even in release builds
  /// these devices get test ads. Find the ID in logcat after an ad request:
  /// "Use RequestConfiguration.Builder().setTestDeviceIds(Arrays.asList("...")"
  static const List<String> testDeviceIds = <String>[];

  // --- Google's official test unit IDs (safe to ship while testing) ---
  static const _testBannerAndroid = 'ca-app-pub-3940256099942544/9214589741';
  static const _testBannerIos = 'ca-app-pub-3940256099942544/2435281174';
  static const _testInterstitialAndroid =
      'ca-app-pub-3940256099942544/1033173712';
  static const _testInterstitialIos = 'ca-app-pub-3940256099942544/4411468910';
  static const _testRewardedAndroid = 'ca-app-pub-3940256099942544/5224354917';
  static const _testRewardedIos = 'ca-app-pub-3940256099942544/1712485313';
  static const _testNativeAndroid = 'ca-app-pub-3940256099942544/2247696110';
  static const _testNativeIos = 'ca-app-pub-3940256099942544/3986624511';

  // --- Real production unit IDs (Android). iOS reuses them since this build
  //     targets Android; add separate iOS units if you ship to iOS. ---
  static const _prodBannerAndroid = 'ca-app-pub-6621171335214437/8858116499';
  static const _prodBannerIos = 'ca-app-pub-6621171335214437/8858116499';
  static const _prodInterstitialAndroid =
      'ca-app-pub-6621171335214437/2521984455';
  static const _prodInterstitialIos = 'ca-app-pub-6621171335214437/2521984455';
  static const _prodRewardedAndroid = 'ca-app-pub-6621171335214437/6231953156';
  static const _prodRewardedIos = 'ca-app-pub-6621171335214437/6231953156';
  static const _prodNativeAndroid = 'ca-app-pub-6621171335214437/8895821116';
  static const _prodNativeIos = 'ca-app-pub-6621171335214437/8895821116';

  static const _testRewardedInterstitialAndroid =
      'ca-app-pub-3940256099942544/5354046379';
  static const _testRewardedInterstitialIos =
      'ca-app-pub-3940256099942544/6978759866';
  static const _prodRewardedInterstitialAndroid =
      'ca-app-pub-6621171335214437/4549098527';
  static const _prodRewardedInterstitialIos =
      'ca-app-pub-6621171335214437/4549098527';

  static bool get _android => Platform.isAndroid;

  static String _pick(String testA, String testI, String prodA, String prodI) {
    if (useTestAds) return _android ? testA : testI;
    return _android ? prodA : prodI;
  }

  static String get bannerUnit => _pick(
      _testBannerAndroid, _testBannerIos, _prodBannerAndroid, _prodBannerIos);
  static String get interstitialUnit => _pick(_testInterstitialAndroid,
      _testInterstitialIos, _prodInterstitialAndroid, _prodInterstitialIos);
  static String get rewardedUnit => _pick(_testRewardedAndroid,
      _testRewardedIos, _prodRewardedAndroid, _prodRewardedIos);
  static String get nativeUnit => _pick(
      _testNativeAndroid, _testNativeIos, _prodNativeAndroid, _prodNativeIos);

  static String get rewardedInterstitialUnit => _pick(
      _testRewardedInterstitialAndroid,
      _testRewardedInterstitialIos,
      _prodRewardedInterstitialAndroid,
      _prodRewardedInterstitialIos);

  /// Rewarded-interstitial offer: shown on every Nth page open, never more
  /// often than [rewardedInterstitialMinGap], and the reward is this much
  /// ad-free time.
  static const int rewardedInterstitialEveryNPages = 3;
  static const Duration rewardedInterstitialMinGap = Duration(minutes: 4);
  static const Duration rewardedInterstitialReward = Duration(minutes: 30);

  /// Show an interstitial at most once every N qualifying actions, and never
  /// more often than [interstitialMinGap]. Tuned for higher fill while staying
  /// within AdMob's UX expectations (avoid back-to-back full-screen ads).
  static const int interstitialEveryNActions = 4;
  static const Duration interstitialMinGap = Duration(minutes: 3);
}
