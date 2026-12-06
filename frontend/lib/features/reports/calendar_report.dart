import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../transactions/history_screen.dart';

class CalendarReport extends ConsumerWidget {
  const CalendarReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final selected = controller.calendarDate;
    final days = {
      for (final day
          in (data.calendarMonth?['days'] as List? ?? []).cast<Json>())
        day['date'] as String: day,
    };
    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthGrid(selected: selected, days: days),
        FetchNotice(
          status: data.calendarMonthStatus,
          hasData: data.calendarMonth != null,
          subject: 'kalender',
          retry: controller.reloadCalendar,
        ),
      ],
    );
    final details = _DayDetails(
      selected: selected,
      total: days[isoDay(selected)],
    );
    final sync = data.calendarSyncStatus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sync.loading && sync.syncedAt == null)
          const LinearProgressIndicator(
            semanticsLabel: 'Menyinkronkan riwayat',
          ),
        if (sync.error != null)
          StatusNotice(
            icon: Icons.sync_problem_outlined,
            tone: context.palette.pending,
            title: sync.syncedAt == null
                ? 'Riwayat lokal belum tersedia'
                : 'Menampilkan riwayat lokal',
            detail: [
              if (sync.syncedAt case final time?)
                'Terakhir disinkronkan ${dateLabel(time)}',
              sync.error!,
            ].join('\n'),
          ),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= 750
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: calendar),
                    const SizedBox(width: 20),
                    Expanded(child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [calendar, const SizedBox(height: 12), details],
                ),
        ),
      ],
    );
  }
}

class _MonthGrid extends ConsumerStatefulWidget {
  const _MonthGrid({required this.selected, required this.days});
  final DateTime selected;
  final Map<String, Json> days;

