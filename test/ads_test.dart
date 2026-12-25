// Guards against invalid ad traffic: slots must not re-request ads when data
// refreshes or lists are filtered, and rewards must follow the ad closing.
import 'package:ai_expense_tracker/app/providers.dart';
import 'package:ai_expense_tracker/core/data/models.dart';
import 'package:ai_expense_tracker/core/widgets/ads/banner_ad_widget.dart';
import 'package:ai_expense_tracker/core/widgets/ads/native_ad_widget.dart';
import 'package:ai_expense_tracker/features/dashboard/dashboard_screen.dart';
import 'package:ai_expense_tracker/features/merchants/merchants_screen.dart';
import 'package:ai_expense_tracker/features/transactions/transactions_screen.dart';
import 'package:ai_expense_tracker/services/ads/ads_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

int banners = 0, natives = 0;
int? rewardedId, bannerId, nativeId, interstitialId;
int interstitialShows = 0;

void mockAds() {
  banners = natives = 0;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(instanceManager.channel, (c) async {
    switch (c.method) {
      case 'loadBannerAd':
        banners++;
        bannerId = (c.arguments as Map)['adId'] as int;
      case 'loadNativeAd':
        natives++;
        nativeId = (c.arguments as Map)['adId'] as int;
      case 'loadInterstitialAd':
        interstitialId = (c.arguments as Map)['adId'] as int;
      case 'showAdWithoutView':
        if ((c.arguments as Map)['adId'] == interstitialId) interstitialShows++;
      case 'loadRewardedAd':
        rewardedId = (c.arguments as Map)['adId'] as int;
      case 'AdSize#getAnchoredAdaptiveBannerAdSize':
        return 60;
    }
    return null;
  });
  AdsManager.instance.debugMarkReady();
}

Future<void> adEvent(WidgetTester t, int id, String name,
    [Map<String, Object?> extra = const {}]) async {
  final data = instanceManager.channel.codec.encodeMethodCall(
      MethodCall('onAdEvent', {'adId': id, 'eventName': name, ...extra}));
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      instanceManager.channel.name, data, (_) {});
  await t.pump();
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

TransactionEntity txn(int i) => TransactionEntity(
      id: 't$i',
      amount: 10.0 + i,
      type: TxnType.expense,
      category: 'Food',
      merchant: i.isEven ? 'swiggy$i' : 'zomato$i',
      date: DateTime.now().subtract(Duration(days: i)),
    );

