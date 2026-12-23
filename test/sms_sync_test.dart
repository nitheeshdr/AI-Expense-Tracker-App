import 'dart:io';

import 'package:ai_expense_tracker/core/data/models.dart';
import 'package:ai_expense_tracker/core/data/repositories.dart';
import 'package:ai_expense_tracker/services/sms/sms_inbox_reader.dart';
import 'package:ai_expense_tracker/services/sms/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _withRef =
    'Rs.450.00 debited from HDFC Bank A/c xx1234 to swiggy via UPI ref 123456789. Not you? Call.';
const _noRef = 'Rs.20 debited from HDFC Bank A/c xx1234 to teashop on 23-12-26';

/// The row an SMS produces when handled at [ms].
TransactionEntity sms(String body, int ms) =>
    entityFromParsed(SmsParser.parse(body)!, ms, 'VM-HDFCBK');

void main() {
  late Directory dir;
  final repo = TransactionRepository();
  final t0 = DateTime(2026, 12, 23, 10).millisecondsSinceEpoch;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('sms_sync_test');
    sqfliteFfiInit();
    await databaseFactoryFfi.setDatabasesPath(dir.path);
  });
  tearDownAll(() => dir.delete(recursive: true));
  setUp(() async {
    for (final t in await repo.all()) {
      await repo.delete(t.id);
    }
  });

  Future<List<String>> ids() async => [for (final t in await repo.all()) t.id];

  for (final (name, body) in [('ref', _withRef), ('no ref', _noRef)]) {
    test('a live-captured SMS is not added again by the sync ($name)',
        () async {
      final live = sms(body, t0 + 3200);
      await repo.upsert(live);
      final r = await repo.syncSms([sms(body, t0)]);
      expect(r, (added: 0, removed: 0));
      expect(await ids(), [live.id]);
    });
  }

  test('existing duplicates are cleaned up, and stay gone', () async {
    final inbox = sms(_withRef, t0);
    await repo.upsert(inbox);
    await repo.upsert(sms(_withRef, t0 + 3200));
    expect(await repo.syncSms([inbox]), (added: 0, removed: 1));
    expect(await repo.syncSms([inbox]), (added: 0, removed: 0));
    expect(await ids(), [inbox.id]);
  });

  test('the copy the user edited is the one kept', () async {
    final inbox = sms(_withRef, t0);
    final live = sms(_withRef, t0 + 3200);
    TransactionEntity edited(TransactionEntity t) => TransactionEntity.fromMap({
          ...t.toMap(),
          'category': 'Travel',
          'updated_at': t.createdAt.millisecondsSinceEpoch + 60000,
        });
    await repo.upsert(inbox);
    await repo.upsert(edited(live));
    expect(await repo.syncSms([inbox]), (added: 0, removed: 1));
    expect((await repo.all()).single.category, 'Travel');
    expect(await repo.syncSms([inbox]), (added: 0, removed: 0));

    // Both edited: never throw away the user's work.
    await repo.upsert(edited(inbox));
    expect(await repo.syncSms([inbox]), (added: 0, removed: 0));
    expect(await ids(), hasLength(2));
  });

  test('two real identical payments moments apart are both kept', () async {
    final m1 = sms(_noRef, t0), m2 = sms(_noRef, t0 + 30000);
    // Both read from the inbox.
    expect(await repo.syncSms([m1, m2]), (added: 2, removed: 0));
    expect(await repo.syncSms([m1, m2]), (added: 0, removed: 0));
    // Both also captured live: exactly the two extra copies go.
    await repo.upsert(sms(_noRef, t0 + 2000));
    await repo.upsert(sms(_noRef, t0 + 32000));
    expect(await repo.syncSms([m1, m2]), (added: 0, removed: 2));
    expect(await ids(), unorderedEquals([m1.id, m2.id]));
  });

  test('only one of two identical payments was captured live', () async {
    await repo.upsert(sms(_noRef, t0 + 2000));
    final r = await repo.syncSms([sms(_noRef, t0), sms(_noRef, t0 + 30000)]);
    expect(r, (added: 1, removed: 0));
    expect(await ids(), hasLength(2));
  });

  test('same amount and merchant at another time, and manual rows, are untouched',
      () async {
    final manual = TransactionEntity(
        amount: 20,
        type: TxnType.expense,
        category: 'Food',
        merchant: 'teashop',
        date: DateTime.fromMillisecondsSinceEpoch(t0));
    await repo.upsert(manual);
    await repo.upsert(sms(_noRef, t0 - 3600000)); // its SMS was deleted
    expect(await repo.syncSms([sms(_noRef, t0)]), (added: 1, removed: 0));
    expect(await ids(), hasLength(3));
  });

  test('edits to synced transactions survive the next sync', () async {
    final m = sms(_withRef, t0);
    await repo.syncSms([m]);
    await repo.upsert(m.copyWith(category: 'Travel'));
    await repo.syncSms([m]);
    expect((await repo.all()).single.category, 'Travel');
  });
}
