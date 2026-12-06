import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/models.dart';
import 'package:frontend/core/state.dart';

import 'api_test.dart' show response;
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
    'calendar fetches one month, scopes entries and ignores slow dates',
    () async {
      final queries = <(String, Json)>[];
      final slow = Completer<ResponseBody>();
      final month = DateTime.utc(2024, 2, 29);
      final container = await signedIn((options) async {
        queries.add((options.path, {...options.queryParameters}));
        switch (options.path) {
          case '/reports/daily-totals':
            return response({
              'data': {'days': []},
            });
          case '/reports/daily-entries':
            final day = options.queryParameters['date'];
            if (day == '2024-02-28' &&
                !options.queryParameters.containsKey('wallet_id')) {
              return slow.future;
            }
            final firstPage = !options.queryParameters.containsKey('cursor');
            return response({
              'data': {
                'items': [day],
                'has_more': firstPage,
                if (firstPage) 'next_cursor': 'page2',
              },
            });
          default:
            return snapshot(options.path);
        }
      }, now: () => DateTime.utc(2024, 2, 28, 18));
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      AppData data() => container.read(appProvider);
      await controller.selectTab(AppTab.reports);
      queries.clear();
      await controller.setReportView(calendar: true);
      expect(controller.calendarDate, month);
      expect(queries.map((q) => q.$1), [
        '/reports/daily-totals',
        '/reports/daily-entries',
      ]);
      expect(queries.map((q) => q.$2), [
        {'month': '2024-02'},
        {'date': '2024-02-29'},
      ]);
      queries.clear();
      final old = controller.selectCalendarDay(DateTime.utc(2024, 2, 28));
      await controller.selectCalendarDay(DateTime.utc(2024, 2, 27));
      slow.complete(
        response({
          'data': {
            'items': ['old'],
          },
        }),
      );
      await old;
      expect(data().calendarEntries?['items'], ['2024-02-27']);
      expect(queries.map((q) => q.$1), everyElement('/reports/daily-entries'));

      await controller.moveCalendarPage(next: true);
      expect(queries.last.$2, {'date': '2024-02-27', 'cursor': 'page2'});
      expect(controller.calendarPage, 2);
      await controller.setFilters(wallet: 'bca');
      expect(controller.calendarPage, 1);
      expect(queries.sublist(queries.length - 2).map((q) => q.$2), [
        {'month': '2024-02', 'wallet_id': 'bca'},
        {'date': '2024-02-27', 'wallet_id': 'bca'},
      ]);

      queries.clear();
      await controller.moveCalendarMonth(1);
      expect(controller.calendarDate, DateTime.utc(2024, 3, 27));
      expect(queries.map((q) => q.$1), [
        '/reports/daily-totals',
        '/reports/daily-entries',
      ]);
      queries.clear();
      await controller.setReportView(calendar: false);
      expect(queries.map((q) => q.$1), ['/reports/category-breakdown']);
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
