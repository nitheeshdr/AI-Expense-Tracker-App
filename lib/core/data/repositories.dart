import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../../services/sms/sms_reconciler.dart';
import '../db/app_database.dart';
import 'models.dart';

/// Read/write access to transactions plus the aggregate queries that power the
/// dashboard and analytics. All amounts are stored in the user's base currency.
class TransactionRepository {
  Future<List<TransactionEntity>> all({int? limit}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('transactions',
        orderBy: 'date DESC', limit: limit);
    return rows.map(TransactionEntity.fromMap).toList();
  }

  Future<List<TransactionEntity>> inRange(DateTime start, DateTime end) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'transactions',
      where: 'date >= ? AND date < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'date DESC',
    );
    return rows.map(TransactionEntity.fromMap).toList();
  }

  Future<void> upsert(TransactionEntity t) async {
    final db = await AppDatabase.instance.database;
    await db.insert('transactions', t.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Brings SMS transactions in line with the messages read from the inbox:
  /// adds the missing ones and removes second copies of the same message (see
  /// [SmsReconciler]). Other rows are left alone, keeping the user's edits.
  Future<({int added, int removed})> syncSms(
      List<TransactionEntity> inbox) async {
    if (inbox.isEmpty) return (added: 0, removed: 0);
    final db = await AppDatabase.instance.database;
    return db.transaction((tx) async {
      final rows = await tx.query('transactions',
          columns: ['id', 'created_at', 'updated_at'],
          where: "substr(id, 1, 4) = 'sms_'");
      final diff = SmsReconciler.reconcile(
        inboxIds: inbox.map((t) => t.id),
        stored: [
          for (final r in rows)
            StoredSms(r['id'] as String,
                // Both stamps are set together on capture; only edits move
                // updated_at.
                edited: (r['updated_at'] as int) - (r['created_at'] as int) >
                    1000),
        ],
      );
      for (final t in inbox) {
        if (!diff.insert.contains(t.id)) continue;
        await tx.insert('transactions', t.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final id in diff.delete) {
        await tx.delete('transactions', where: 'id = ?', whereArgs: [id]);
      }
      return (added: diff.insert.length, removed: diff.delete.length);
    });
  }

  Future<void> delete(String id) async {
    final db = await AppDatabase.instance.database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  /// Sum of expenses (positive) and income for a date range.
  Future<({double income, double expense})> totals(
      DateTime start, DateTime end) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT type, COALESCE(SUM(amount),0) AS total
      FROM transactions
      WHERE date >= ? AND date < ?
      GROUP BY type
    ''', [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    double income = 0, expense = 0;
    for (final r in rows) {
      final total = (r['total'] as num).toDouble();
      if (r['type'] == 'income') income = total;
      if (r['type'] == 'expense') expense = total;
    }
    return (income: income, expense: expense);
  }

  /// Total number of logged transactions (used to gate the review prompt on
  /// engaged users rather than asking on first launch).
  Future<int> count() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM transactions');
    return (rows.first['c'] as num).toInt();
  }

  Future<List<CategoryTotal>> byCategory(DateTime start, DateTime end,
      {TxnType type = TxnType.expense}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT category, COALESCE(SUM(amount),0) AS total
      FROM transactions
      WHERE type = ? AND date >= ? AND date < ?
      GROUP BY category
      ORDER BY total DESC
    ''', [type.name, start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    return rows
        .map((r) => CategoryTotal(r['category'] as String,
            (r['total'] as num).toDouble()))
        .toList();
  }

  /// Detected subscriptions / autopay bills: recurring expense merchants in
  /// subscription-like categories, or any merchant that recurs (2+ times).
  Future<List<SubscriptionItem>> subscriptions() async {
    final db = await AppDatabase.instance.database;
    // Only genuine subscription / autopay categories — not every repeated merchant.
    const cats =
        "('OTT','Subscription','Internet','Mobile','Insurance','EMI','Loans')";
    final rows = await db.rawQuery('''
      SELECT merchant, category,
             AVG(amount) AS amt, MAX(date) AS last, COUNT(*) AS cnt
      FROM transactions
      WHERE type = 'expense' AND category IN $cats
      GROUP BY merchant
      ORDER BY amt DESC
    ''');
    return rows
        .map((r) => SubscriptionItem(
              merchant: r['merchant'] as String,
              category: r['category'] as String,
              amount: (r['amt'] as num).toDouble(),
              count: (r['cnt'] as num).toInt(),
              lastDate:
                  DateTime.fromMillisecondsSinceEpoch(r['last'] as int),
            ))
        .toList();
  }

  /// All-time total expense (across every transaction).
  Future<double> totalExpense() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
        "SELECT COALESCE(SUM(amount),0) AS total FROM transactions WHERE type = 'expense'");
    return (rows.first['total'] as num).toDouble();
  }

  /// Every merchant the user has ever transacted with, with total sent
  /// (expense), received (income), and how many transactions — for the
  /// Merchants tab. Sorted by total activity (sent + received) descending.
  Future<List<MerchantSummary>> allMerchants() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT merchant,
             COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0) AS sent,
             COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0) AS received,
             COUNT(*) AS cnt,
             MAX(date) AS last
      FROM transactions
      GROUP BY merchant
      ORDER BY (sent + received) DESC
    ''');
    return rows.map((r) => _merchantFromRow(r)).toList();
  }

  /// Full detail for one merchant (null if they have no transactions).
  Future<MerchantSummary?> merchantSummary(String merchant) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT merchant,
             COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0) AS sent,
             COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0) AS received,
             COUNT(*) AS cnt,
             MAX(date) AS last
      FROM transactions
      WHERE merchant = ?
      GROUP BY merchant
    ''', [merchant]);
    if (rows.isEmpty) return null;
    return _merchantFromRow(rows.first);
  }

  MerchantSummary _merchantFromRow(Map<String, Object?> r) => MerchantSummary(
        merchant: r['merchant'] as String,
        sent: (r['sent'] as num).toDouble(),
        received: (r['received'] as num).toDouble(),
        count: (r['cnt'] as num).toInt(),
        lastDate: DateTime.fromMillisecondsSinceEpoch(r['last'] as int),
      );

  /// Every transaction with a given merchant, newest first.
  Future<List<TransactionEntity>> transactionsForMerchant(
      String merchant) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('transactions',
        where: 'merchant = ?', whereArgs: [merchant], orderBy: 'date DESC');
    return rows.map(TransactionEntity.fromMap).toList();
  }

  /// Top expense merchants for a date range, by total spend.
  Future<List<CategoryTotal>> topMerchants(DateTime start, DateTime end,
      {int limit = 5}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT merchant, COALESCE(SUM(amount),0) AS total, COUNT(*) AS cnt
      FROM transactions
      WHERE type = 'expense' AND date >= ? AND date < ?
      GROUP BY merchant
      ORDER BY total DESC
      LIMIT ?
    ''', [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch, limit]);
    return rows
        .map((r) =>
            CategoryTotal(r['merchant'] as String, (r['total'] as num).toDouble()))
        .toList();
  }

  Future<double> spentInCategory(
      String category, DateTime start, DateTime end) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(amount),0) AS total FROM transactions
      WHERE type = 'expense' AND category = ? AND date >= ? AND date < ?
    ''', [category, start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    return (rows.first['total'] as num).toDouble();
  }

  /// Daily expense totals across [days], oldest-first, zero-filled.
  Future<List<DayTotal>> dailyExpense(int days) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: days - 1));
    final rows = await db.rawQuery('''
      SELECT date, amount FROM transactions
      WHERE type = 'expense' AND date >= ?
    ''', [start.millisecondsSinceEpoch]);

    final buckets = <int, double>{};
    for (var i = 0; i < days; i++) {
      buckets[i] = 0;
    }
    for (final r in rows) {
      final d = DateTime.fromMillisecondsSinceEpoch(r['date'] as int);
      final idx = DateTime(d.year, d.month, d.day).difference(start).inDays;
      if (idx >= 0 && idx < days) {
        buckets[idx] = buckets[idx]! + (r['amount'] as num).toDouble();
      }
    }
    return [
      for (var i = 0; i < days; i++)
        DayTotal(start.add(Duration(days: i)), buckets[i]!),
    ];
  }
}

