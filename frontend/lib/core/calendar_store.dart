import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'models.dart';

typedef CalendarSnapshot = ({Json data, DateTime syncedAt});

class CalendarStore {
  CalendarStore({DatabaseFactory? factory, String? path})
    : _factory = factory,
      _path = path;

  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _database;

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final path =
        _path ?? '${await factory.getDatabasesPath()}/kucing-calendar.sqlite';
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE calendar_entries (
              account_id TEXT NOT NULL,
              transaction_id TEXT NOT NULL,
              transaction_at_us INTEGER NOT NULL,
              wib_day TEXT NOT NULL,
              wallet_id TEXT,
              income INTEGER NOT NULL,
              expense INTEGER NOT NULL,
              payload TEXT NOT NULL,
              PRIMARY KEY (account_id, transaction_id)
            )
          ''');
          await db.execute('''
            CREATE INDEX calendar_entries_by_date
            ON calendar_entries(account_id, wib_day, transaction_at_us DESC, transaction_id DESC)
          ''');
          await db.execute('''
            CREATE TABLE calendar_sync (
              account_id TEXT PRIMARY KEY,
              synced_at_us INTEGER NOT NULL
            )
          ''');
        },
      ),
    );
  }

  Future<Database> _connection() async {
    final opening = _database ??= _open();
    try {
      return await opening;
    } catch (_) {
      if (identical(_database, opening)) _database = null;
      rethrow;
    }
  }

  Future<void> close() async {
    final opening = _database;
    if (opening != null) await (await opening).close();
    _database = null;
  }

  Future<void> replace(
    String accountId,
    Iterable<Json> items,
    DateTime syncedAt,
  ) async {
    final db = await _connection();
    await db.transaction((transaction) async {
      final batch = transaction.batch();
      batch.delete(
        'calendar_entries',
        where: 'account_id = ?',
        whereArgs: [accountId],
      );
      for (final item in items) {
        final entry = Entry.fromJson(item);
        if (entry.status != 'posted') continue;
        final (income, expense, wallet) = switch (entry.type) {
          'income' => (entry.amount, 0, entry.destinationId),
          'expense' => (0, entry.amount, entry.sourceId),
          'transfer' when entry.fee > 0 => (0, entry.fee, entry.sourceId),
          _ => (0, 0, null),
        };
        if (income == 0 && expense == 0) continue;
        batch.insert('calendar_entries', {
          'account_id': accountId,
          'transaction_id': entry.id,
          'transaction_at_us': entry.at.microsecondsSinceEpoch,
          'wib_day': isoDay(wibDay(entry.at)),
          'wallet_id': wallet,
          'income': income,
          'expense': expense,
          'payload': jsonEncode({
            'id': entry.id,
            'type': entry.type,
            'status': entry.status,
            'description': entry.description,
            'transaction_at': entry.at.toUtc().toIso8601String(),
            'amount': entry.amount,
            'admin_fee': entry.fee,
            'source_wallet_id': entry.sourceId,
            'destination_wallet_id': entry.destinationId,
            'category_id': entry.categoryId,
            'source_wallet': {'name': entry.sourceName},
            'destination_wallet': {'name': entry.destinationName},
            'category': {'name': entry.categoryName},
          }),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      batch.insert('calendar_sync', {
        'account_id': accountId,
        'synced_at_us': syncedAt.microsecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await batch.commit(noResult: true);
    });
  }

  Future<CalendarSnapshot?> month(
    String accountId,
    DateTime month, {
    String? walletId,
  }) => _read(accountId, (db) async {
    final start = isoDay(DateTime.utc(month.year, month.month));
    final end = isoDay(DateTime.utc(month.year, month.month + 1));
    final days = await db.rawQuery(
      '''
      SELECT wib_day AS date, SUM(income) AS income, SUM(expense) AS expense, COUNT(*) AS count
      FROM calendar_entries
      WHERE account_id = ? AND wib_day >= ? AND wib_day < ?
      ${walletId == null ? '' : 'AND wallet_id = ?'}
      GROUP BY wib_day
      ORDER BY wib_day
    ''',
      [accountId, start, end, if (walletId != null) walletId],
    );
    return {'days': days};
  });

  Future<CalendarSnapshot?> day(
    String accountId,
    DateTime date, {
    String? walletId,
    String? cursor,
  }) => _read(accountId, (db) async {
    const limit = 20;
    final parts = cursor?.split(':');
    final timestamp = parts == null ? null : int.tryParse(parts.first);
    if (parts != null && (parts.length != 2 || timestamp == null)) {
      throw const FormatException('Penanda halaman tidak valid.');
    }
    final rows = await db.query(
      'calendar_entries',
      columns: ['payload', 'transaction_at_us', 'transaction_id'],
      where: [
        'account_id = ? AND wib_day = ?',
        if (walletId != null) 'wallet_id = ?',
        if (timestamp != null)
          '(transaction_at_us < ? OR (transaction_at_us = ? AND transaction_id < ?))',
      ].join(' AND '),
      whereArgs: [
        accountId,
        isoDay(date),
        if (walletId != null) walletId,
        if (timestamp != null) ...[timestamp, timestamp, parts!.last],
      ],
      orderBy: 'transaction_at_us DESC, transaction_id DESC',
      limit: limit + 1,
    );
    final last = rows.length > limit ? rows[limit - 1] : null;
    return {
      'items': rows
          .take(limit)
          .map((row) => jsonDecode(row['payload'] as String))
          .toList(),
      'has_more': last != null,
      if (last != null)
        'next_cursor': "${last['transaction_at_us']}:${last['transaction_id']}",
    };
  });

  Future<CalendarSnapshot?> _read(
    String accountId,
    Future<Json> Function(DatabaseExecutor) read,
  ) async {
    final db = await _connection();
    return db.transaction((transaction) async {
      final sync = await transaction.query(
        'calendar_sync',
        where: 'account_id = ?',
        whereArgs: [accountId],
      );
      if (sync.isEmpty) return null;
      return (
        data: await read(transaction),
        syncedAt: DateTime.fromMicrosecondsSinceEpoch(
          sync.single['synced_at_us'] as int,
          isUtc: true,
        ),
      );
    });
  }
}
