import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/models.dart';
import 'package:frontend/core/state.dart';

import 'api_test.dart' show FakeAdapter, MemoryVault, response;
import 'calendar_store_test.dart' show testCalendarStore;

Future<ProviderContainer> signedIn(
  Future<ResponseBody> Function(RequestOptions) handler, {
  DateTime Function()? now,
}) async {
  final vault = MemoryVault();
  vault.values['session'] = jsonEncode({
    'user_id': 'account',
    'access_token': 'access',
    'refresh_token': 'refresh',
  });
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local'));
  dio.httpClientAdapter = FakeAdapter((options) {
    if (options.path == '/users/me') {
      return Future.value(
        response({
          'data': {'id': 'account'},
        }),
      );
    }
    return handler(options);
  });
  final api = ApiClient(baseUrl: dio.options.baseUrl, vault: vault, dio: dio);
  final store = testCalendarStore();
  addTearDown(store.close);
  final container = ProviderContainer(
    overrides: [
      apiProvider.overrideWithValue(api),
      calendarStoreProvider.overrideWithValue(store),
      if (now != null) currentTimeProvider.overrideWithValue(now),
    ],
  );
  final loaded = Completer<void>();
  final listener = container.listen(appProvider, (_, current) {
    final sync = current.calendarSyncStatus;
    if (current.ready &&
        !current.loading &&
        !sync.loading &&
        (sync.syncedAt != null || sync.error != null) &&
        !loaded.isCompleted) {
      loaded.complete();
    }
  });
  await loaded.future.timeout(const Duration(seconds: 3));
  listener.close();
  return container;
}

ResponseBody snapshot(String path) => response({
  'data': switch (path) {
    '/wallets' => {'wallets': []},
    '/categories' => {'categories': []},
    '/dashboard/summary' => {'total_balance': 100},
    '/payday' => {'status': 'unconfigured'},
    '/transactions/recent' => {'items': []},
    '/transactions' => {'items': [], 'has_more': false},
    '/reports/category-breakdown' => {'total_expense': 200},
    _ => throw StateError('Unexpected path $path'),
  },
});

void main() {
  test(
    'warm Home coalesces refreshes and fetches only active sections',
    () async {
      final paths = <String>[];
      final container = await signedIn((options) async {
        paths.add(options.path);
        return snapshot(options.path);
      });
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      const home = [
        '/wallets',
        '/dashboard/summary',
        '/transactions/recent',
        '/payday',
      ];
      expect(paths, unorderedEquals([...home, '/transactions']));
      paths.clear();
      await Future.wait([controller.refresh(), controller.refresh()]);
      expect(paths, unorderedEquals(home));
      paths.clear();
      await controller.selectTab(AppTab.history);
      expect(paths, unorderedEquals(['/transactions', '/categories']));
      paths.clear();
      await controller.selectTab(AppTab.reports);
      expect(paths, ['/reports/category-breakdown']);
    },
  );

  test(
    'confirmed mutation returns while refresh is pending and ignores old filters',
    () async {
      final dashboard = Completer<ResponseBody>();
      final oldReport = Completer<ResponseBody>();
      var saved = false;
      final container = await signedIn((options) async {
        if (options.method == 'POST' && options.path == '/transactions') {
          saved = true;
          return response({
            'data': {'id': 'committed'},
          }, status: 201);
        }
        if (saved && options.path == '/dashboard/summary') {
          return dashboard.future;
        }
        if (options.path == '/reports/category-breakdown' &&
            options.queryParameters['period'] == 'current_month') {
          return oldReport.future;
        }
        return snapshot(options.path);
      });
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      final result = await controller
          .mutate('/transactions', {'amount': 100})
          .timeout(const Duration(seconds: 2));
      expect(result['data']['id'], 'committed');
      expect(dashboard.isCompleted, false);
      expect(container.read(appProvider).pending, isNull);

      final initialReport = controller.selectTab(AppTab.reports);
      await controller.setFilters(selectedPeriod: 'week');
      oldReport.complete(
        response({
          'error': {'message': 'Old filter failed'},
        }, status: 503),
      );
      await initialReport;
      expect(container.read(appProvider).report?['total_expense'], 200);
      expect(container.read(appProvider).error, isNull);

      dashboard.complete(
        response({
          'error': {'message': 'Refresh failed'},
        }, status: 503),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(appProvider).error, isNull);
    },
  );

  test(
    'older recent route falls back while 503 preserves the session',
    () async {
      var oldCalls = 0;
      var allowRecent = false;
      final container = await signedIn((options) async {
        if (options.path == '/transactions/recent') {
          if (allowRecent) {
            return response({
              'error': {'message': 'Temporarily unavailable'},
            }, status: 503);
          }
          return response({
            'error': {
              'message': 'Validation failed',
              'details': 'ID harus UUID yang valid',
            },
          }, status: 400);
        }
        if (options.path == '/transactions' &&
            options.queryParameters['status'] != 'posted') {
          oldCalls++;
        }
        return snapshot(options.path);
      });
      addTearDown(container.dispose);
      expect(oldCalls, 1);
      allowRecent = true;
      await container.read(appProvider.notifier).refresh();
      expect(oldCalls, 1);
      expect(container.read(appProvider).profile?['id'], 'account');
      expect(container.read(appProvider).error, 'Temporarily unavailable');
    },
  );

  test(
    'cursor history requests the next token and resets it when filters change',
    () async {
      final queries = <Json>[];
      final container = await signedIn((options) async {
        if (options.path == '/transactions' &&
            options.queryParameters['status'] != 'posted') {
          queries.add({...options.queryParameters});
          return response({
            'data': {
              'items': [],
              'has_more': true,
              'next_cursor': 'continuation',
            },
          });
        }
        return snapshot(options.path);
      });
      addTearDown(container.dispose);
      final controller = container.read(appProvider.notifier);
      await controller.selectTab(AppTab.history);
      await controller.moveHistory(next: true);
      await controller.setFilters(
        history: const HistoryFilter(type: 'expense'),
      );
      expect(queries, [
        {'limit': 20, 'pagination': 'cursor'},
        {'limit': 20, 'pagination': 'cursor', 'cursor': 'continuation'},
        {'limit': 20, 'type': 'expense', 'pagination': 'cursor'},
      ]);
    },
  );
}
