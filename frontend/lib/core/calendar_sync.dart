import 'api.dart';
import 'models.dart';

/// The calendar reads SQLite. This is the ordinary account history sync that
/// updates its local copy, including removals caused by transaction reversals.
Future<List<Json>> fetchPostedHistory(
  ApiClient api,
  bool Function() isCurrent,
) async {
  final items = <Json>[];
  final seenCursors = <String>{};
  final query = <String, dynamic>{
    'status': 'posted',
    'pagination': 'cursor',
    'limit': 100,
  };
  var page = 1;
  while (isCurrent()) {
    final response = await api.request('/transactions', query: query);
    final data = response['data'] as Json;
    items.addAll((data['items'] as List).cast<Json>());
    final hasMore = data['has_more'] as bool?;
    if (hasMore == false) return items;
    if (hasMore == true) {
      final cursor = data['next_cursor'] as String?;
      if (cursor == null || cursor.isEmpty || !seenCursors.add(cursor)) {
        throw ApiFailure('Halaman riwayat belum lengkap.');
      }
      query['cursor'] = cursor;
      continue;
    }

    final total = data['pagination']?['total_pages'] as int?;
    if (total == null) throw ApiFailure('Halaman riwayat belum lengkap.');
    if (++page > total) return items;
    query
      ..remove('pagination')
      ..remove('cursor')
      ..['page'] = page;
  }
  throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
}
