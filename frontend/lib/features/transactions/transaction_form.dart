import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

Future<void> openTransaction(BuildContext context, {Entry? draft}) async {
  final provider = ProviderScope.containerOf(context, listen: false);
  final account = provider.read(appProvider).profile?['id'];
  await provider.read(appProvider.notifier).prepareTransaction();
  if (!context.mounted ||
      account == null ||
      account != provider.read(appProvider).profile?['id']) {
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TransactionForm(draft: draft),
  );
}

class TransactionForm extends ConsumerStatefulWidget {
  final Entry? draft;
  const TransactionForm({super.key, this.draft});
  @override
  ConsumerState<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends ConsumerState<TransactionForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(),
      fee = TextEditingController(text: '0'),
      note = TextEditingController();
  String type = 'expense';
  String? walletId, destinationId, categoryId;
  DateTime at = DateTime.now();
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final data = ref.read(appProvider);
    final active = data.wallets.where((w) => !w.archived).toList();
    if (active.isNotEmpty) {
      walletId = active
          .firstWhere((w) => w.isDefault, orElse: () => active.first)
          .id;
    }
    final draft = widget.draft;
    if (draft != null) {
      type = draft.type;
      amount.text = draft.amount.toString();
      fee.text = draft.fee.toString();
      note.text = draft.description;
      at = draft.at;
      walletId = draft.sourceId ?? draft.destinationId;
      destinationId = draft.type == 'transfer' ? draft.destinationId : null;
      categoryId = draft.categoryId;
    }
  }

  @override
  void dispose() {
    amount.dispose();
    fee.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> pickDate() async {
    final current = wib(at), now = wib(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (time != null) {
      setState(() => at = fromWib(date, time.hour, time.minute));
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (at.isAfter(DateTime.now())) {
      setState(() => error = 'Tanggal pencatatan belum terjadi.');
      return;
    }
    if (!await confirm(
      context,
      widget.draft == null
          ? 'Simpan pencatatan?'
          : 'Konfirmasi pencatatan pengganti',
      '${typeLabels[type]} ${rupiah(int.parse(amount.text))}${type == 'transfer' ? '\nBiaya admin ${rupiah(int.parse(fee.text))}' : ''}\n${dateLabel(at)}',
      action: 'Simpan',
    )) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    // Freeze the timestamp and complete payload before persisting the attempt.
    final payload = <String, dynamic>{
      'amount': int.parse(amount.text),
      'description': note.text.trim(),
      'transaction_at': at.toUtc().toIso8601String(),
      if (type == 'transfer') ...{
        'source_wallet_id': walletId,
        'destination_wallet_id': destinationId,
        'admin_fee': int.parse(fee.text),
      } else ...{
        'type': type,
        'wallet_id': walletId,
        'category_id': categoryId,
      },
    };
    try {
      await ref
          .read(appProvider.notifier)
          .mutate(
            type == 'transfer' ? '/transactions/transfer' : '/transactions',
            payload,
          );
      if (mounted) {
        Navigator.pop(context);
        message(context, 'Pencatatan tersimpan.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    final active = data.wallets.where((w) => !w.archived).toList();
    final cats = data.categories
        .where((c) => !c.archived && c.type == type)
        .toList();
    if (!active.any((w) => w.id == walletId)) walletId = null;
    if (!active.any((w) => w.id == destinationId) ||
        destinationId == walletId) {
      destinationId = null;
    }
    if (!cats.any((c) => c.id == categoryId)) categoryId = null;
    final locked = busy || data.pending != null;
    final principal = int.tryParse(amount.text) ?? 0,
        admin = int.tryParse(fee.text) ?? 0;
    final source = active.where((w) => w.id == walletId).firstOrNull,
        destination = active.where((w) => w.id == destinationId).firstOrNull;
    return FormFrame(
      title: widget.draft == null ? 'Catat keuangan' : 'Catat ulang',
      busy: busy,
      actions: [
        if (data.pending != null)
          FilledButton(
            onPressed: busy
                ? null
                : () => perform(context, () async {
                    setState(() => busy = true);
                    try {
                      await ref.read(appProvider.notifier).retryPending();
                      if (context.mounted) {
                        Navigator.pop(context);
                        message(context, 'Pencatatan terkonfirmasi.');
                      }
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  }),
            child: const Text('Coba lagi'),
          ),
        FilledButton(
          onPressed: locked || active.isEmpty || !data.walletsFresh
              ? null
              : save,
          child: Text(busy ? 'Menyimpan…' : 'Simpan'),
        ),
      ],
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Keluar')),
                ButtonSegment(value: 'income', label: Text('Masuk')),
                ButtonSegment(value: 'transfer', label: Text('Transfer')),
              ],
              selected: {type},
              onSelectionChanged: locked
                  ? null
                  : (v) => setState(() {
                      type = v.first;
                      categoryId = null;
                    }),
            ),
            const SizedBox(height: 20),
            MoneyField(
              controller: amount,
              enabled: !locked,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(walletId),
              initialValue: walletId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: type == 'transfer' ? 'Dompet asal' : 'Dompet',
              ),
              items: active
                  .map(
                    (w) => DropdownMenuItem(
                      value: w.id,
                      child: Text(
                        '${w.name} · ${rupiah(w.balance)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: locked ? null : (v) => setState(() => walletId = v),
              validator: (v) => v == null ? 'Pilih dompet aktif' : null,
            ),
            const SizedBox(height: 16),
            if (type == 'transfer') ...[
              DropdownButtonFormField<String>(
                key: ValueKey(destinationId),
                initialValue: destinationId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Dompet tujuan'),
                items: active
                    .where((w) => w.id != walletId)
                    .map(
                      (w) => DropdownMenuItem(value: w.id, child: Text(w.name)),
                    )
                    .toList(),
                onChanged: locked
                    ? null
                    : (v) => setState(() => destinationId = v),
                validator: (v) =>
                    v == null ? 'Pilih dompet tujuan yang berbeda' : null,
              ),
              const SizedBox(height: 16),
              MoneyField(
                controller: fee,
                label: 'Biaya admin',
                zero: true,
                enabled: !locked,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: terracotta.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pratinjau transfer',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total debit: ${rupiah(principal + admin)}\nDiterima tujuan: ${rupiah(principal)}\nSaldo asal sesudah: ${rupiah((source?.balance ?? 0) - principal - admin)}\nSaldo tujuan sesudah: ${rupiah((destination?.balance ?? 0) + principal)}',
                    ),
                    if (source != null && source.balance < principal + admin)
                      const Text(
                        'Saldo asal tidak cukup.',
                        style: TextStyle(color: terracotta),
                      ),
                  ],
                ),
              ),
            ] else
              DropdownButtonFormField<String>(
                key: ValueKey(categoryId),
                initialValue: categoryId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: cats
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: locked
                    ? null
                    : (v) => setState(() => categoryId = v),
                validator: (v) => v == null ? 'Pilih kategori' : null,
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: locked ? null : pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(dateLabel(at)),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: note,
              enabled: !locked,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
              ),
            ),
            if (!data.walletsFresh) ...[
              const Text(
                'Tidak dapat terhubung. Isian tetap ada selama form terbuka.',
              ),
              TextButton(
                onPressed: () => ref
                    .read(appProvider.notifier)
                    .prepareTransaction(force: true),
                child: const Text('Periksa koneksi'),
              ),
            ],
            if (active.isEmpty)
              const Text('Buat atau aktifkan dompet terlebih dahulu.'),
            if (data.pending != null)
              const Text(
                'Simpanan belum terkonfirmasi. Isian percobaan pertama tersimpan aman; Coba lagi menggunakan key dan isian yang sama.',
                style: TextStyle(color: terracotta),
              ),
            if (error != null)
              Text(error!, style: const TextStyle(color: terracotta)),
          ],
        ),
      ),
    );
  }
}
