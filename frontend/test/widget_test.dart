import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/main.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/kosi.dart';
import 'package:frontend/core/state.dart';
import 'api_test.dart' show MemoryVault, FakeAdapter, response;

void main() {
  testWidgets('login is Indonesian and validates required fields', (
    tester,
  ) async {
    final api = ApiClient(baseUrl: 'https://test.local', vault: MemoryVault());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: const MyApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('KucingKeuangan'), findsOneWidget);
    expect(find.text('Email alias'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Isi email yang valid'), findsOneWidget);
    expect(find.text('Isi kolom ini'), findsOneWidget);
  });
  for (final width in [320.0, 360.0, 1280.0]) {
    testWidgets('authenticated redesign fits at width $width', (tester) async {
      final mobile = width < 900;
      final highContrastCase = width == 320;
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = mobile
          ? TargetPlatform.android
          : TargetPlatform.macOS;
      final handleError = FlutterError.onError;
      FlutterError.onError = (details) {
        FlutterError.dumpErrorToConsole(details, forceReport: true);
        handleError?.call(details);
      };
      try {
        if (highContrastCase) {
          tester.platformDispatcher.platformBrightnessTestValue =
              Brightness.dark;
          tester.platformDispatcher.textScaleFactorTestValue = 1.4;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
        }
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final vault = MemoryVault();
        vault.values['session'] = jsonEncode({
          'user_id': 'account-a',
          'access_token': 'token',
          'refresh_token': 'refresh',
        });
        final dio = Dio(BaseOptions(baseUrl: 'https://test.local'));
        RequestOptions? committed;
        dio.httpClientAdapter = FakeAdapter((o) async {
          if (o.method == 'POST' && o.path == '/transactions') {
            committed = o;
            return response({
              'data': {'id': 'saved'},
            }, status: 201);
          }
          if (committed != null && o.path == '/dashboard/summary') {
            return response({
              'error': {'message': 'Ringkasan sementara tidak tersedia'},
            }, status: 503);
          }
          return switch (o.path) {
            '/users/me' => response({
              'data': {
                'id': 'account-a',
                'name': 'Gabriel',
                'email': 'alias@example.com',
              },
            }),
            '/wallets' => response({
              'data': {
                'wallets': [
                  {
                    'id': 'cash',
                    'name': 'Tunai',
                    'wallet_type': 'cash',
                    'balance': 100000,
                    'is_default': true,
                    'is_archived': false,
                  },
                ],
                'total_balance': 100000,
              },
            }),
            '/categories' => response({
              'data': {
                'categories': [
                  {
                    'id': 'food',
                    'name': 'Makanan',
                    'type': 'expense',
                    'is_system': false,
                    'is_archived': false,
                  },
                  {
                    'id': 'salary',
                    'name': 'Gaji',
                    'type': 'income',
                    'is_system': false,
                    'is_archived': false,
                  },
                ],
              },
            }),
            '/dashboard/summary' => response({
              'data': {
                'total_balance': 100000,
                'total_income': 0,
                'total_expense': 0,
                'total_admin_fee': 0,
                'net_cash_flow': 0,
              },
            }),
            '/reports/category-breakdown' => response({
              'data': {'total_expense': 0, 'expense_by_category': []},
            }),
            _ => response({
              'data': {
                'items': [],
                'pagination': {'total_pages': 1},
              },
            }),
          };
        });
        final api = ApiClient(
          baseUrl: dio.options.baseUrl,
          vault: vault,
          dio: dio,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [apiProvider.overrideWithValue(api)],
            child: const MyApp(),
          ),
        );
        await tester.pumpAndSettle();
        final greeting = find.text('Halo, Gabriel 👋');
        expect(greeting, findsOneWidget);
        expect(
          Theme.of(tester.element(greeting)).brightness,
          highContrastCase ? Brightness.dark : Brightness.light,
        );
        expect(tester.takeException(), isNull);
        if (highContrastCase) {
          await tester.tap(find.byTooltip('Samarkan saldo'));
          await tester.pumpAndSettle();
          expect(find.text('Rp100.000'), findsNothing);
          expect(find.text('Rp ••••••'), findsWidgets);
        }
        if (mobile) {
          final open = find.byKey(const ValueKey('quick-income'));
          await tester.ensureVisible(open);
          await tester.pumpAndSettle();
          await tester.tap(open.hitTestable());
        } else {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        }
        await tester.pumpAndSettle();
        expect(find.text('Catat keuangan'), findsOneWidget);
        expect(find.text('Kategori'), findsOneWidget);
        expect(find.byType(mobile ? BottomSheet : Dialog), findsOneWidget);
        if (highContrastCase) {
          final typeSelector = find.widgetWithText(ChoiceChip, 'Masuk');
          expect(tester.widget<ChoiceChip>(typeSelector).selected, isTrue);
        } else {
          final typeSelector = tester.widget<SegmentedButton<String>>(
            find.byType(SegmentedButton<String>),
          );
          expect(typeSelector.selected, {mobile ? 'income' : 'expense'});
        }
        expect(tester.takeException(), isNull);

        if (width == 360) {
          final amount = find.widgetWithText(TextFormField, 'Nominal');
          await tester.ensureVisible(amount);
          await tester.enterText(amount, '10000');
          final category = find.widgetWithText(
            DropdownButtonFormField<String>,
            'Kategori',
          );
          await tester.ensureVisible(category);
          await tester.tap(category);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Gaji').last);
          await tester.pumpAndSettle();
          final save = find.widgetWithText(FilledButton, 'Simpan');
          await tester.tap(save);
          await tester.pumpAndSettle();
          await tester.tap(save.last);
          await tester.pumpAndSettle();
          expect(committed?.headers['Idempotency-Key'], isNotEmpty);
          expect(committed?.data, containsPair('type', 'income'));
          expect(find.text('Catat keuangan'), findsNothing);
          expect(find.text('Pencatatan tersimpan.'), findsOneWidget);
          expect(find.text('Pembaruan data gagal'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) => widget is Kosi && widget.motion == KosiMotion.income,
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
        FlutterError.onError = handleError;
      }
    });
  }
}
