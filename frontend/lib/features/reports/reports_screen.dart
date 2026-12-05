import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

const chartColors = [
  terracotta,
  sage,
  Color(0xFFC49F5D),
  Color(0xFF738398),
  Color(0xFF99718C),
  Color(0xFF788760),
  Color(0xFFB9896C),
];

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider),
        controller = ref.read(appProvider.notifier);
    final items = (data.report?['expense_by_category'] as List? ?? [])
        .cast<Json>();
    final total = data.report?['total_expense'] as int? ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Uangmu dipakai untuk apa?'),
        const Text('Pengeluaran dan biaya admin, dikelompokkan per kategori.'),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            PeriodPicker(),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                key: ValueKey(controller.reportWallet),
                initialValue:
                    data.wallets.any(
                      (wallet) => wallet.id == controller.reportWallet,
                    )
                    ? controller.reportWallet
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Dompet pengeluaran',
                ),
                items: [
                  const DropdownMenuItem(child: Text('Semua dompet')),
                  ...data.wallets.map(
                    (w) => DropdownMenuItem(value: w.id, child: Text(w.name)),
                  ),
                ],
                onChanged: (v) =>
                    controller.setFilters(wallet: v, clearWallet: v == null),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        if (data.ready && total == 0)
          const EmptyState(
            'Belum ada pengeluaran',
            'Pengeluaran pada periode pilihan akan tampil di sini.',
          )
        else if (data.ready) ...[
          Center(
            child: SizedBox(
              width: 240,
              height: 240,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Semantics(
                    label:
                        'Grafik pengeluaran per kategori. Rincian ada di daftar di bawah.',
                    child: CustomPaint(
                      size: const Size(240, 240),
                      painter: DonutPainter(
                        items
                            .map((i) => (i['total_amount'] as int).toDouble())
                            .toList(),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Total pengeluaran'),
                      Text(
                        rupiah(total),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          ...items.asMap().entries.map((entry) {
            final i = entry.key, item = entry.value;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 6,
                backgroundColor: chartColors[i % chartColors.length],
              ),
              title: Text(item['category_name']),
              subtitle: Text(
                '${item['transaction_count']} pencatatan · ${item['percentage']}%',
              ),
              trailing: Text(rupiah(item['total_amount'])),
            );
          }),
        ],
        const SizedBox(height: 20),
        const Text(
          'Pokok transfer dan saldo awal dikecualikan. Biaya admin mengikuti dompet asal. Pencatatan yang dibatalkan tidak ikut total.',
        ),
      ],
    );
  }
}

class PeriodPicker extends ConsumerWidget {
  const PeriodPicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    return SizedBox(
      width: 190,
      child: DropdownButtonFormField<String>(
        key: ValueKey(controller.period),
        initialValue: controller.period,
        decoration: const InputDecoration(labelText: 'Periode WIB'),
        items: periodLabels.entries
            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
            .toList(),
        onChanged: (v) {
          if (v != null) controller.setFilters(selectedPeriod: v);
        },
      ),
    );
  }
}

class DonutPainter extends CustomPainter {
  final List<double> amounts;
  DonutPainter(this.amounts);
  @override
  void paint(Canvas canvas, Size size) {
    final total = amounts.fold(0.0, (a, b) => a + b),
        rect = Rect.fromLTWH(16, 16, size.width - 32, size.height - 32);
    double start = -math.pi / 2;
    for (var i = 0; i < amounts.length; i++) {
      final angle = amounts[i] / total * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        angle,
        false,
        Paint()
          ..color = chartColors[i % chartColors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 26,
      );
      start += angle;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter oldDelegate) => true;
}
