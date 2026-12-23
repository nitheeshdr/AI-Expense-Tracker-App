import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

import '../../app/providers.dart';
import '../../core/design/spacing.dart';
import '../../core/settings/settings.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ads/banner_ad_widget.dart';
import '../../core/widgets/ads/native_ad_widget.dart';
import '../../core/widgets/app_sheet.dart';
import '../../features/sms_import/sms_import_sheet.dart';
import '../../core/widgets/ads/rewards_card.dart';
import '../../services/ads/ads_manager.dart';
import '../../services/ads/rewards_service.dart';
import '../../services/auth/auth_service.dart';
import '../../services/export/export_service.dart';
import '../../services/security/app_lock_service.dart';
import 'about_screen.dart';
import 'groq_key_sheet.dart';

class ProfileScreen extends ConsumerWidget {
  /// Called when the back arrow is tapped. Profile is reached via a
  /// floating button that swaps the shell's tab index rather than a
  /// Navigator push, so there's no automatic back button — pass this to
  /// return to whichever tab opened it. Omit for a plain title (e.g. if
  /// Profile is ever hosted as a real navigable route instead).
  final VoidCallback? onBack;
  const ProfileScreen({super.key, this.onBack});

  Future<void> _signIn(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await AuthService.instance.signInWithGoogle();
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final keyAsync = ref.watch(groqKeyProvider);
    final hasKey = (keyAsync.value ?? '').isNotEmpty;
    final user = ref.watch(authUserProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: false,
        leading: onBack == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: onBack,
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 110),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: cs.primaryContainer,
                    foregroundColor: cs.onPrimaryContainer,
                    backgroundImage: user?.photoURL != null
                        ? NetworkImage(user!.photoURL!)
                        : null,
                    child: user?.photoURL != null
                        ? null
                        : const Icon(Icons.person, size: 30),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            user != null
                                ? (user.displayName ?? user.email ?? 'Signed in')
                                : 'Guest',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                            user?.email ?? 'Base currency · ${s.currency}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant)),
                        if (user == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.login, size: 18),
                              label: const Text('Sign in with Google'),
                              onPressed: () => _signIn(context),
                            ),
                          )
                        else
                          TextButton(
                            style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 32)),
                            onPressed: () => AuthService.instance.signOut(),
                            child: const Text('Sign out'),
                          ),
                      ],
                    ),
                  ),
                  Chip(
                    avatar: Icon(
                        hasKey ? Icons.auto_awesome : Icons.power_off_outlined,
                        size: 16),
                    label: Text(hasKey ? 'AI on' : 'AI off'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const BannerAdCard(),
          const SizedBox(height: AppSpacing.sm),

          _GroupLabel('Data'),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.sms_outlined),
                title: const Text('Import from SMS'),
                subtitle: const Text('Auto-detect bank & UPI transactions'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showSmsImportSheet(context, ref),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: const Text('Export as CSV'),
                subtitle: const Text('Share all transactions as a spreadsheet'),
                trailing: const Icon(Icons.ios_share),
                onTap: () => _exportCsv(context, ref),
              ),
            ]),
          ),
          const SizedBox(height: AppSpacing.md),

          _GroupLabel('AI'),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: const Text('Groq API key'),
                subtitle: Text(hasKey
                    ? 'Connected — assistant unlocked'
                    : 'Add a key for conversational AI'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showGroqKeySheet(context, ref),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.card_giftcard_outlined),
                title: const Text('Unlock a premium AI report'),
                subtitle: const Text('Watch a short ad to generate one'),
                trailing: const Icon(Icons.play_circle_outline),
                onTap: () => _unlockWithRewarded(context, ref),
              ),
            ]),
          ),
          const SizedBox(height: AppSpacing.md),

          _GroupLabel('Appearance'),
          Card(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    const Icon(Icons.brightness_6_outlined),
                    const SizedBox(width: 16),
                    const Expanded(child: Text('Theme')),
                    SegmentedButton<AppThemeMode>(
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                            value: AppThemeMode.system, icon: Icon(Icons.brightness_auto, size: 18)),
                        ButtonSegment(
                            value: AppThemeMode.light, icon: Icon(Icons.light_mode, size: 18)),
                        ButtonSegment(
                            value: AppThemeMode.dark, icon: Icon(Icons.dark_mode, size: 18)),
                      ],
                      selected: {s.themeMode},
                      onSelectionChanged: (sel) => ctrl.setThemeMode(sel.first),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.currency_exchange_outlined),
                title: const Text('Currency'),
                subtitle: Text('${Money.symbols[s.currency] ?? ''} ${s.currency}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _pickCurrency(context, ref),
              ),
            ]),
          ),
          const SizedBox(height: AppSpacing.md),

          _GroupLabel('Privacy'),
          Card(
            child: Column(children: [
              // Plain Material Switch, NOT LiquidGlassSwitch: re-tested twice
              // more (once bare, once with ScrollConfiguration's overscroll
              // disabled — the fix that resolved the analogous black-screen
              // bug elsewhere). Both times, scrolling this screen with it in
              // place still reset the shell's tab state back to Home
              ListTile(
                leading: const Icon(Icons.fingerprint),
                title: const Text('App lock'),
                subtitle: const Text('Biometric / device credential on open'),
                trailing: Align(
                  alignment: Alignment.center,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: LiquidGlassSwitch(
                    activeColor: cs.primary,
                    value: s.appLockEnabled,
                    onChanged: (v) => _toggleAppLock(context, ref, v),
                  ),
                ),
                onTap: () => _toggleAppLock(context, ref, !s.appLockEnabled),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Hide balances'),
                trailing: Align(
                  alignment: Alignment.center,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: LiquidGlassSwitch(
                    activeColor: cs.primary,
                    value: s.hideBalances,
                    onChanged: (v) =>
                        ctrl.update((x) => x.copyWith(hideBalances: v)),
                  ),
                ),
                onTap: () =>
                    ctrl.update((x) => x.copyWith(hideBalances: !s.hideBalances)),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.vibration_outlined),
                title: const Text('Haptics'),
                trailing: Align(
                  alignment: Alignment.center,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: LiquidGlassSwitch(
                    activeColor: cs.primary,
                    value: s.hapticsEnabled,
                    onChanged: (v) =>
                        ctrl.update((x) => x.copyWith(hapticsEnabled: v)),
                  ),
                ),
                onTap: () => ctrl
                    .update((x) => x.copyWith(hapticsEnabled: !s.hapticsEnabled)),
              ),
            ]),
          ),
          const SizedBox(height: AppSpacing.md),

          const NativeAdCard(),
          const SizedBox(height: AppSpacing.md),

          _GroupLabel('Rewards'),
          const RewardsCard(),
          const SizedBox(height: AppSpacing.md),

          _GroupLabel('About'),
          FutureBuilder<bool>(
            future: AdsManager.instance.isPrivacyOptionsRequired(),
            builder: (context, snap) => snap.data != true
                ? const SizedBox.shrink()
                : Card(
                    child: ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy settings'),
                      subtitle: const Text('Change your ad consent choices'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: AdsManager.instance.showPrivacyOptions,
                    ),
                  ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('About & changelog'),
              subtitle: const Text('Version $kAppVersion · Nitheesh Rajendran'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AboutScreen())),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await RewardsService.instance.ensureAccess(context, RewardFeature.export)) {
      return;
    }
    try {
      final count = await ExportService.instance
          .shareCsv(ref.read(transactionRepoProvider));
      messenger.showSnackBar(
          SnackBar(content: Text('Exported $count transactions')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _toggleAppLock(
      BuildContext context, WidgetRef ref, bool enable) async {
    final messenger = ScaffoldMessenger.of(context);
    final ctrl = ref.read(settingsProvider.notifier);
    if (!enable) {
      // Require auth to turn the lock off.
      if (await AppLockService.instance.authenticate(
          reason: 'Confirm to disable app lock')) {
        await ctrl.update((x) => x.copyWith(appLockEnabled: false));
      }
      return;
    }
    if (!await AppLockService.instance.isAvailable()) {
      messenger.showSnackBar(const SnackBar(
          content: Text('No screen lock / biometrics set up on this device')));
      return;
    }
    // Verify once before enabling so the user can't lock themselves out.
    if (await AppLockService.instance
        .authenticate(reason: 'Confirm to enable app lock')) {
      await ctrl.update((x) => x.copyWith(appLockEnabled: true));
    }
  }

  Future<void> _unlockWithRewarded(BuildContext context, WidgetRef ref) =>
      generatePremiumReport(context, ref);

  Future<void> _pickCurrency(BuildContext context, WidgetRef ref) {
    const codes = ['INR', 'USD', 'EUR', 'GBP', 'AED', 'JPY'];
    return showAppSheet<void>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHeader(title: 'Base currency'),
          for (final code in codes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text(Money.symbols[code] ?? code)),
              title: Text(code),
              onTap: () {
                ref
                    .read(settingsProvider.notifier)
                    .update((x) => x.copyWith(currency: code));
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(
          left: AppSpacing.xs, bottom: AppSpacing.sm, top: AppSpacing.xs),
      child: Text(text.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.primary,
            letterSpacing: 0.8,
          )),
    );
  }
}
