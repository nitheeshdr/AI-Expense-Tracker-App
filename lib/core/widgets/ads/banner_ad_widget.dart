import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../services/ads/ad_config.dart';
import '../../../services/ads/ads_manager.dart';
import '../../design/spacing.dart';
import 'ad_place.dart';

/// Standard anchored adaptive banner (~50-60dp tall) sized to the available
/// width (via LayoutBuilder).
///
/// The slot's full height is reserved *before* the ad is requested, so an ad
/// arriving late never pushes content down under the user's finger (a classic
/// source of accidental clicks). It collapses again if nothing could load.
///
/// Loading is resilient to a slow SDK start and to no-fill: it waits for
/// [AdsManager.ready] instead of giving up when built early, retries with
/// jittered backoff, and tries again whenever the app returns to the
/// foreground. A slot that closed reopens only off screen (see [AdPlace]).
class BannerAdCard extends StatefulWidget {
  const BannerAdCard({super.key});

  @override
  State<BannerAdCard> createState() => _BannerAdCardState();
}

class _BannerAdCardState extends State<BannerAdCard>
    with AutomaticKeepAliveClientMixin, AdPlace {
  // Keep the loaded ad alive while it's scrolled off-screen. Without this,
  // ListView disposes the slot and every scroll back fires a brand-new ad
  // request + impression — inflated traffic AdMob flags as invalid.
  @override
  bool get wantKeepAlive => true;

  BannerAd? _ad;

  /// Space held for the ad; null while there is nothing to show or wait for.
  AdSize? _slot;
  bool _loaded = false;
  int _width = 0;
  int _attempts = 0;
  bool _loading = false;
  Timer? _retryTimer;
  static const _maxAttempts = 4;

  @override
  void initState() {
    super.initState();
    AdsManager.instance.ready.addListener(_kick);
    AdsManager.instance.resumeTick.addListener(_onResume);
    AdsManager.instance.changes.addListener(_onAdFreeChanged);
  }

  @override
  void dispose() {
    AdsManager.instance.ready.removeListener(_kick);
    AdsManager.instance.resumeTick.removeListener(_onResume);
    AdsManager.instance.changes.removeListener(_onAdFreeChanged);
    _retryTimer?.cancel();
    _ad?.dispose();
    super.dispose();
  }

  void _onResume() {
    if (_loaded || _loading) return;
    _attempts = 0; // fresh start after a background trip
    _retryTimer?.cancel();
    _kick();
  }

  /// Takes the ad down as soon as an ad-free window starts.
  void _onAdFreeChanged() {
    if (!mounted || !AdsManager.instance.isAdFreeActive) return;
    _retryTimer?.cancel();
    final old = _ad;
    if (old == null && _slot == null) return;
    setState(() {
      _ad = null;
      _slot = null;
      _loaded = false;
      _loading = false;
    });
    // Only after the AdWidget has left the tree.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  void _kick() {
    if (mounted && !_loaded && !_loading) _load();
  }

  Future<void> _load() async {
    if (!mounted ||
        !AdsManager.instance.isInitialized ||
        AdsManager.instance.isAdFreeActive ||
        _width <= 0 ||
        !mayOpen) {
      return;
    }
    _loading = true;
    // ignore: deprecated_member_use
    final size = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(_width);
    if (size == null || !mounted || AdsManager.instance.isAdFreeActive) {
      _loading = false;
      return;
    }
    final ad = BannerAd(
      adUnitId: AdConfig.bannerUnit,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted || !identical(_ad, ad)) return;
          _attempts = 0;
          _loading = false;
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          debugPrint('Banner failed: ${err.code} ${err.message}');
          if (!mounted || !identical(_ad, ad)) return;
          _loading = false;
          setState(() {
            _ad = null;
            _slot = null;
          });
          if (AdsManager.isRetryable(err) && _attempts < _maxAttempts) {
            _retryTimer?.cancel();
            _retryTimer = Timer(
                AdsManager.retryDelayJittered(_attempts++), _kick);
          }
        },
      ),
    );
    markOpened();
    setState(() {
      _ad = ad;
      _slot = size;
    });
    await ad.load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.floor();
        if (w > 0 && w != _width) {
          final first = _width == 0;
          _width = w;
          if (first) WidgetsBinding.instance.addPostFrameCallback((_) => _kick());
        }
        final slot = _slot;
        if (slot == null || AdsManager.instance.isAdFreeActive) {
          return const SizedBox.shrink();
        }
        return Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10, bottom: 2),
                    child: Text('Sponsored',
                        style: TextStyle(
                            fontSize: 9,
                            letterSpacing: 0.4,
                            color: cs.onSurfaceVariant)),
                  ),
                ),
                SizedBox(
                  width: slot.width.toDouble(),
                  height: slot.height.toDouble(),
                  child: _loaded ? AdWidget(ad: _ad!) : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