class BudgetRepository {
  Future<List<BudgetEntity>> all() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('budgets', orderBy: 'created_at ASC');
    return rows.map(BudgetEntity.fromMap).toList();
  }

  Future<void> upsert(BudgetEntity b) async {
    final db = await AppDatabase.instance.database;
    await db.insert('budgets', b.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String id) async {
    final db = await AppDatabase.instance.database;
    await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
  }
}

class SavingsRepository {
  Future<List<SavingsGoalEntity>> all() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('savings_goals', orderBy: 'created_at ASC');
    return rows.map(SavingsGoalEntity.fromMap).toList();
  }

  Future<void> upsert(SavingsGoalEntity g) async {
    final db = await AppDatabase.instance.database;
    await db.insert('savings_goals', g.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String id) async {
    final db = await AppDatabase.instance.database;
    await db.delete('savings_goals', where: 'id = ?', whereArgs: [id]);
  }
}

class ChatRepository {
  Future<List<ChatMessageEntity>> all() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('ai_messages', orderBy: 'created_at ASC');
    return rows.map(ChatMessageEntity.fromMap).toList();
  }

  Future<void> add(ChatMessageEntity m) async {
    final db = await AppDatabase.instance.database;
    await db.insert('ai_messages', m.toMap());
  }

  Future<void> clear() async {
    final db = await AppDatabase.instance.database;
    await db.delete('ai_messages');
  }
}
