import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/kosi.dart';
import 'core/models.dart';
import 'core/state.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/auth/auth_screen.dart';
import 'features/home/home_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/transactions/history_screen.dart';
import 'features/transactions/transaction_form.dart';
import 'features/wallets/wallets_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    key: ValueKey(ref.watch(appProvider.select((data) => data.profile?['id']))),
    title: 'KucingKeuangan',
    debugShowCheckedModeBanner: false,
    locale: const Locale('id', 'ID'),
    supportedLocales: const [Locale('id', 'ID')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: kucingTheme(Brightness.light),
    darkTheme: kucingTheme(Brightness.dark),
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
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Membuka aplikasi'),
        ),
      );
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
  Timer? _timer;
  bool _active = true, _leftHome = false, _retrying = false;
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
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_active) ref.read(appProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) ref.read(appProvider.notifier).refresh(force: true);
  }

  void _select(int index) {
    ref.read(appProvider.notifier).selectTab(AppTab.values[index]);
  }

  Future<void> _retry() async {
    final pending = ref.read(appProvider).pending;
    if (pending == null || _retrying) return;
    setState(() => _retrying = true);
    try {
      await ref.read(appProvider.notifier).retryPending();
      if (mounted) {
        message(
          context,
          'Simpanan terkonfirmasi.',
          motion: KosiMotion.fromPending(pending),
        );
      }
    } catch (e) {
      if (mounted) message(context, e.toString());
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appProvider.select((state) => state.tab), (_, tab) {
      if (tab != AppTab.home) _leftHome = true;
    });
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final index = data.tab.index;
    final colors = context.palette;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final gold = KucingPalette.gold;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            openTransaction(context),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            openTransaction(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              wide ? labels[index] : 'KucingKeuangan',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700, color: colors.text),
            ),
            actions: [
              if (data.syncedAt != null && wide)
                Center(
                  child: Text(
                    'Diperbarui ${dateLabel(data.syncedAt!)}',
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
                icon: const Icon(Icons.account_circle_outlined),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            bottom: wide,
            child: Row(
              children: [
                if (wide)
                  SizedBox(
                    width: 224,
                    child: Material(
                      color: colors.surface,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.pets,
                                  color: colors.income.foreground,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'KucingKeuangan',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (var i = 0; i < labels.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                selected: index == i,
                                selectedTileColor: colors.income.background,
                                selectedColor: colors.income.foreground,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: Icon(icons[i]),
                                title: Text(labels[i]),
                                onTap: () => _select(i),
                              ),
                            ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: gold.background,
                              foregroundColor: gold.foreground,
                            ),
                            onPressed: () => openTransaction(context),
                            icon: const Icon(Icons.add),
                            label: const Text('Catat · ⌘N'),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (data.loading)
                        const LinearProgressIndicator(
                          minHeight: 2,
                          semanticsLabel: 'Memperbarui data',
                        ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: () => controller.refresh(force: true),
                          child: ListView(
                            key: PageStorageKey(data.tab),
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              wide ? 32 : 16,
                              12,
                              wide ? 32 : 16,
                              32,
                            ),
                            children: [
                              Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1100,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (data.pending != null)
                                        StatusNotice(
                                          icon: Icons.schedule,
                                          tone: colors.pending,
                                          title: 'Simpanan belum terkonfirmasi',
                                          detail:
                                              'Ulangi percobaan yang tersimpan.',
                                          action: TextButton(
                                            onPressed: _retrying
                                                ? null
                                                : _retry,
                                            child: Text(
                                              _retrying
                                                  ? 'Mengulang…'
                                                  : 'Coba lagi',
                                            ),
                                          ),
                                        )
                                      else if (data.error != null)
                                        StatusNotice(
                                          icon: Icons.cloud_off_outlined,
                                          tone: colors.expense,
                                          title: 'Pembaruan data gagal',
                                          detail:
                                              '${data.error}\n${data.syncedAt == null ? 'Belum disinkronkan' : 'Data terakhir ${dateLabel(data.syncedAt!)}'}',
                                          action: TextButton(
                                            onPressed: () =>
                                                controller.refresh(force: true),
                                            child: const Text('Muat ulang'),
                                          ),
                                        ),
                                      switch (data.tab) {
                                        AppTab.home => HomeScreen(
                                          animateGreeting: !_leftHome,
                                        ),
                                        AppTab.wallets => const WalletsScreen(),
                                        AppTab.history => const HistoryScreen(),
                                        AppTab.reports => const ReportsScreen(),
                                      },
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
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
                      _select(i < 2 ? i : i - 1);
                    }
                  },
                  destinations: [
                    for (var i = 0; i < labels.length; i++) ...[
                      if (i == 2)
                        NavigationDestination(
                          label: 'Catat',
                          tooltip: 'Buka pencatatan',
                          icon: Container(
                            width: 42,
                            height: 34,
                            decoration: BoxDecoration(
                              color: gold.background,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.add, color: gold.foreground),
                          ),
                        ),
                      NavigationDestination(
                        icon: Icon(icons[i]),
                        label: labels[i],
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