  @override
  ConsumerState<_MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends ConsumerState<_MonthGrid> {
  final _focus = [for (var day = 1; day <= 31; day++) FocusNode()];

  @override
  void dispose() {
    for (final node in _focus) {
      node.dispose();
    }
    super.dispose();
  }

  void _moveFocus(int delta) {
    final focused = _focus.indexWhere((node) => node.hasFocus) + 1;
    final selected = widget.selected;
    final day = DateTime.utc(
      selected.year,
      selected.month,
      (focused == 0 ? selected.day : focused) + delta,
    );
    ref.read(appProvider.notifier).selectCalendarDay(day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.selected == day) _focus[day.day - 1].requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(appProvider.notifier);
    final selected = widget.selected;
    final month = DateTime.utc(selected.year, selected.month);
    final daysInMonth = DateTime.utc(selected.year, selected.month + 1, 0).day;
    final offset = month.weekday - 1;
    final rows = (offset + daysInMonth + 6) ~/ 7;
    final weekdayLabels = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    final today = wibDay(ref.read(currentTimeProvider)());
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Bulan sebelumnya',
                  onPressed: () => controller.moveCalendarMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    DateFormat('MMMM yyyy', 'id_ID').format(month),
                    style: text.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Bulan berikutnya',
                  onPressed: () => controller.moveCalendarMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Align(
              child: TextButton(
                onPressed: selected == today
                    ? null
                    : () => controller.selectCalendarDay(today),
                child: const Text('Hari ini'),
              ),
            ),
            Row(
              children: [
                for (final label in weekdayLabels)
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label, style: text.labelMedium),
                      ),
                    ),
                  ),
              ],
            ),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    _moveFocus(-1),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    _moveFocus(1),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveFocus(-7),
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveFocus(7),
              },
              child: FocusTraversalGroup(
                policy: WidgetOrderTraversalPolicy(),
                child: Column(
                  children: [
                    for (var row = 0; row < rows; row++)
                      Row(
                        children: [
                          for (var column = 0; column < 7; column++)
                            Expanded(
                              child: _dayButton(
                                context,
                                month,
                                row * 7 + column + 1 - offset,
                                daysInMonth,
                                today,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                _MarkerLabel(
                  icon: Icons.add,
                  label: 'Pemasukan',
                  color: palette.income.foreground,
                ),
                _MarkerLabel(
                  icon: Icons.remove,
                  label: 'Pengeluaran',
                  color: palette.expense.foreground,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayButton(
    BuildContext context,
    DateTime month,
    int day,
    int daysInMonth,
    DateTime today,
  ) {
    if (day < 1 || day > daysInMonth) return const SizedBox(height: 52);
    final date = DateTime.utc(month.year, month.month, day);
    final sums = widget.days[isoDay(date)];
    final hasIncome = (sums?['income'] as int? ?? 0) > 0;
    final hasExpense = (sums?['expense'] as int? ?? 0) > 0;
    final selected = date == widget.selected;
    final palette = context.palette;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      label: [
        calendarDayLabel(date),
        if (date == today) 'hari ini',
        if (hasIncome) 'ada pemasukan',
        if (hasExpense) 'ada pengeluaran',
      ].join(', '),
      child: TextButton(
        focusNode: _focus[day - 1],
        onPressed: () => ref.read(appProvider.notifier).selectCalendarDay(date),
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 52),
          backgroundColor: selected ? scheme.secondaryContainer : null,
          foregroundColor: selected
              ? scheme.onSecondaryContainer
              : scheme.onSurface,
          side: date == today ? BorderSide(color: scheme.outline) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text('$day')),
              SizedBox(
                height: 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (hasIncome)
                      Icon(
                        Icons.add,
                        size: 11,
                        color: palette.income.foreground,
                      ),
                    if (hasExpense)
                      Icon(
                        Icons.remove,
                        size: 11,
                        color: palette.expense.foreground,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkerLabel extends StatelessWidget {
  const _MarkerLabel({
    required this.icon,
    required this.label,
    required this.color,
  });
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 4),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _DayDetails extends ConsumerWidget {
  const _DayDetails({required this.selected, required this.total});
  final DateTime selected;
  final Json? total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final payload = data.calendarEntries;
    final entries = (payload?['items'] as List? ?? [])
        .cast<Json>()
        .map(Entry.fromJson)
        .toList();
    String money(int amount) => displayMoney(amount, hidden: data.hideBalance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(calendarDayLabel(selected)),
        if (data.calendarMonth != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 20,
                runSpacing: 10,
                children: [
                  Text('Pemasukan ${money(total?['income'] as int? ?? 0)}'),
                  Text('Pengeluaran ${money(total?['expense'] as int? ?? 0)}'),
                  Text("${total?['count'] ?? 0} pencatatan"),
                ],
              ),
            ),
          ),
        FetchNotice(
          status: data.calendarDayStatus,
          hasData: payload != null,
          subject: 'rincian harian',
          retry: controller.reloadCalendar,
        ),
        if (payload != null && entries.isEmpty)
          const EmptyState(
            'Belum ada arus kas',
            'Pemasukan, pengeluaran, dan biaya admin akan tampil di sini.',
          ),
        for (final entry in entries)
          Card(
            child: ListTile(
              title: Text(
                entry.type == 'transfer' ? 'Biaya Admin' : entry.title,
              ),
              subtitle: Text(
                '${clockLabel(entry.at)} · ${entry.type == 'income' ? entry.destinationName : entry.sourceName}\n'
                '${entry.type == 'income' ? 'Pemasukan' : 'Pengeluaran'} ${money(entry.type == 'transfer' ? entry.fee : entry.amount)}',
              ),
              onTap: () => showDialog(
                context: context,
                builder: (_) =>
                    TransactionDetail(id: entry.id, localEntry: entry),
              ),
            ),
          ),
        if (controller.calendarPage > 1 || payload?['has_more'] == true)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Rincian halaman sebelumnya',
                onPressed:
                    controller.calendarPage > 1 &&
                        !data.calendarDayStatus.loading
                    ? () => controller.moveCalendarPage(next: false)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text('Halaman ${controller.calendarPage}'),
              IconButton(
                tooltip: 'Rincian halaman berikutnya',
                onPressed:
                    payload?['has_more'] == true &&
                        !data.calendarDayStatus.loading
                    ? () => controller.moveCalendarPage(next: true)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}
