import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/calendar_store.dart';
import 'package:frontend/core/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

CalendarStore testCalendarStore() {
  sqfliteFfiInit();
  return CalendarStore(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
}

Json calendarEntry(
  String id,
  String type,
  int amount, {
  String at = '2024-02-29T16:59:59Z',
  String status = 'posted',
  int fee = 0,
  String? source = 'bca',
  String? destination = 'gopay',
}) => {
  'id': id,
  'type': type,
  'status': status,
  'amount': amount,
  'admin_fee': fee,
  'transaction_at': at,
  'source_wallet_id': source,
  'destination_wallet_id': destination,
  if (source != null) 'source_wallet': {'name': source.toUpperCase()},
  if (destination != null)
    'destination_wallet': {'name': destination.toUpperCase()},
};

void main() {
  test(
    'SQLite uses WIB, cash-flow rules and stable timestamp pagination',
    () async {
      final store = testCalendarStore();
      addTearDown(store.close);
      final sync = DateTime.utc(2024, 3, 1);
      final leapDay = DateTime.utc(2024, 2, 29);
      await store.replace('account-a', [
        for (var i = 0; i < 20; i++)
          calendarEntry('expense-$i', 'expense', 1000),
        calendarEntry('fee', 'transfer', 200000, fee: 2500),
        calendarEntry('income', 'income', 75000, source: null),
        calendarEntry('no-fee', 'transfer', 200000),
        calendarEntry('opening', 'opening_balance', 500000),
        calendarEntry('reversal', 'reversal', 3000),
        calendarEntry('reversed', 'expense', 3000, status: 'reversed'),
        calendarEntry(
          'next-month',
          'expense',
          12000,
          at: '2024-02-29T17:00:00Z',
        ),
      ], sync);

      final month = await store.month('account-a', leapDay);
      expect(month?.syncedAt, sync);
      expect(month?.data['days'], [
        {'date': '2024-02-29', 'income': 75000, 'expense': 22500, 'count': 22},
      ]);
      expect(
        (await store.month('account-a', DateTime.utc(2024, 3)))?.data['days'],
        [
          {'date': '2024-03-01', 'income': 0, 'expense': 12000, 'count': 1},
        ],
      );
      expect(
        (await store.month(
          'account-a',
          leapDay,
          walletId: 'bca',
        ))?.data['days'],
        [
          {'date': '2024-02-29', 'income': 0, 'expense': 22500, 'count': 21},
        ],
      );
      expect(
        (await store.month(
          'account-a',
          leapDay,
          walletId: 'gopay',
        ))?.data['days'],
        [
          {'date': '2024-02-29', 'income': 75000, 'expense': 0, 'count': 1},
        ],
      );
      final first = (await store.day('account-a', leapDay))!.data;
      final second = (await store.day(
        'account-a',
        leapDay,
        cursor: first['next_cursor'] as String,
      ))!.data;
      expect(first['items'], hasLength(20));
      expect(second['items'], hasLength(2));
      expect(second['has_more'], isFalse);
      final all = [...first['items'] as List, ...second['items'] as List];
      expect(all.map((row) => row['id']).toSet(), hasLength(22));
      expect(all.first['id'], 'income');
      expect(await store.month('account-b', leapDay), isNull);
      await store.replace('account-b', [], sync);
      expect((await store.month('account-b', leapDay))?.data['days'], isEmpty);
    },
  );

  test('a failed replacement keeps the last complete snapshot', () async {
    final store = testCalendarStore();
    addTearDown(store.close);
    final time = DateTime.utc(2024, 3, 1);
    final day = DateTime.utc(2024, 2, 29);
    await store.replace('account', [calendarEntry('old', 'expense', 10)], time);
    await expectLater(
      store.replace('account', [
        calendarEntry('new', 'expense', 20),
        calendarEntry('broken', 'expense', 30, at: 'bad timestamp'),
      ], time.add(const Duration(minutes: 1))),
      throwsFormatException,
    );
    final cached = await store.day('account', day);
    expect(cached?.syncedAt, time);
    expect((cached?.data['items'] as List).single['id'], 'old');
    await store.replace('account', [], time.add(const Duration(minutes: 2)));
    expect((await store.day('account', day))?.data['items'], isEmpty);
  });
}
