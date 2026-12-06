// Run only against a dedicated dummy backend with registration enabled.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/models.dart';
import 'package:frontend/core/state.dart';
import 'package:frontend/main.dart';
import 'package:integration_test/integration_test.dart';

import '../test/api_test.dart' show MemoryVault;
import 'prd_flow_test.dart' show waitFor, waitGone;

const testURL = String.fromEnvironment('API_BASE_URL');
const calendarOnly = bool.fromEnvironment('TEST_REVISION_CALENDAR_ONLY');
const testEmail = String.fromEnvironment('TEST_REVISION_EMAIL');
const sharedFixture = bool.fromEnvironment('TEST_REVISION_SHARED_FIXTURE');
const password = 'TestPassword123!';

Future<void> register(ApiClient api, String email, String name) async {
  await api.request(
    '/auth/register',
    method: 'POST',
    auth: false,
    data: {
      'name': name,
      'email': email,
      'password': password,
      'invitation_code': 'local-test-invitation',
    },
  );
}

Future<Json> object(ApiClient api, String path) async =>
    (await api.request(path))['data'] as Json;

Future<void> reveal(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.35);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await reveal(tester, target);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> choose(
  WidgetTester tester,
  String fieldName,
  String choice,
) async {
  final target = find.widgetWithText(
    DropdownButtonFormField<String>,
    fieldName,
  );
  await reveal(tester, target);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
  await tapText(tester, choice);
}

