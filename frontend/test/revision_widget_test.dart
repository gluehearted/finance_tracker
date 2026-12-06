import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/state.dart';
import 'package:frontend/features/reports/calendar_report.dart';
import 'package:frontend/main.dart';

import 'api_test.dart' show FakeAdapter, MemoryVault, response;

void main() {
  testWidgets('expense report distinguishes loading, errors, retry and empty', (
    tester,
  ) async {
    final pending = <Completer<ResponseBody>>[];
    final container = await _openApp(tester, (request) async {
      if (request.path == '/reports/category-breakdown') {
        final task = Completer<ResponseBody>();
        pending.add(task);
        return task.future;
      }
      return _defaults(request);
    });
    final controller = container.read(appProvider.notifier);
    unawaited(controller.selectTab(AppTab.reports));
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is LinearProgressIndicator &&
            widget.semanticsLabel == 'Memuat laporan pengeluaran',
      ),
      findsOneWidget,
    );
    expect(find.text('Belum ada pengeluaran'), findsNothing);
    for (var frame = 0; frame < 20 && pending.isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    pending.first.complete(
      response({
        'error': {'message': 'Coba beberapa saat lagi'},
      }, status: 503),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gagal memuat laporan pengeluaran'), findsOneWidget);
    expect(find.text('Belum ada pengeluaran'), findsNothing);
    await tester.tap(find.text('Coba lagi'));
    await tester.pump();
    for (var frame = 0; frame < 20 && pending.length < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    pending.last.complete(
      response({
        'data': {
          'total_expense': 0,
          'period': {
            'start': '2026-12-01T00:00:00+07:00',
            'end': '2027-01-01T00:00:00+07:00',
          },
        },
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Belum ada pengeluaran'), findsOneWidget);
    expect(find.text('1 Des 2026 – 31 Des 2026 WIB'), findsOneWidget);
  });

  for (final (width, brightness) in [
    (320.0, Brightness.dark),
    (1200.0, Brightness.light),
  ]) {
    testWidgets('calendar keyboard, privacy and layout at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final now = DateTime.utc(2026, 12, 7);
      final container = await _openApp(tester, (request) async {
        switch (request.path) {
          case '/reports/daily-totals':
            return response({
              'data': {
                'days': [
                  {
                    'date': '2026-12-07',
                    'income': 50000,
                    'expense': 2500,
                    'count': 39,
                  },
                ],
              },
            });
          case '/reports/daily-entries':
            final selected = request.queryParameters['date'] == '2026-12-07';
            return response({
              'data': {
                'items': [
                  if (selected)
                    {
                      'id': 'fee',
                      'type': 'transfer',
                      'status': 'posted',
                      'transaction_at': '2026-12-07T12:30:00Z',
                      'source_wallet': {'name': 'BCA'},
                      'destination_wallet': {'name': 'GoPay'},
                      'amount': 250000,
                      'admin_fee': 2500,
                    },
                ],
                'has_more': selected,
                if (selected) 'next_cursor': 'next',
              },
            });
          default:
            return _defaults(request);
        }
      }, now: now);
      final controller = container.read(appProvider.notifier);
      unawaited(controller.selectTab(AppTab.reports));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Kalender'));
      await tester.pumpAndSettle();
      expect(find.text('Biaya Admin'), findsOneWidget);
      expect(find.textContaining('19:30 WIB · BCA'), findsOneWidget);
      expect(find.text('39 pencatatan'), findsOneWidget);
      expect(find.textContaining('250.000'), findsNothing);
      expect(
        find.bySemanticsLabel(
          'Senin, 7 Desember 2026, hari ini, ada pemasukan, ada pengeluaran',
        ),
        findsOneWidget,
      );
      final month = find
          .ancestor(
            of: find.byTooltip('Bulan berikutnya'),
            matching: find.byType(Card),
          )
          .first;
      final totals = find
          .ancestor(of: find.text('39 pencatatan'), matching: find.byType(Card))
          .first;
      if (width < 700) {
        expect(
          tester.getTopLeft(totals).dy,
          greaterThan(tester.getTopLeft(month).dy),
        );
      } else {
        expect(
          tester.getTopLeft(totals).dx,
          greaterThan(tester.getTopLeft(month).dx),
        );
      }

      unawaited(controller.toggleHidden());
      await tester.pumpAndSettle();
      expect(find.text('Pengeluaran Rp ••••••'), findsOneWidget);
      expect(find.text('Pemasukan Rp50.000'), findsNothing);
      final day = find.descendant(
        of: find.byType(CalendarReport),
        matching: find.widgetWithText(TextButton, '7'),
      );
      tester.widget<TextButton>(day).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(controller.calendarDate.day, 8);
      expect(find.text('Belum ada arus kas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<ProviderContainer> _openApp(
  WidgetTester tester,
  Future<ResponseBody> Function(RequestOptions) handle, {
  DateTime? now,
}) async {
  final vault = MemoryVault();
  vault.values['session'] = jsonEncode({
    'user_id': 'tester',
    'access_token': 'token',
    'refresh_token': 'refresh',
  });
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local'));
  dio.httpClientAdapter = FakeAdapter(handle);
  final api = ApiClient(baseUrl: dio.options.baseUrl, vault: vault, dio: dio);
  final container = ProviderContainer(
    overrides: [
      apiProvider.overrideWithValue(api),
      if (now != null) currentTimeProvider.overrideWithValue(() => now),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const MyApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

ResponseBody _defaults(RequestOptions options) => response({
  'data': switch (options.path) {
    '/users/me' => {'id': 'tester', 'name': 'Uji'},
    '/wallets' => {'wallets': []},
    '/reports/category-breakdown' => {'total_expense': 0},
    '/payday' => {'status': 'unavailable'},
    '/dashboard/summary' => {'total_balance': 0},
    _ => {'items': []},
  },
});
