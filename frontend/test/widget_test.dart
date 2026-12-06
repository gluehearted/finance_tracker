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
import 'package:frontend/core/theme.dart';
import 'api_test.dart' show MemoryVault, FakeAdapter, response;

void expectTextContrast(WidgetTester tester, Finder text, Color background) {
  final richText = tester.widget<RichText>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final foreground = richText.text.style?.color;
  expect(foreground, isNotNull, reason: '${richText.text.toPlainText()} color');
  final luminances = [
    Color.alphaBlend(foreground!, background).computeLuminance(),
    background.computeLuminance(),
  ]..sort();
  expect(
    (luminances.last + .05) / (luminances.first + .05),
    greaterThanOrEqualTo(4.5),
    reason: richText.text.toPlainText(),
  );
}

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
    final welcome = find.text('Selamat datang kembali');
    for (final brightness in Brightness.values) {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      final palette = tester.element(welcome).palette;
      expectTextContrast(tester, welcome, palette.canvas);
      expectTextContrast(tester, find.text('Email alias'), palette.surface);
      expectTextContrast(tester, find.text('Masuk'), palette.action.background);
      expectTextContrast(
        tester,
        find.textContaining('Akun pribadi memakai email alias'),
        palette.canvas,
      );
    }
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Isi email yang valid'), findsOneWidget);
    expect(find.text('Isi kolom ini'), findsOneWidget);
  });
  for (final (width, brightness) in [
    (320.0, Brightness.dark),
    (360.0, Brightness.light),
    (800.0, Brightness.light),
    (1280.0, Brightness.dark),
  ]) {
    testWidgets('authenticated UI at width $width in ${brightness.name}', (
      tester,
    ) async {
      final mobile = width <= 360;
      final largeTextCase = width == 320;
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
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        if (largeTextCase) {
          tester.platformDispatcher.textScaleFactorTestValue = 1.4;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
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
            '/payday' => response({}, status: 404),
            '/reports/category-breakdown' => response({
              'data': {'total_expense': 0, 'expense_by_category': []},
            }),
            '/transactions' => response({
              'data': {
                'items': List.generate(
                  15,
                  (index) => {
                    'id': 'expense-$index',
                    'type': 'expense',
                    'status': 'posted',
                    'transaction_at': '2026-12-01T12:00:00Z',
                    'amount': 1000,
                  },
                ),
                'has_more': false,
              },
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
        final home = tester.element(greeting);
        expect(Theme.of(home).brightness, brightness);
        final palette = home.palette;
        expectTextContrast(tester, greeting, palette.canvas);
        expectTextContrast(
          tester,
          find.text('Total saldo aktif'),
          palette.balance,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
          isA<NavigationBar>(),
        );
        Finder destination(String label) => find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );
        expectTextContrast(tester, destination('Catat'), palette.surface);
        expect(tester.takeException(), isNull);
        if (largeTextCase || width == 800) {
          await tester.tap(destination('Riwayat'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Filter riwayat'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final historyList = find.byKey(const PageStorageKey(AppTab.history));
          final historyScroll = find.descendant(
            of: historyList,
            matching: find.byType(Scrollable),
          );
          await tester.drag(historyList, const Offset(0, -220));
          await tester.pumpAndSettle();
          final offset = tester
              .state<ScrollableState>(historyScroll)
              .position
              .pixels;
          expect(offset, greaterThan(0));
          await tester.tap(destination('Beranda'));
          await tester.pumpAndSettle();
          await tester.tap(destination('Riwayat'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester.state<ScrollableState>(historyScroll).position.pixels,
            offset,
          );
          await tester.drag(historyList, const Offset(0, 420));
          await tester.pumpAndSettle();
          expect(find.text('Reset filter').hitTestable(), findsOneWidget);
          await tester.tap(destination('Beranda'));
          await tester.pumpAndSettle();
        }
        if (largeTextCase) {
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
        expectTextContrast(
          tester,
          find.text('Catat keuangan'),
          palette.surface,
        );
        expectTextContrast(tester, find.text('Rupiah bulat'), palette.surface);
        expectTextContrast(
          tester,
          find.text('Simpan'),
          palette.action.background,
        );
        if (largeTextCase) {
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
