import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/models.dart';
import 'package:frontend/core/state.dart';

import 'api_test.dart' show response;
import 'calendar_store_test.dart' show calendarEntry;
import 'state_performance_test.dart' show signedIn, snapshot;

void main() {
  test(
    'new report filters and WIB rollover discard snapshots and old requests',
    () async {
      final requests = <Completer<ResponseBody>>[];
      final queries = <Json>[];
      var now = DateTime.utc(2026, 12, 6, 16, 59, 59);
      final container = await signedIn((options) async {
        if (options.path != '/reports/category-breakdown') {
          return snapshot(options.path);
        }
        queries.add({...options.queryParameters});
        final request = Completer<ResponseBody>();
        requests.add(request);
        return request.future;
      }, now: () => now);
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      AppData data() => container.read(appProvider);
      ResponseBody total(int value) => response({
        'data': {'total_expense': value},
      });
      ResponseBody error() => response({
        'error': {'message': 'Service unavailable'},
      }, status: 503);

      final initial = controller.selectTab(AppTab.reports);
      await _waitForRequests(requests, 1);
      requests[0].complete(total(500));
      await initial;
      final week = controller.setFilters(selectedPeriod: 'week', wallet: 'bca');
      await _waitForRequests(requests, 2);
      expect(data().report, isNull);
      expect(data().ready, isFalse);
      expect(data().reportStatus.loading, isTrue);
      expect(queries[1], {'period': 'week', 'wallet_id': 'bca'});

      now = DateTime.utc(2026, 12, 6, 17);
      final midnight = controller.refresh();
      await _waitForRequests(requests, 3);
      expect(requests, hasLength(3));
      requests[2].complete(total(0));
      await midnight;
      requests[1].complete(total(700));
      await week;
      expect(data().report?['total_expense'], 0);
      expect(data().reportStatus.syncedAt, now);

      final retry = controller.refresh();
      await _waitForRequests(requests, 4);
      requests[3].complete(error());
      await retry;
      expect(data().report?['total_expense'], 0);
      expect(data().reportStatus.error, 'Service unavailable');
      expect(data().reportStatus.syncedAt, now);

      final rolling = controller.setFilters(
        selectedPeriod: '7d',
        clearWallet: true,
      );
      await _waitForRequests(requests, 5);
      expect(data().report, isNull);
      expect(data().reportStatus.error, isNull);
      expect(queries.last, {'period': '7d'});
      controller.expire();
      requests[4].complete(total(20));
      await rolling;
      expect(data().profile, isNull);
      expect(data().report, isNull);
    },
  );

  test(
    'calendar reads SQLite without requests, even while history sync fails',
    () async {
      final requests = <String>[];
      var offline = false;
      final container = await signedIn((options) async {
        requests.add(options.path);
        if (options.path == '/transactions' &&
            options.queryParameters['status'] == 'posted') {
          if (offline) {
            return response({
              'error': {'message': 'Offline'},
            }, status: 503);
          }
          final cursor = options.queryParameters['cursor'];
          return response({
            'data': {
              'items': cursor == null
                  ? [
                      for (var i = 0; i < 20; i++)
                        calendarEntry('expense-$i', 'expense', 100),
                    ]
                  : [calendarEntry('expense-20', 'expense', 100)],
              'has_more': cursor == null,
              if (cursor == null) 'next_cursor': 'history-page-2',
            },
          });
        }
        return snapshot(options.path);
      }, now: () => DateTime.utc(2024, 2, 29));
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      AppData data() => container.read(appProvider);
      expect(requests.where((path) => path == '/transactions'), hasLength(2));

      await controller.selectTab(AppTab.reports);
      requests.clear();
      await controller.setReportView(calendar: true);
      expect(data().calendarMonth?['days'], [
        {'date': '2024-02-29', 'income': 0, 'expense': 2100, 'count': 21},
      ]);
      expect(data().calendarEntries?['items'], hasLength(20));
      await controller.moveCalendarPage(next: true);
      expect(data().calendarEntries?['items'], hasLength(1));
      await controller.selectCalendarDay(DateTime.utc(2024, 2, 28));
      expect(data().calendarEntries?['items'], isEmpty);
      await controller.selectCalendarDay(DateTime.utc(2024, 2, 29));
      await controller.setFilters(wallet: 'gopay');
      expect(data().calendarEntries?['items'], isEmpty);
      await controller.setFilters(clearWallet: true);
      expect(data().calendarEntries?['items'], hasLength(20));
      expect(requests, isEmpty);

      offline = true;
      final failed = Completer<void>();
      final listener = container.listen(appProvider, (_, next) {
        if (next.calendarSyncStatus.error != null && !failed.isCompleted) {
          failed.complete();
        }
      });
      addTearDown(listener.close);
      await controller.refresh(force: true);
      await failed.future.timeout(const Duration(seconds: 2));
      expect(data().calendarMonth?['days'], isNotEmpty);
      expect(data().calendarEntries?['items'], hasLength(20));
      expect(data().calendarSyncStatus.syncedAt, isNotNull);
      expect(
        requests.any((path) => path.startsWith('/reports/daily-')),
        isFalse,
      );
    },
  );
}

Future<void> _waitForRequests(
  List<Completer<ResponseBody>> requests,
  int count,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (requests.length < count && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(requests, hasLength(count));
}
