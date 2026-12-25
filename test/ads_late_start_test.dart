// The first launch was offline, so the SDK only starts when the user returns.
// In its own file: the ads manager can only start once per process.
import 'package:ai_expense_tracker/core/widgets/ads/banner_ad_widget.dart';
import 'package:ai_expense_tracker/services/ads/ads_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads_test.dart' show banners, mockAds, settle;

void main() {
  testWidgets('a late start opens only slots below the screen', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Column(children: [
      BannerAdCard(key: ValueKey('seen')),
      SizedBox(height: 2000),
      BannerAdCard(key: ValueKey('below')),
    ])))));
    await settle(t);
    AdsManager.instance.refreshIfNeeded(); // no consent plugin here: fails
    await settle(t);
    expect(AdsManager.instance.startedLate, isTrue);
    mockAds();
    await settle(t);
    expect(banners, 1);
    expect(t.getSize(find.byKey(const ValueKey('seen'))).height, 0);
    expect(t.getSize(find.byKey(const ValueKey('below'))).height,
        greaterThan(60));
  });
}
