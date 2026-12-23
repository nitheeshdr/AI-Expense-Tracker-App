/// What identifies a stored SMS transaction, without its editable fields.
class StoredSms {
  final String id;

  /// Whether the user changed the row after it was captured.
  final bool edited;
  const StoredSms(this.id, {this.edited = false});
}

/// Works out which inbox messages still need a row, and which rows are second
/// copies of a message.
///
/// A message caught live is stored under the time it was *handled*; the same
/// message read from the inbox carries the time the phone *stored* it. The ids
/// (`sms_<ms>_<amount>_<ref or merchant>`) therefore differ slightly, which
/// used to leave two rows for one payment.
///
/// Rows and messages are paired one-to-one, so two real payments of the same
/// amount to the same merchant moments apart both survive: each has its own
/// message. A row is only ever dropped when its message already has a row.
class SmsReconciler {
  SmsReconciler._();

  /// Longest expected gap between the live and inbox times of one message.
  static const window = Duration(minutes: 2);

  static final _idRe = RegExp(r'^sms_(\d+)_(\d+)_(.*)$', dotAll: true);

  static ({Set<String> insert, Set<String> delete}) reconcile({
    required Iterable<String> inboxIds,
    required Iterable<StoredSms> stored,
  }) {
    final inbox = inboxIds.toSet();
    final rows = {for (final s in stored) s.id: s};

    // Rows with no message of their own: live captures (or deleted messages).
    final liveByKey = <String, List<({String id, int ms})>>{};
    for (final id in rows.keys) {
      if (inbox.contains(id)) continue;
      final p = _parse(id);
      if (p != null) (liveByKey[p.key] ??= []).add((id: id, ms: p.ms));
    }

    // Every plausible (message, live row) pair, closest in time first.
    final pairs = <({String message, String live, int gap})>[];
    for (final message in inbox) {
      final p = _parse(message);
      if (p == null) continue;
      for (final live in liveByKey[p.key] ?? const []) {
        final gap = (live.ms - p.ms).abs();
        if (gap <= window.inMilliseconds) {
          pairs.add((message: message, live: live.id, gap: gap));
        }
      }
    }
    pairs.sort((a, b) => a.gap.compareTo(b.gap));

    final liveFor = <String, String>{};
    final usedLive = <String>{};
    for (final p in pairs) {
      if (liveFor.containsKey(p.message) || usedLive.contains(p.live)) continue;
      liveFor[p.message] = p.live;
      usedLive.add(p.live);
    }

    final insert = <String>{}, delete = <String>{};
    for (final message in inbox) {
      final own = rows[message];
      final live = rows[liveFor[message]];
      if (own == null) {
        if (live == null) insert.add(message);
      } else if (live != null) {
        // Two rows for one message: keep whichever the user edited, and both
        // if they edited both.
        if (!live.edited) {
          delete.add(live.id);
        } else if (!own.edited) {
          delete.add(own.id);
        }
      }
    }
    return (insert: insert, delete: delete);
  }

  /// Splits an id into its time and everything that is the same for both
  /// copies. Punctuation is ignored because the live path joins multi-part
  /// messages with slightly different spacing.
  static ({int ms, String key})? _parse(String id) {
    final m = _idRe.firstMatch(id);
    if (m == null) return null;
    final tail =
        m[3]!.toLowerCase().replaceAll(RegExp(r'[\s_.,\-]+'), '');
    return (ms: int.parse(m[1]!), key: '${m[2]}|$tail');
  }
}
