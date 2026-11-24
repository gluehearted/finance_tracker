// Run against the dedicated dummy backend described in frontend/README.md.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:frontend/main.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/models.dart';

Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  int seconds = 25,
}) async {
  final until = DateTime.now().add(Duration(seconds: seconds));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(until)) {
    await tester.pump(const Duration(milliseconds: 300));
  }
  expect(finder, findsWidgets);
  await tester.pumpAndSettle();
}

Future<void> waitGone(WidgetTester tester, Finder finder) async {
  final until = DateTime.now().add(const Duration(seconds: 25));
  while (finder.evaluate().isNotEmpty && DateTime.now().isBefore(until)) {
    await tester.pump(const Duration(milliseconds: 300));
  }
  expect(finder, findsNothing);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> field(WidgetTester tester, String label, String value) async {
  final finder = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String label, String value) async {
  final finder = find.widgetWithText(DropdownButtonFormField<String>, label);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
  await tapText(tester, value);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('PRD daily ledger through Android UI and a second session', (
    tester,
  ) async {
    const vault = FlutterSecureStorage();
    await vault.delete(key: 'session');
    await vault.delete(key: 'pending_emulator');
    final setup = ApiClient(baseUrl: ApiClient.defaultUrl());
    try {
      await setup.request(
        '/auth/register',
        method: 'POST',
        auth: false,
        data: {
          'name': 'Gabriel Uji',
          'email': 'emulator@example.com',
          'password': 'TestPassword123!',
          'invitation_code': 'local-test-invitation',
        },
      );
    } on ApiFailure catch (e) {
      if (!e.message.contains('already registered') &&
          !e.message.contains('sudah terdaftar')) {
        rethrow;
      }
    }
    await tester.pumpWidget(const ProviderScope(child: MyApp()));
    await tester.pumpAndSettle();
    await field(tester, 'Email alias', 'emulator@example.com');
    await field(tester, 'Kata sandi', 'TestPassword123!');
    await tapText(tester, 'Masuk');
    await waitFor(tester, find.text('Halo, Gabriel Uji 👋'));
    await tapText(tester, 'Dompet');
    await tapText(tester, 'Tambah');
    await field(tester, 'Nama dompet', 'BCA');
    await field(tester, 'Saldo awal (opsional)', '1000000');
    await choose(tester, 'Tipe dompet', 'Bank');
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.text('Tambah dompet'));
    await waitFor(tester, find.text('BCA'));
    await tapText(tester, 'Tambah');
    await field(tester, 'Nama dompet', 'GoPay');
    await choose(tester, 'Tipe dompet', 'E-wallet');
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.text('Tambah dompet'));
    await waitFor(tester, find.text('GoPay'));
    Future<void> record(String type, String amount, String category) async {
      await tapText(tester, 'Catat');
      if (type == 'income') await tapText(tester, 'Masuk');
      await field(tester, 'Nominal', amount);
      // The selected wallet includes its latest balance in the menu.
      final walletField = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Dompet',
      );
      await tester.ensureVisible(walletField);
      await tester.tap(walletField);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('BCA ·').last);
      await tester.pumpAndSettle();
      await choose(tester, 'Kategori', category);
      await tapText(tester, 'Simpan');
      await tapText(tester, 'Simpan');
      await waitGone(tester, find.text('Catat keuangan'));
      await waitFor(tester, find.text('Dompet saya'));
    }

    await record('income', '500000', 'Gaji');
    await record('expense', '35000', 'Makanan & Minuman');
    await tapText(tester, 'Catat');
    await tapText(tester, 'Transfer');
    await field(tester, 'Nominal', '250000');
    final src = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Dompet asal',
    );
    await tester.tap(src);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('BCA ·').last);
    await tester.pumpAndSettle();
    await choose(tester, 'Dompet tujuan', 'GoPay');
    await field(tester, 'Biaya admin', '2500');
    await tapText(tester, 'Simpan');
    await tapText(tester, 'Simpan');
    await waitGone(tester, find.text('Catat keuangan'));
    await waitFor(tester, find.text('Dompet saya'));
    await tapText(tester, 'Beranda');
    await waitFor(tester, find.text('Rp1.462.500'));
    await tapText(tester, 'Riwayat');
    await waitFor(tester, find.text('BCA → GoPay'));
    await tapText(tester, 'BCA → GoPay');
    await waitFor(tester, find.text('Detail pencatatan'));
    await tapText(tester, 'Batalkan pencatatan');
    await tapText(tester, 'Batalkan pencatatan');
    await waitFor(tester, find.text('Catat ulang'));
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Beranda');
    await waitFor(tester, find.text('Rp1.465.000'));
    // Independent second-device session writes while the first UI remains open.
    final second = ApiClient(
      baseUrl: ApiClient.defaultUrl(),
      vault: _MemoryVault(),
    );
    await second.login('emulator@example.com', 'TestPassword123!');
    final wallets =
        ((await second.request('/wallets'))['data']['wallets'] as List)
            .cast<Json>();
    final categories =
        ((await second.request('/categories'))['data']['categories'] as List)
            .cast<Json>();
    final started = DateTime.now();
    await second.mutate('/transactions', {
      'type': 'expense',
      'amount': 1000,
      'wallet_id': wallets.firstWhere((w) => w['name'] == 'BCA')['id'],
      'category_id': categories.firstWhere(
        (c) => c['name'] == 'Makanan & Minuman',
      )['id'],
      'transaction_at': DateTime.now().toUtc().toIso8601String(),
    });
    await waitFor(tester, find.text('Rp1.464.000'), seconds: 20);
    expect(DateTime.now().difference(started).inSeconds, lessThanOrEqualTo(20));
    await second.logout();
    final reconciliation = (await setup.request('/health', auth: false));
    expect(reconciliation['success'], true);
  });
}

class _MemoryVault implements Vault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
