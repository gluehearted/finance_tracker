import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'calendar_report.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final calendar = controller.showCalendar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Laporan'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Ringkasan'),
              selected: !calendar,
              onSelected: (_) => controller.setReportView(calendar: false),
            ),
            ChoiceChip(
              label: const Text('Kalender'),
              selected: calendar,
              onSelected: (_) => controller.setReportView(calendar: true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (!calendar) const PeriodPicker(),
            SizedBox(
              width: 235,
              child: DropdownButtonFormField<String>(
                key: ValueKey((controller.reportWallet, calendar)),
                initialValue:
                    data.wallets.any(
                      (wallet) => wallet.id == controller.reportWallet,
                    )
                    ? controller.reportWallet
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: calendar
                      ? 'Dompet arus kas'
                      : 'Dompet pengeluaran',
                ),
                items: [
                  const DropdownMenuItem(child: Text('Semua dompet')),
                  ...data.wallets.map(
                    (wallet) => DropdownMenuItem(
                      value: wallet.id,
                      child: Text(wallet.name, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: (value) => controller.setFilters(
                  wallet: value,
                  clearWallet: value == null,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (calendar) const CalendarReport() else const _ExpenseSummary(),
      ],
    );
  }
}

class _ExpenseSummary extends ConsumerWidget {
  const _ExpenseSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final report = data.report;
    final range = report?['period'] as Json?;
    final items = (report?['expense_by_category'] as List? ?? []).cast<Json>();
    final total = report?['total_expense'] as int? ?? 0;
    final colors = context.palette;
    final text = Theme.of(context).textTheme;
    final chartColors = [
      colors.expense.foreground,
      colors.income.foreground,
      colors.transfer.foreground,
      colors.pending.foreground,
      colors.border,
    ];
    String money(int amount) => displayMoney(amount, hidden: data.hideBalance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Laporan pengeluaran'),
        if (range != null)
          Text(
            reportRange(range, rolling: controller.period == '7d'),
            style: text.bodyMedium,
          ),
        FetchNotice(
          status: data.reportStatus,
          hasData: report != null,
          subject: 'laporan pengeluaran',
          retry: () => controller.refresh(),
        ),
        const SizedBox(height: 16),
        if (report != null && total == 0)
          const EmptyState(
            'Belum ada pengeluaran',
            'Pengeluaran dan biaya admin pada periode pilihan akan tampil di sini.',
          )
        else if (report != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total pengeluaran', style: text.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    money(total),
                    style: text.headlineSmall?.copyWith(
                      fontFeatures: tabularFigures,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Semantics(
                      label:
                          'Grafik pengeluaran per kategori. Rincian tersedia di daftar kategori.',
                      child: CustomPaint(
                        size: const Size.square(168),
                        painter: DonutPainter(
                          items
                              .map(
                                (item) =>
                                    (item['total_amount'] as int).toDouble(),
                              )
                              .toList(),
                          chartColors,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('Per kategori'),
          Card(
            child: Column(
              children: [
                for (final (index, item) in items.indexed)
                  ListTile(
                    leading: ExcludeSemantics(
                      child: CircleAvatar(
                        radius: 6,
                        backgroundColor:
                            chartColors[index % chartColors.length],
                      ),
                    ),
                    title: Text(item['category_name'], style: text.titleMedium),
                    subtitle: Text(
                      '${money(item['total_amount'])} · ${item['percentage']}%\n${item['transaction_count']} pencatatan',
                      style: text.bodyMedium?.copyWith(
                        fontFeatures: tabularFigures,
                      ),
                    ),
                    isThreeLine: true,
                  ),
              ],
            ),
          ),
          Text(
            'Biaya admin mengikuti dompet asal. Total mencakup pengeluaran dan biaya dari pencatatan yang masih tercatat.',
            style: text.bodySmall,
          ),
        ],
      ],
    );
  }
}

class PeriodPicker extends ConsumerWidget {
  const PeriodPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appProvider.notifier);
    ref.watch(appProvider.select((_) => controller.period));
    final period = controller.period;
    return SizedBox(
      width: 190,
      child: DropdownButtonFormField<String>(
        key: ValueKey(period),
        initialValue: period,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Periode WIB'),
        items: periodLabels.entries
            .map(
              (entry) =>
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            )
            .toList(),
        onChanged: (value) {
          if (value != null) controller.setFilters(selectedPeriod: value);
        },
      ),
    );
  }
}

class DonutPainter extends CustomPainter {
  final List<double> amounts;
  final List<Color> colors;
  DonutPainter(this.amounts, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final total = amounts.fold(0.0, (sum, value) => sum + value);
    if (total <= 0) return;
    final rect = Rect.fromLTWH(16, 16, size.width - 32, size.height - 32);
    double start = -math.pi / 2;
    for (var i = 0; i < amounts.length; i++) {
      final angle = amounts[i] / total * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        angle,
        false,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22,
      );
      start += angle;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter old) =>
      !listEquals(amounts, old.amounts) || !listEquals(colors, old.colors);
}
