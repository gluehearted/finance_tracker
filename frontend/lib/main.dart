import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/models.dart';
import 'core/state.dart';
import 'core/widgets.dart';
import 'features/auth/auth_screen.dart';
import 'features/wallets/wallets_screen.dart';
import 'features/transactions/history_screen.dart';
import 'features/transactions/transaction_form.dart';
import 'features/reports/reports_screen.dart';
import 'features/settings/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    key: ValueKey(ref.watch(appProvider.select((s) => s.profile?['id']))),
    title: 'KucingKeuangan',
    debugShowCheckedModeBanner: false,
    locale: const Locale('id', 'ID'),
    supportedLocales: const [Locale('id', 'ID')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFFFAF7F2),
      colorScheme: ColorScheme.fromSeed(
        seedColor: terracotta,
        primary: terracotta,
        surface: const Color(0xFFFAF7F2),
        onSurface: ink,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFAF7F2),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDDD5CE)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDDD5CE)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.only(bottom: 12),
      ),
    ),
    home: const AppRoot(),
  );
}

class AppRoot extends ConsumerWidget {
  const AppRoot({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kDebugMode &&
        (configuredUrl.isEmpty ||
            Uri.tryParse(configuredUrl)?.scheme != 'https')) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Konfigurasi rilis belum lengkap. Buat build dengan URL API HTTPS.',
            ),
          ),
        ),
      );
    }
    final data = ref.watch(appProvider);
    if (data.booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (data.profile == null) return const AuthScreen();
    return const AppShell();
  }
}

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  Timer? timer;
  bool active = true;
  static const labels = ['Beranda', 'Dompet', 'Riwayat', 'Laporan'];
  static const icons = [
    Icons.home_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.receipt_long_outlined,
    Icons.donut_large_outlined,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (active) ref.read(appProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (active) ref.read(appProvider.notifier).refresh(force: true);
  }

  void select(int i) {
    ref.read(appProvider.notifier).selectTab(AppTab.values[i]);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider),
        controller = ref.read(appProvider.notifier);
    final index = data.tab.index;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            openTransaction(context),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            openTransaction(context),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final body = Column(
              children: [
                if (data.loading) const LinearProgressIndicator(minHeight: 2),
                if (data.error != null)
                  Material(
                    color: const Color(0xFFF3E3D9),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${data.error}\n${data.syncedAt == null ? 'Belum disinkronkan' : 'Data terakhir ${dateLabel(data.syncedAt!)}'}',
                            ),
                          ),
                          IconButton(
                            tooltip: 'Muat ulang',
                            onPressed: () => controller.refresh(force: true),
                            icon: const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (data.pending != null)
                  Material(
                    color: const Color(0xFFF8EDC9),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.hourglass_top),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Simpanan belum terkonfirmasi. Ulangi percobaan yang tersimpan.',
                            ),
                          ),
                          TextButton(
                            onPressed: () => perform(
                              context,
                              controller.retryPending,
                              success: 'Simpanan terkonfirmasi.',
                            ),
                            child: const Text('Coba lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => controller.refresh(force: true),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        wide ? 40 : 20,
                        12,
                        wide ? 40 : 20,
                        40,
                      ),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1100),
                            child: switch (index) {
                              0 => const HomeScreen(),
                              1 => const WalletsScreen(),
                              2 => const HistoryScreen(),
                              _ => const ReportsScreen(),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
            return Scaffold(
              appBar: AppBar(
                title: Text(wide ? labels[index] : 'KucingKeuangan'),
                actions: [
                  if (data.syncedAt != null && wide)
                    Center(
                      child: Text(
                        'Terakhir ${dateLabel(data.syncedAt!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Segarkan data',
                    onPressed: () => controller.refresh(force: true),
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Profil & pengaturan',
                    onPressed: () => openSettings(context),
                    icon: const Icon(Icons.person_outline),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              body: SafeArea(
                child: Row(
                  children: [
                    if (wide)
                      Container(
                        width: 224,
                        decoration: const BoxDecoration(
                          border: Border(
                            right: BorderSide(color: Color(0xFFE6DFD7)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Row(
                                children: [
                                  Icon(Icons.pets, color: terracotta),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'KucingKeuangan',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (var i = 0; i < 4; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                child: ListTile(
                                  selected: index == i,
                                  selectedTileColor: const Color(0xFFEEDFD6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  leading: Icon(icons[i]),
                                  title: Text(labels[i]),
                                  onTap: () => select(i),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: FilledButton.icon(
                                onPressed: () => openTransaction(context),
                                icon: const Icon(Icons.pets),
                                label: const Text('Catat · ⌘N'),
                              ),
                            ),
                            const Spacer(),
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'Satu catatan kecil,\nsatu langkah lebih tenang.',
                                style: TextStyle(color: Color(0xFF83756C)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(child: body),
                  ],
                ),
              ),
              bottomNavigationBar: wide
                  ? null
                  : NavigationBar(
                      selectedIndex: index < 2 ? index : index + 1,
                      onDestinationSelected: (i) {
                        if (i == 2) {
                          openTransaction(context);
                        } else {
                          select(i < 2 ? i : i - 1);
                        }
                      },
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.home_outlined),
                          label: 'Beranda',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.account_balance_wallet_outlined),
                          label: 'Dompet',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.pets, color: terracotta),
                          label: 'Catat',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.receipt_long_outlined),
                          label: 'Riwayat',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.donut_large_outlined),
                          label: 'Laporan',
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider),
        controller = ref.read(appProvider.notifier);
    final summary = data.summary;
    String money(int n) => data.hideBalance ? 'Rp ••••••' : rupiah(n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          'Halo, ${data.profile?['name'] ?? ''} 👋',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text('Mari beri setiap rupiah tempat yang jelas.'),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFEAD9CB),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Total saldo aktif')),
                  IconButton(
                    tooltip: data.hideBalance
                        ? 'Tampilkan saldo'
                        : 'Samarkan saldo',
                    onPressed: controller.toggleHidden,
                    icon: Icon(
                      data.hideBalance
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ],
              ),
              Text(
                summary == null ? '—' : money(summary['total_balance'] ?? 0),
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => openTransaction(context),
                icon: const Icon(Icons.pets),
                label: const Text('Catat sekarang'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const PeriodPicker(),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final width = c.maxWidth >= 650
                ? (c.maxWidth - 24) / 3
                : c.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                metric(
                  context,
                  'Pemasukan',
                  summary == null ? '—' : money(summary['total_income'] ?? 0),
                  sage,
                  width,
                ),
                metric(
                  context,
                  'Pengeluaran',
                  summary == null ? '—' : money(summary['total_expense'] ?? 0),
                  terracotta,
                  width,
                ),
                metric(
                  context,
                  'Arus kas bersih',
                  summary == null ? '—' : money(summary['net_cash_flow'] ?? 0),
                  ink,
                  width,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        if (summary != null)
          Text(
            'Termasuk biaya admin ${money(summary['total_admin_fee'] ?? 0)}.',
          ),
        const SectionTitle('Saldo per dompet'),
        ...data.wallets
            .where((w) => !w.archived)
            .map(
              (w) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(w.name),
                subtitle: Text(
                  '${walletTypes[w.type]}${w.isDefault ? ' · Utama' : ''}',
                ),
                trailing: Text(
                  money(w.balance),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
        const SectionTitle('Pencatatan terbaru'),
        if (data.ready &&
            !data.loading &&
            data.error == null &&
            data.recent.isEmpty)
          const EmptyState(
            'Mulai dari satu catatan',
            'Catat pemasukan, pengeluaran, atau perpindahan uangmu.',
          ),
        ...data.recent.map(
          (e) => EntryTile(e, onTap: () => openDetail(context, e.id)),
        ),
      ],
    );
  }

  Widget metric(
    BuildContext context,
    String label,
    String value,
    Color color,
    double width,
  ) => SizedBox(
    width: width,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 12),
            Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(color: color),
            ),
          ],
        ),
      ),
    ),
  );
}
