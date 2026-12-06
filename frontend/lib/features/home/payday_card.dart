import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/kosi.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../planning/planning_form.dart';

class PaydayCard extends ConsumerWidget {
  const PaydayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final controller = ref.read(appProvider.notifier);
    final plan = data.payday;
    if (plan?['status'] == 'unavailable') return const SizedBox.shrink();

    final settings = plan?['settings'] as Json?;
    final payday = settings?['payday_date'] as String?;
    final localToday = isoDay(wibDay(ref.read(currentTimeProvider)()));
    final status = payday != null && payday.compareTo(localToday) <= 0
        ? 'date_due'
        : plan?['status'];
    final ready = status == 'ready';
    final text = Theme.of(context).textTheme;
    String money(int value) => displayMoney(value, hidden: data.hideBalance);
    final bills = (plan?['bills'] as List? ?? []).cast<Json>();
    final due = bills.where(
      (bill) =>
          bill['paid'] != true &&
          payday != null &&
          (bill['due_date'] as String).compareTo(payday) <= 0,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Kosi(size: 38),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Aman dipakai sampai gajian',
                    style: text.titleMedium,
                  ),
                ),
              ],
            ),
            FetchNotice(
              status: data.paydayStatus,
              hasData: plan != null,
              subject: 'rencana gajian',
              retry: () => controller.refresh(),
            ),
            if (plan != null) ...[
              const SizedBox(height: 8),
              if (ready) ...[
                Text(
                  money(plan['safe'] as int),
                  style: text.headlineSmall?.copyWith(
                    fontFeatures: tabularFigures,
                  ),
                ),
                if ((plan['shortfall'] as int) > 0)
                  Text(
                    'Kekurangan ${money(plan['shortfall'] as int)}',
                    style: TextStyle(color: context.palette.expense.foreground),
                  ),
              ] else
                Text(switch (status) {
                  'date_due' =>
                    'Tanggal gajian sudah tiba. Perbarui tanggal gajian.',
                  'wallets_required' =>
                    'Pilih dompet aktif yang ingin dihitung.',
                  _ =>
                    'Atur tanggal gajian, dompet, dan buffer untuk menghitung uang aman.',
                }),
              if (payday != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Gajian ${calendarDayLabel(DateTime.parse(payday))}',
                  ),
                ),
              if (ready) ...[
                const SizedBox(height: 12),
                _Component(
                  label:
                      'Uang bebas · ${(plan['wallet_ids'] as List).length} dompet',
                  value: money(plan['free'] as int),
                ),
                _Component(
                  label: 'Tagihan sampai gajian',
                  value: money(plan['due'] as int),
                ),
                _Component(
                  label: 'Buffer minimum',
                  value: money(settings!['buffer'] as int),
                ),
                if (due.isNotEmpty) const Divider(),
                for (final bill in due.take(3)) _BillRow(bill: bill),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(
                    onPressed: () => showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _PaydaySettingsForm(plan: plan),
                    ),
                    child: Text(
                      settings == null ? 'Atur gajian' : 'Ubah pengaturan',
                    ),
                  ),
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const _PaydayBills(),
                    ),
                    child: const Text('Kelola tagihan'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Component extends StatelessWidget {
  const _Component({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Flexible(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );
}

class _PaydaySettingsForm extends ConsumerStatefulWidget {
  const _PaydaySettingsForm({required this.plan});
  final Json plan;

  @override
  ConsumerState<_PaydaySettingsForm> createState() =>
      _PaydaySettingsFormState();
}

class _PaydaySettingsFormState extends ConsumerState<_PaydaySettingsForm> {
  late final _settings = widget.plan['settings'] as Json?;
  late final _buffer = TextEditingController(
    text: (_settings?['buffer'] ?? 0).toString(),
  );
  late final _date = TextEditingController(
    text: _settings?['payday_date'] as String?,
  );
  late final _selected = (widget.plan['wallet_ids'] as List? ?? [])
      .cast<String>()
      .toSet();
  List<Wallet> get _active =>
      ref.read(appProvider).wallets.where((w) => !w.archived).toList();
  List<String> get _walletIDs =>
      _active.where((w) => _selected.contains(w.id)).map((w) => w.id).toList();

  @override
  void dispose() {
    _date.dispose();
    _buffer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appProvider.select((data) => data.wallets));
    final today = widget.plan['today'] as String;
    return PlanningForm(
      title: 'Pengaturan gajian',
      path: '/payday/settings',
      payload: () => {
        'payday_date': _date.text,
        'buffer': int.parse(_buffer.text),
        'wallet_ids': _walletIDs,
      },
      fields: (enabled) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DateField(
            controller: _date,
            label: 'Tanggal gajian berikutnya',
            enabled: enabled,
            after: today,
          ),
          const SizedBox(height: 12),
          MoneyField(
            controller: _buffer,
            label: 'Buffer minimum',
            enabled: enabled,
            zero: true,
          ),
          const SizedBox(height: 12),
          FormField<List<String>>(
            validator: (_) =>
                _walletIDs.isEmpty ? 'Pilih minimal satu dompet aktif' : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Dompet yang dihitung'),
                for (final wallet in _active)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(wallet.name),
                    value: _selected.contains(wallet.id),
                    onChanged: enabled
                        ? (checked) {
                            setState(() {
                              if (checked == true) {
                                _selected.add(wallet.id);
                              } else {
                                _selected.remove(wallet.id);
                              }
                            });
                            field.didChange(_walletIDs);
                          }
                        : null,
                  ),
                if (field.errorText case final error?)
                  Text(
                    error,
                    style: TextStyle(color: context.palette.expense.foreground),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaydayBills extends ConsumerWidget {
  const _PaydayBills();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final bills = (data.payday?['bills'] as List? ?? []).cast<Json>();
    return FormFrame(
      title: 'Tagihan manual',
      actions: [
        FilledButton.icon(
          onPressed: data.pending == null ? () => _openBill(context) : null,
          icon: const Icon(Icons.add),
          label: const Text('Tambah tagihan'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Catat pembayaran seperti biasa. Tandai tagihan lunas setelah dibayar.',
          ),
          if (bills.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Belum ada tagihan.'),
            ),
          for (final bill in bills)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _BillRow(bill: bill, editable: true),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _openBill(BuildContext context, [Json? bill]) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _BillForm(bill: bill),
);

class _BillRow extends ConsumerStatefulWidget {
  const _BillRow({required this.bill, this.editable = false});
  final Json bill;
  final bool editable;

  @override
  ConsumerState<_BillRow> createState() => _BillRowState();
}

class _BillRowState extends ConsumerState<_BillRow> {
  bool _busy = false;

  Future<void> _setPaid(bool paid) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await perform(context, () async {
        final controller = ref.read(appProvider.notifier);
        await controller.mutate('/payday/bills/${widget.bill['id']}/paid', {
          'paid': paid,
        });
        if (mounted) await controller.refresh();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    final bill = widget.bill;
    final paid = bill['paid'] == true;
    final enabled = !_busy && data.pending == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          bill['name'] as String,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          '${calendarDayLabel(DateTime.parse(bill['due_date'] as String))} · '
          '${displayMoney(bill['amount'] as int, hidden: data.hideBalance)}'
          '${paid ? ' · Lunas' : ''}',
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: enabled ? () => _setPaid(!paid) : null,
              child: Text(paid ? 'Tandai belum lunas' : 'Tandai lunas'),
            ),
            if (widget.editable)
              TextButton(
                onPressed: enabled ? () => _openBill(context, bill) : null,
                child: const Text('Ubah tagihan'),
              ),
          ],
        ),
      ],
    );
  }
}

class _BillForm extends StatefulWidget {
  const _BillForm({required this.bill});
  final Json? bill;
  @override
  State<_BillForm> createState() => _BillFormState();
}

class _BillFormState extends State<_BillForm> {
  late final _name = TextEditingController(
    text: widget.bill?['name'] as String?,
  );
  late final _amount = TextEditingController(
    text: widget.bill?['amount']?.toString(),
  );
  late final _date = TextEditingController(
    text: widget.bill?['due_date'] as String?,
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlanningForm(
    title: widget.bill == null ? 'Tambah tagihan' : 'Ubah tagihan',
    path: widget.bill == null
        ? '/payday/bills'
        : '/payday/bills/${widget.bill!['id']}',
    payload: () => {
      'name': _name.text.trim(),
      'amount': int.parse(_amount.text),
      'due_date': _date.text,
    },
    fields: (enabled) => Column(
      children: [
        TextFormField(
          controller: _name,
          enabled: enabled,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Nama tagihan'),
          validator: requiredText,
        ),
        const SizedBox(height: 12),
        MoneyField(controller: _amount, enabled: enabled),
        const SizedBox(height: 12),
        _DateField(controller: _date, label: 'Jatuh tempo', enabled: enabled),
      ],
    ),
  );
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.controller,
    required this.label,
    required this.enabled,
    this.after,
  });
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final String? after;

  DateTime? _parse(String value) {
    final date = DateTime.tryParse(value);
    return date != null && date.year >= 1 && isoDay(date) == value
        ? date
        : null;
  }

  Future<void> _choose(BuildContext context) async {
    final today = wibDay(DateTime.now());
    final minimum = after != null
        ? DateTime.parse(after!).add(const Duration(days: 1))
        : DateTime(1);
    final maximum = DateTime(9999, 12, 31);
    final date = _parse(controller.text) ?? today;
    final result = await showDatePicker(
      context: context,
      initialDate: date.isBefore(minimum) ? minimum : date,
      firstDate: minimum,
      lastDate: maximum,
    );
    if (result != null && context.mounted) controller.text = isoDay(result);
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    decoration: InputDecoration(
      labelText: label,
      hintText: 'YYYY-MM-DD',
      suffixIcon: IconButton(
        tooltip: 'Pilih $label',
        onPressed: enabled ? () => _choose(context) : null,
        icon: const Icon(Icons.calendar_today_outlined),
      ),
    ),
    validator: (raw) {
      final value = raw ?? '';
      if (_parse(value) == null) return 'Isi tanggal dengan format YYYY-MM-DD';
      if (after != null && value.compareTo(after!) <= 0) {
        return 'Pilih tanggal setelah hari ini';
      }
      return null;
    },
  );
}
