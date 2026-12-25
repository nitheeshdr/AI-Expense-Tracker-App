import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../services/ads/ad_config.dart';
import '../../../services/ads/ads_manager.dart';
import '../../design/app_theme.dart';
import '../../design/spacing.dart';
import '../../design/typography.dart';
import 'ad_place.dart';

/// Inline native ad that blends into feeds. Uses the plugin's medium native
/// template, themed to the app's colors/typography so it reads like a card in
/// the list rather than a jarring banner. The slot's height is reserved before
/// the request so a late ad never shifts rows under the user's finger; it
/// collapses if nothing could load, and reopens only off screen (see [AdPlace]).
///
/// In lists that filter or re-order, give each slot a stable [Key] and keep it
/// in the tree with [visible] false instead of removing it: removing it throws
/// the loaded ad away and the next filter change requests another one.
class NativeAdCard extends StatefulWidget {
  final bool visible;
  const NativeAdCard({super.key, this.visible = true});

  @override
  State<NativeAdCard> createState() => _NativeAdCardState();
}

class _NativeAdCardState extends State<NativeAdCard>
    with AutomaticKeepAliveClientMixin, AdPlace {
  // Keep the loaded ad alive while it's scrolled off-screen so scrolling
  // back doesn't fire a fresh ad request + impression every time.
  @override
  bool get wantKeepAlive => true;

  NativeAd? _ad;
  bool _loaded = false;
  bool _built = false;
  bool _requested = false;
  bool _loading = false;
  static const _adHeight = 360.0;
  int _attempts = 0;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    AdsManager.instance.ready.addListener(_kick);
    AdsManager.instance.resumeTick.addListener(_onResume);
    AdsManager.instance.changes.addListener(_onAdFreeChanged);
  }

  @override
  void didUpdateWidget(NativeAdCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // First time this slot becomes visible — not a retry of a failed load.
    if (widget.visible && !oldWidget.visible && !_requested) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _kick());
    }
  }

  /// Takes the ad down as soon as an ad-free window starts.
  void _onAdFreeChanged() {
    if (!mounted || !AdsManager.instance.isAdFreeActive) return;
    _retryTimer?.cancel();
    final old = _ad;
    if (old == null) return;
    setState(() {
      _ad = null;
      _loaded = false;
      _loading = false;
    });
    // Only after the AdWidget has left the tree.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_built) return;
    _built = true;
    // Post-frame: a load reserves the slot via setState.
    WidgetsBinding.instance.addPostFrameCallback((_) => _kick());
  }

  void _onResume() {
    if (_loaded || _loading) return;
    _attempts = 0;
    _retryTimer?.cancel();
    _kick();
  }

  void _kick() {
    if (mounted && _built && widget.visible && !_loaded && !_loading) _load();
  }

  void _load() {
    if (!AdsManager.instance.isInitialized ||
        AdsManager.instance.isAdFreeActive ||
        !mayOpen) {
      return;
    }
    _loading = true;
    _requested = true;
    markOpened();
    final c = AppTheme.of(context);
    final ad = NativeAd(
      adUnitId: AdConfig.nativeUnit,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.medium,
        mainBackgroundColor: c.surface,
        cornerRadius: AppRadii.lg,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFFFFFFFF),
          backgroundColor: c.accent,
          style: NativeTemplateFontStyle.bold,
          size: 15,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: c.textPrimary,
          style: NativeTemplateFontStyle.bold,
          size: 16,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: c.textSecondary,
          size: 13,
        ),
        tertiaryTextStyle: NativeTemplateTextStyle(
          textColor: c.textTertiary,
          size: 12,
        ),
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (!mounted || !identical(_ad, ad)) return;
          _loading = false;
          _attempts = 0;
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          debugPrint('Native failed: ${err.code} ${err.message}');
          if (!mounted || !identical(_ad, ad)) return;
          _loading = false;
          setState(() => _ad = null); // collapse the reserved slot
          if (AdsManager.isRetryable(err) && _attempts < 4) {
            _retryTimer?.cancel();
            _retryTimer = Timer(
              AdsManager.retryDelayJittered(_attempts++),
              _kick,
            );
          }
        },
      ),
    );
    setState(() => _ad = ad);
    ad.load();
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = AppTheme.of(context);
    if (_ad == null || AdsManager.instance.isAdFreeActive) {
      return const SizedBox.shrink();
    }
    return Offstage(
      offstage: !widget.visible,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, 6, 0, 2),
              child: Text(
                'SPONSORED · AD',
                style: AppType.caption.copyWith(
                  color: c.textTertiary,
                  fontSize: 9,
                ),
              ),
            ),
            SizedBox(
              height: _adHeight,
              child: _loaded ? AdWidget(ad: _ad!) : null,
            ),
          ],
        ),
      ),
    );
  }
}
