import 'package:intl/intl.dart';

typedef Json = Map<String, dynamic>;
DateTime wib(DateTime date) => date.toUtc().add(const Duration(hours: 7));
DateTime wibDay(DateTime date) {
  final local = wib(date);
  return DateTime.utc(local.year, local.month, local.day);
}

String isoDay(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
String calendarDayLabel(DateTime day) =>
    DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(day);
String clockLabel(DateTime date) =>
    "${DateFormat('HH:mm').format(wib(date))} WIB";

String reportRange(Json period, {required bool rolling}) {
  final start = DateTime.parse(period['start'] as String);
  final end = DateTime.parse(period['end'] as String);
  if (rolling) return '${dateLabel(start)} – ${dateLabel(end)}';
  final first = wib(start);
  final last = wib(end.subtract(const Duration(microseconds: 1)));
  final format = DateFormat('d MMM yyyy', 'id_ID');
  return isoDay(first) == isoDay(last)
      ? '${format.format(first)} WIB'
      : '${format.format(first)} – ${format.format(last)} WIB';
}

String rupiah(int amount) => NumberFormat.currency(
  locale: 'id_ID',
  symbol: 'Rp',
  decimalDigits: 0,
).format(amount);
String dateLabel(DateTime date) =>
    '${DateFormat('d MMM yyyy · HH:mm', 'id_ID').format(wib(date))} WIB';
String dayLabel(DateTime date) =>
    DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(wib(date));
DateTime fromWib(DateTime date, int hour, int minute) => DateTime.utc(
  date.year,
  date.month,
  date.day,
  hour,
  minute,
).subtract(const Duration(hours: 7));
const typeLabels = {
  'income': 'Pemasukan',
  'expense': 'Pengeluaran',
  'transfer': 'Transfer',
  'opening_balance': 'Saldo awal',
  'reversal': 'Pembatalan',
};
const walletTypes = {
  'cash': 'Tunai',
  'bank': 'Bank',
  'e_wallet': 'E-wallet',
  'investment': 'Investasi',
  'other': 'Lainnya',
};
const periodLabels = {
  'today': 'Hari ini',
  'week': 'Minggu ini',
  'current_month': 'Bulan ini',
  '7d': '7 hari terakhir',
};

class Wallet {
  final String id, name, type;
  final int balance;
  final int? reserved;
  final int reserveCount;
  int get free => (balance - (reserved ?? 0)).clamp(0, balance);
  bool get reserveShortfall => (reserved ?? 0) > balance;
  final bool isDefault, archived;
  Wallet.fromJson(Json j)
    : id = j['id'],
      name = j['name'],
      type = j['wallet_type'],
      balance = j['balance'],
      reserved = j['reserved'] as int?,
      reserveCount = j['reserve_count'] as int? ?? 0,
      isDefault = j['is_default'],
      archived = j['is_archived'];
}

class Category {
  final String id, name, type;
  final bool system, archived;
  Category.fromJson(Json j)
    : id = j['id'],
      name = j['name'],
      type = j['type'],
      system = j['is_system'],
      archived = j['is_archived'];
}

class Entry {
  final String id, type, status, description;
  final String? sourceId, destinationId, categoryId, reversalOf;
  final String sourceName, destinationName, categoryName;
  final DateTime at;
  final int amount, fee;
  Entry.fromJson(Json j)
    : id = j['id'],
      type = j['type'],
      status = j['status'],
      description = j['description'] ?? '',
      sourceId = j['source_wallet_id'],
      destinationId = j['destination_wallet_id'],
      categoryId = j['category_id'],
      reversalOf = j['reversal_of_transaction_id'],
      sourceName = j['source_wallet']?['name'] ?? '',
      destinationName = j['destination_wallet']?['name'] ?? '',
      categoryName = j['category']?['name'] ?? '',
      at = DateTime.parse(j['transaction_at']),
      amount = j['amount'],
      fee = j['admin_fee'] ?? 0;
  String get title => type == 'transfer'
      ? '$sourceName → $destinationName'
      : categoryName.isNotEmpty
      ? categoryName
      : typeLabels[type] ?? type;
  String get statusLabel => status == 'reversed' ? 'Dibatalkan' : 'Tercatat';
}

class PendingMutation {
  final String key, path;
  final Json payload;
  PendingMutation({
    required this.key,
    required this.path,
    required this.payload,
  });
  PendingMutation.fromJson(Json j)
    : key = j['key'],
      path = j['path'],
      payload = Map<String, dynamic>.from(j['payload']);
  Json toJson() => {'key': key, 'path': path, 'payload': payload};
}

class HistoryFilter {
  final String? walletId, categoryId, type;
  final DateTime? start, end;
  final int page;
  const HistoryFilter({
    this.walletId,
    this.categoryId,
    this.type,
    this.start,
    this.end,
    this.page = 1,
  });
  Json get query => {
    'page': page,
    'limit': 20,
    if (walletId != null) 'wallet_id': walletId,
    if (categoryId != null) 'category_id': categoryId,
    if (type != null) 'type': type,
    if (start != null) 'start_date': start!.toUtc().toIso8601String(),
    if (end != null) 'end_date': end!.toUtc().toIso8601String(),
  };
}