Future<void> field(WidgetTester tester, String label, String value) async {
  final target = find.widgetWithText(TextFormField, label);
  await reveal(tester, target);
  await tester.enterText(target, value);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Revision flow through the native UI', (tester) async {
    expect(
      Uri.parse(testURL).host,
      isIn(['localhost', '127.0.0.1', '10.0.2.2']),
      reason: 'Use a dedicated local test API',
    );
    expect(
      testEmail,
      endsWith('@example.com'),
      reason: 'Use an isolated dummy account',
    );
    final api = ApiClient(baseUrl: testURL, vault: MemoryVault());
    if (sharedFixture) {
      // Read the account left by the full flow on the other native platform.
      await api.login(testEmail, password);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: const MyApp(),
        ),
      );
      await waitFor(tester, find.text('Halo, Uji Revisi 👋'));
      await waitFor(tester, find.text('Rp1.700.000'));
      expect(find.text('Tagihan sampai gajian'), findsOneWidget);
      expect(find.text('Tandai lunas'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }
    final second = ApiClient(baseUrl: testURL, vault: MemoryVault());
    await register(api, testEmail, 'Uji Revisi');
    await api.login(testEmail, password);
    await second.login(testEmail, password);
    final bca =
        (await api.mutate('/wallets', {
              'name': 'BCA',
              'wallet_type': 'bank',
              'opening_balance': 2110000,
            }))['data']['id']
            as String;
    final gopay =
        (await api.mutate('/wallets', {
              'name': 'GoPay',
              'wallet_type': 'e_wallet',
              'opening_balance': 0,
            }))['data']['id']
            as String;
    final categories = (await object(api, '/categories'))['categories'] as List;
    final salary = categories.firstWhere(
      (item) => item['name'] == 'Gaji',
    )['id'];
    final food = categories.firstWhere(
      (item) => item['name'] == 'Makanan & Minuman',
    )['id'];
    final today = wibDay(DateTime.now());
    final before = today.subtract(const Duration(days: 4));
    final now = DateTime.now().toUtc().subtract(const Duration(seconds: 2));
    final startToday = fromWib(today, 0, 0);
    final todayAt = now.isBefore(startToday) ? startToday : now;
    Future<void> record(
      String type,
      int amount,
      String category,
      DateTime at,
    ) async {
      await api.mutate('/transactions', {
        'type': type,
        'amount': amount,
        'category_id': category,
        'wallet_id': bca,
        'transaction_at': at.toIso8601String(),
      });
    }

    await record('expense', 10000, food, fromWib(before, 12, 0));
    await record('income', 60000, salary, todayAt);
    await record('expense', 57500, food, todayAt);
    await api.mutate('/transactions/transfer', {
      'source_wallet_id': bca,
      'destination_wallet_id': gopay,
      'amount': 100000,
      'admin_fee': 2500,
      'transaction_at': todayAt.toIso8601String(),
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: const MyApp(),
      ),
    );
    await waitFor(tester, find.text('Halo, Uji Revisi 👋'));
    Future<void> tab(String label) async {
      final destination = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      );
      await tester.tap(destination);
      await tester.pumpAndSettle();
    }

    Future<void> see(Finder target) async {
      await waitFor(tester, target);
      await reveal(tester, target.first);
    }

    await tab('Laporan');
    await choose(tester, 'Periode WIB', 'Hari ini');
    await see(find.text('Rp60.000'));
    await choose(tester, 'Periode WIB', '7 hari terakhir');
    await see(find.text('Rp70.000'));
    await tapText(tester, 'Kalender');
    await see(find.text('3 pencatatan'));
    expect(find.text('Pemasukan Rp60.000'), findsOneWidget);
    expect(find.text('Pengeluaran Rp60.000'), findsOneWidget);
    await tapText(tester, 'Biaya Admin');
    await see(find.text('Detail pencatatan'));
    await tester.tap(find.byTooltip('Tutup').last);
    await tester.pumpAndSettle();
    if (calendarOnly) {
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }

    await tab('Dompet');
    await tester.tap(find.byTooltip('Kelola BCA'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Pos tabungan');
    await tapText(tester, 'Buat pos');
    await field(tester, 'Nama pos', 'Servis Vario');
    await field(tester, 'Target (opsional)', '800000');
    await tapText(tester, 'Simpan');
    await see(find.text('Servis Vario'));
    await tester.tap(find.byTooltip('Kelola pos Servis Vario'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Tambah alokasi');
    await field(tester, 'Nominal', '250000');
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.text('Tambah alokasi'));
    await see(find.text('Dialokasikan Rp250.000').last);
    final wallet = (await object(second, '/wallets/$bca'))['wallet'] as Json;
    expect(wallet['balance'], 2000000);
    expect(wallet['reserved'], 250000);
    await tester.tap(find.byTooltip('Tutup').last);
    await tester.pumpAndSettle();

    await tab('Beranda');
    await tapText(tester, 'Atur gajian');
    final next = isoDay(today.add(const Duration(days: 7)));
    await field(tester, 'Tanggal gajian berikutnya', next);
    await field(tester, 'Buffer minimum', '300000');
    await tapText(tester, 'BCA');
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.text('Pengaturan gajian'));

    await tapText(tester, 'Kelola tagihan');
    await tapText(tester, 'Tambah tagihan');
    await field(tester, 'Nama tagihan', 'Sewa');
    await field(tester, 'Nominal', '650000');
    await field(tester, 'Jatuh tempo', next);
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.widgetWithText(TextFormField, 'Nama tagihan'));
    await tester.tap(find.byTooltip('Tutup').last);
    await tester.pumpAndSettle();
    await see(find.text('Rp800.000'));
    expect((await object(second, '/payday'))['safe'], 800000);
    await tapText(tester, 'Tandai lunas');
    await see(find.text('Rp1.450.000'));

    final reserves =
        (await object(second, '/wallets/$bca/reserves'))['reserves'] as List;
    final reserveId = reserves.single['id'];
    await second.mutate('/wallets/$bca/reserves/$reserveId/allocation', {
      'delta': -250000,
    });
    await see(find.text('Rp1.700.000'));
    final reconciliation =
        (await object(second, '/reports/reconciliation'))['results'] as List;
    expect(reconciliation, isNotEmpty);
    expect(
      reconciliation.every((item) => item['is_consistent'] == true),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