Future<ProviderContainer> pumpScreen(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(600, 7000);
  // The test font is much larger than real ones and overflows small tiles.
  t.platformDispatcher.textScaleFactorTestValue = 0.5;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  mockAds();
  // A real async gap, so providers pass through their loading state.
  Future<T> later<T>(Ref ref, T v) async {
    ref.watch(dataRevisionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return v;
  }

  final c = ProviderContainer(overrides: [
    monthSummaryProvider.overrideWith((ref) => later(
        ref,
        const MonthSummary(
            income: 10,
            expense: 5,
            todayExpense: 1,
            totalExpense: 5,
            byCategory: [],
            topMerchants: [],
            daily: [],
            lastMonthExpense: 0))),
    recentTransactionsProvider
        .overrideWith((ref) => later(ref, <TransactionEntity>[])),
    allTransactionsProvider
        .overrideWith((ref) => later(ref, [for (var i = 0; i < 40; i++) txn(i)])),
    allMerchantsProvider.overrideWith((ref) => later(ref, [
          for (var i = 0; i < 20; i++)
            MerchantSummary(
                merchant: 'm$i',
                count: 1,
                sent: 1,
                received: 0,
                lastDate: DateTime.now()),
        ])),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
      container: c, child: MaterialApp(home: w)));
  await settle(t);
  return c;
}

Future<void> bump(WidgetTester t, ProviderContainer c) async {
  c.read(dataRevisionProvider.notifier).bump();
  await t.pump();
  await settle(t);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('dashboard keeps its ads across data refreshes', (t) async {
    final c = await pumpScreen(
        t,
        DashboardScreen(
            onSeeAllTransactions: () {},
            onOpenTab: (_) {},
            onAddExpense: () {},
            onImportSms: () {}));
    expect((banners, natives), (1, 1));
    for (var i = 0; i < 3; i++) {
      await bump(t, c);
    }
    expect((banners, natives), (1, 1));
  });

  testWidgets('activity keeps its ads across refresh, search and filters',
      (t) async {
    final c =
        await pumpScreen(t, const Scaffold(body: TransactionsScreen()));
    expect((banners, natives), (1, 2));
    await bump(t, c);
    for (final q in ['s', 'swiggy1', 'nothing matches', 'z', '']) {
      await t.enterText(find.byType(TextField).first, q);
      await settle(t);
    }
    for (final f in ['Income', 'All', 'Income', 'All']) {
      await t.tap(find.text(f).first);
      await settle(t);
    }
    expect((banners, natives), (1, 2));
  });

  testWidgets('merchants keeps its ads across refresh and search', (t) async {
    final c = await pumpScreen(t, const Scaffold(body: MerchantsScreen()));
    expect((banners, natives), (1, 2));
    await bump(t, c);
    for (final q in ['m1', 'm15', 'nothing matches', '']) {
      await t.enterText(find.byType(TextField).first, q);
      await settle(t);
    }
    expect((banners, natives), (1, 2));
  });

  testWidgets('banner reserves its height before the ad loads', (t) async {
    mockAds();
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: Column(children: [BannerAdCard()]))));
    await settle(t);
    final reserved = t.getSize(find.byType(BannerAdCard)).height;
    expect(reserved, greaterThan(60));

    // No fill: the space is given back and nothing is requested again.
    await adEvent(t, bannerId!, 'onAdFailedToLoad', {
      'loadAdError': LoadAdError(3, 'test', 'no fill', null),
    });
    expect(t.getSize(find.byType(BannerAdCard)).height, 0);
    await t.pump(const Duration(minutes: 10));
    expect(banners, 1);
  });

  testWidgets('a closed slot reopens only below the screen', (t) async {
    for (final (gap, reopens) in [(0.0, false), (2000.0, true)]) {
      mockAds();
      await t.pumpWidget(MaterialApp(
          key: ValueKey(gap),
          home: Scaffold(
              body: SingleChildScrollView(
                  child: Column(children: [
            SizedBox(height: gap),
            const BannerAdCard(),
            const NativeAdCard(),
          ])))));
      await settle(t);
      expect((banners, natives), (1, 1));
      for (final id in [bannerId!, nativeId!]) {
        await adEvent(t, id, 'onAdFailedToLoad', {
          'loadAdError': LoadAdError(3, 'test', 'no fill', null),
        });
      }
      expect(t.getSize(find.byType(BannerAdCard)).height, 0);
      expect(t.getSize(find.byType(NativeAdCard)).height, 0);
      AdsManager.instance.resumeTick.value++;
      await settle(t);
      expect((banners, natives), reopens ? (2, 2) : (1, 1));
      expect(t.getSize(find.byType(NativeAdCard)).height,
          reopens ? greaterThan(300) : 0);
    }
  });

  // Before the rewarded test: any closed full-screen ad starts the minimum gap.
  testWidgets('interstitial is paced and followed by no other prompt',
      (t) async {
    mockAds();
    final ads = AdsManager.instance;
    await adEvent(t, interstitialId!, 'onAdLoaded');
    for (var i = 0; i < 3; i++) {
      await ads.registerActionAndMaybeShow();
    }
    expect(interstitialShows, 0);
    await ads.registerActionAndMaybeShow();
    expect(interstitialShows, 1);
    await adEvent(t, interstitialId!, 'onAdDismissedFullScreenContent');
    await t.pump(const Duration(seconds: 1));
    await adEvent(t, interstitialId!, 'onAdLoaded');
    for (var i = 0; i < 8; i++) {
      await ads.registerActionAndMaybeShow();
    }
    expect(interstitialShows, 1, reason: 'within the minimum gap');
  });

  testWidgets('rewarded result waits for the ad to close', (t) async {
    mockAds();
    final ads = AdsManager.instance;

    Future<AdWatchResult> watch({required bool earn}) async {
      await adEvent(t, rewardedId!, 'onAdLoaded');
      final id = rewardedId!;
      AdWatchResult? result;
      ads.watchAds(1).then((r) => result = r);
      await t.pump();
      expect(result, isNull, reason: 'ad is still on screen');
      expect(ads.isReturningFromAd, isTrue);
      if (earn) {
        await adEvent(t, id, 'onRewardedAdUserEarnedReward',
            {'rewardItem': RewardItem(1, 'x')});
      }
      await adEvent(t, id, 'onAdDismissedFullScreenContent');
      await t.pump();
      return result!;
    }

    expect(await watch(earn: true), AdWatchResult.earned);
    expect(await watch(earn: false), AdWatchResult.dismissed);
  });

  testWidgets('going ad-free removes a visible ad slot', (t) async {
    mockAds();
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: Column(children: [BannerAdCard()]))));
    await settle(t);
    expect(t.getSize(find.byType(BannerAdCard)).height, greaterThan(0));
    // Last: the ad-free window stays active for the rest of this process.
    await AdsManager.instance.grantAdFree(const Duration(hours: 1));
    await t.pump();
    expect(t.getSize(find.byType(BannerAdCard)).height, 0);
  });
}
