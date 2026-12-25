import 'package:flutter/widgets.dart';

import '../../../services/ads/ads_manager.dart';

/// Decides when an ad slot may take up its space.
///
/// A slot that closed because no ad came, or that waited for a late SDK start,
/// may only open again below the visible part of the page. Opening in or above
/// it would move what the user is about to tap, and AdMob counts taps on ads
/// made by mistake as invalid traffic.
mixin AdPlace<T extends StatefulWidget> on State<T> {
  /// Built once the SDK was running: part of a page that is only now opening.
  final bool _builtReady = AdsManager.instance.isInitialized;
  bool _opened = false;

  void markOpened() => _opened = true;

  bool get mayOpen {
    final moves = _opened || (!_builtReady && AdsManager.instance.startedLate);
    return !moves || _isBelowScreen;
  }

  bool get _isBelowScreen {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    // Not a number for a list row that is kept alive but not laid out.
    final top = box.localToGlobal(Offset.zero).dy;
    return top.isFinite && top >= MediaQuery.sizeOf(context).height;
  }
}
