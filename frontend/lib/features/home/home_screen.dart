import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/kosi.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../reports/reports_screen.dart';
import '../transactions/history_screen.dart';
import '../transactions/transaction_form.dart';
import 'payday_card.dart';

class HomeScreen extends ConsumerWidget {
  final bool animateGreeting;
  const HomeScreen({super.key, required this.animateGreeting});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final summary = data.summary;
    final colors = context.palette;
    final text = Theme.of(context).textTheme;
    final wallets = data.wallets.where((wallet) => !wallet.archived).toList();
    String money(int amount) => displayMoney(amount, hidden: data.hideBalance);
    final mascot = Kosi(
      size: 98,
      motion: animateGreeting ? KosiMotion.greeting : null,
    );

    final balance = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Total saldo aktif',
          style: text.bodyMedium?.copyWith(color: colors.onBalance),
        ),
        const SizedBox(height: 6),
        Text(
          summary == null ? '—' : money(summary['total_balance'] ?? 0),
          style: TextStyle(
            color: colors.onBalance,
            fontSize: 32,
            height: 1.15,
            fontWeight: FontWeight.w700,
            fontFeatures: tabularFigures,
          ),
        ),
        if (data.syncedAt != null) ...[
          const SizedBox(height: 10),
          Text(
            'Diperbarui ${dateLabel(data.syncedAt!)}',
            style: text.bodySmall?.copyWith(color: colors.onBalance),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(
            'Halo, ${data.profile?['name'] ?? ''} 👋',
            style: text.headlineSmall,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.balance,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: data.hideBalance
                        ? 'Tampilkan saldo'
                        : 'Samarkan saldo',
                    onPressed: controller.toggleHidden,
                    icon: Icon(
                      data.hideBalance
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: colors.onBalance,
                    ),
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final beside =
                        constraints.maxWidth >= 280 &&
                        MediaQuery.textScalerOf(context).scale(14) <= 18;
                    return beside
                        ? Row(
                            children: [
                              Expanded(child: balance),
                              const SizedBox(width: 8),
                              mascot,
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              balance,
                              Align(
                                alignment: Alignment.centerRight,
                                child: mascot,
                              ),
                            ],
                          );
                  },
                ),
              ],
            ),
          ),
        ),
        SectionTitle(
          'Aksi cepat',
          action: TextButton(
            onPressed: () => openTransaction(context),
            child: const Text('Catat sekarang'),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final row =
                constraints.maxWidth >= 288 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (type, icon) in [
                  ('expense', Icons.north_east),
                  ('income', Icons.south_west),
                  ('transfer', Icons.swap_horiz),
                ])
                  SizedBox(
                    width: row
                        ? (constraints.maxWidth - 16) / 3
                        : constraints.maxWidth,
                    child: _QuickAction(type: type, icon: icon),
                  ),
              ],
            );
          },
        ),
        const PaydayCard(),
        const SectionTitle('Ringkasan periode'),
        const PeriodPicker(),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 620
                ? (constraints.maxWidth - 24) / 3
                : constraints.maxWidth;
            return Wrap(
              spacing: 12,
              children: [
                for (final (label, field, tone, icon) in [
                  (
                    'Pemasukan',
                    'total_income',
                    colors.income,
                    Icons.south_west,
                  ),
                  (
                    'Pengeluaran',
                    'total_expense',
                    colors.expense,
                    Icons.north_east,
                  ),
                  (
                    'Arus kas bersih',
                    'net_cash_flow',
                    colors.transfer,
                    Icons.monitor_heart_outlined,
                  ),
                ])
                  SizedBox(
                    width: width,
                    child: Card(
                      child: ListTile(
                        leading: ToneIcon(icon: icon, tone: tone),
                        title: Text(label, style: text.bodyMedium),
                        subtitle: Text(
                          summary == null ? '—' : money(summary[field] ?? 0),
                          style: text.titleLarge?.copyWith(
                            fontFeatures: tabularFigures,
                            color: colors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (summary != null)
          Text(
            'Termasuk biaya admin ${money(summary['total_admin_fee'] ?? 0)}.',
            style: text.bodySmall,
          ),
        SectionTitle(
          'Saldo per dompet',
          action: TextButton(
            onPressed: () => controller.selectTab(AppTab.wallets),
            child: const Text('Lihat dompet'),
          ),
        ),
        if (wallets.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (final wallet in wallets)
                  ListTile(
                    leading: ToneIcon(
                      icon: walletIcon(wallet.type),
                      tone: colors.income,
                    ),
                    title: Text(wallet.name),
                    subtitle: Text(
                      '${walletTypes[wallet.type]}${wallet.isDefault ? ' · Utama' : ''}\n${money(wallet.balance)}',
                      style: const TextStyle(fontFeatures: tabularFigures),
                    ),
                    isThreeLine: true,
                  ),
              ],
            ),
          )
        else if (data.walletsFresh)
          const EmptyState(
            'Belum ada dompet aktif',
            'Buka Dompet untuk membuat atau mengaktifkan dompet.',
          ),
        SectionTitle(
          'Pencatatan terbaru',
          action: TextButton(
            onPressed: () => controller.selectTab(AppTab.history),
            child: const Text('Lihat riwayat'),
          ),
        ),
        if (data.recent.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (final entry in data.recent)
                  EntryTile(
                    entry,
                    hidden: data.hideBalance,
                    onTap: () => openDetail(context, entry.id),
                  ),
              ],
            ),
          )
        else if (data.ready && !data.loading && data.error == null)
          const EmptyState(
            'Belum ada pencatatan',
            'Pilih jenis transaksi untuk mulai mencatat.',
          ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  final String type;
  final IconData icon;
  const _QuickAction({required this.type, required this.icon});

  @override
  Widget build(BuildContext context) {
    final tone = context.palette.toneFor(type);
    final label = typeLabels[type]!;
    return OutlinedButton(
      key: ValueKey('quick-$type'),
      onPressed: () => openTransaction(context, initialType: type),
      style: OutlinedButton.styleFrom(
        backgroundColor: tone.background,
        foregroundColor: tone.foreground,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        side: BorderSide(color: tone.foreground.withValues(alpha: .38)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
