import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/kosi.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

Future<void> openTransaction(
  BuildContext context, {
  Entry? draft,
  String initialType = 'expense',
}) async {
  final platform = Theme.of(context).platform;
  final sheet =
      platform == TargetPlatform.android || platform == TargetPlatform.iOS;
  Widget form(BuildContext _) =>
      TransactionForm(draft: draft, initialType: initialType, sheet: sheet);
  if (sheet) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      isDismissible: false,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: form,
    );
  } else {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: form,
    );
  }
}

class TransactionForm extends ConsumerStatefulWidget {
  final Entry? draft;
  final String initialType;
  final bool sheet;
  const TransactionForm({
    super.key,
    this.draft,
    this.initialType = 'expense',
    this.sheet = false,
  });
  @override
  ConsumerState<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends ConsumerState<TransactionForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(),
      fee = TextEditingController(text: '0'),
      note = TextEditingController();
  late String type;
  String? walletId, destinationId, categoryId;
  DateTime at = DateTime.now();
  bool busy = false, preparing = true, _confirming = false;
  String? error;
  @override
  void initState() {
    super.initState();
    type = widget.initialType;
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) prepare();
    });
  }

  Future<void> prepare({bool force = false}) async {
    if (force) setState(() => preparing = true);
    try {
      await ref.read(appProvider.notifier).prepareTransaction(force: force);
      if (!mounted) return;
      if (widget.draft == null && walletId == null) {
        final active = ref
            .read(appProvider)
            .wallets
            .where((wallet) => !wallet.archived);
        walletId =
            active.where((wallet) => wallet.isDefault).firstOrNull?.id ??
            active.firstOrNull?.id;
      }
    } finally {
      if (mounted) setState(() => preparing = false);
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
    if (time != null && mounted) {
      setState(() => at = fromWib(date, time.hour, time.minute));
    }
  }

  Future<void> save() async {
    if (busy || _confirming || !form.currentState!.validate()) return;
    if (at.isAfter(DateTime.now())) {
      setState(() => error = 'Tanggal pencatatan belum terjadi.');
      return;
    }
    final data = ref.read(appProvider);
    final principal = int.parse(amount.text);
    final admin = int.tryParse(fee.text) ?? 0;
    final source = data.wallets
        .where((wallet) => wallet.id == walletId)
        .firstOrNull;
    final destination = data.wallets
        .where((wallet) => wallet.id == destinationId)
        .firstOrNull;
    final impact = type == 'transfer'
        ? '\n${source?.name ?? 'Dompet asal'} −${rupiah(principal + admin)}'
              '\n${destination?.name ?? 'Dompet tujuan'} +${rupiah(principal)}'
              '\nBiaya admin ${rupiah(admin)}'
        : '\n${source?.name ?? 'Dompet'}';
    _confirming = true;
    final accepted = await confirm(
      context,
      widget.draft == null
          ? 'Simpan pencatatan?'
          : 'Konfirmasi pencatatan pengganti',
      '${typeLabels[type]} ${rupiah(principal)}$impact\n${dateLabel(at)}',
      action: 'Simpan',
    );
    _confirming = false;
    if (!mounted || !accepted) return;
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
        message(
          context,
          'Pencatatan tersimpan.',
          motion: KosiMotion.fromType(type),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget typePicker(BuildContext context, {required bool locked}) {
    const options = [
      ('expense', 'Keluar'),
      ('income', 'Masuk'),
      ('transfer', 'Transfer'),
    ];
    void select(String value) => setState(() {
      type = value;
      categoryId = null;
    });
    if (MediaQuery.sizeOf(context).width <= 360 &&
        MediaQuery.textScalerOf(context).scale(14) > 18) {
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (value, label) in options)
            ChoiceChip(
              label: Text(label),
              selected: value == type,
              onSelected: locked
                  ? null
                  : (selected) {
                      if (selected) select(value);
                    },
            ),
        ],
      );
    }
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        for (final (value, label) in options)
          ButtonSegment(value: value, label: Text(label)),
      ],
      selected: {type},
      onSelectionChanged: locked ? null : (selected) => select(selected.first),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    final active = data.wallets.where((w) => !w.archived).toList();
    final cats = data.categories
        .where((c) => !c.archived && c.type == type)
        .toList();
    final colors = context.palette;
    if (!preparing) {
      if (!active.any((w) => w.id == walletId)) walletId = null;
      if (!active.any((w) => w.id == destinationId) ||
          destinationId == walletId) {
        destinationId = null;
      }
      if (!cats.any((c) => c.id == categoryId)) categoryId = null;
    }
    final locked = busy || preparing || data.pending != null;
    final principal = int.tryParse(amount.text) ?? 0,
        admin = int.tryParse(fee.text) ?? 0;
    final source = active.where((w) => w.id == walletId).firstOrNull,
        destination = active.where((w) => w.id == destinationId).firstOrNull;
    return FormFrame(
      title: widget.draft == null ? 'Catat keuangan' : 'Catat ulang',
      busy: busy,
      sheet: widget.sheet,
      actions: [
        if (data.pending != null)
          FilledButton(
            onPressed: busy
                ? null
                : () => perform(context, () async {
                    final pending = ref.read(appProvider).pending;
                    setState(() => busy = true);
                    try {
                      await ref.read(appProvider.notifier).retryPending();
                      if (context.mounted) {
                        Navigator.pop(context);
                        message(
                          context,
                          'Simpanan terkonfirmasi.',
                          motion: KosiMotion.fromPending(pending),
                        );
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
            if (preparing)
              const LinearProgressIndicator(
                semanticsLabel: 'Menyiapkan data pencatatan',
              ),
            if (data.pending != null)
              StatusNotice(
                icon: Icons.schedule,
                tone: colors.pending,
                title: 'Simpanan belum terkonfirmasi',
                detail: 'Coba lagi dengan isian yang sudah tersimpan.',
                illustration: Kosi(
                  key: ValueKey(data.pending!.key),
                  size: 38,
                  motion: KosiMotion.pending,
                ),
              ),
            typePicker(context, locked: locked),
            const SizedBox(height: 20),
            MoneyField(
              controller: amount,
              enabled: !locked,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(walletId),
              initialValue: source?.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: type == 'transfer' ? 'Dompet asal' : 'Dompet',
              ),
              items: active
                  .map(
                    (w) => DropdownMenuItem(
                      value: w.id,
                      child: Text(
                        '${w.name} · ${displayMoney(w.balance, hidden: data.hideBalance)}',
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
                initialValue: destination?.id == source?.id
                    ? null
                    : destination?.id,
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
                  color: colors.transfer.background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pratinjau transfer',
                      style: TextStyle(
                        color: colors.transfer.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total debit: ${rupiah(principal + admin)}'
                      '\nDiterima tujuan: ${rupiah(principal)}'
                      '\nSaldo asal sesudah: ${source == null || !data.walletsFresh ? '—' : displayMoney(source.balance - principal - admin, hidden: data.hideBalance)}'
                      '\nSaldo tujuan sesudah: ${destination == null || !data.walletsFresh ? '—' : displayMoney(destination.balance + principal, hidden: data.hideBalance)}',
                      style: TextStyle(
                        color: colors.transfer.foreground,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                    if (data.walletsFresh &&
                        source != null &&
                        source.balance < principal + admin)
                      Text(
                        'Saldo asal tidak cukup.',
                        style: TextStyle(color: colors.expense.foreground),
                      ),
                  ],
                ),
              ),
            ] else
              DropdownButtonFormField<String>(
                key: ValueKey(categoryId),
                initialValue: cats.any((category) => category.id == categoryId)
                    ? categoryId
                    : null,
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
            if (!preparing && !data.walletsFresh)
              StatusNotice(
                icon: Icons.sync_problem,
                tone: colors.pending,
                title: 'Saldo perlu diperbarui',
                detail: 'Isian tetap tersedia selama form terbuka.',
                action: TextButton(
                  onPressed: busy ? null : () => prepare(force: true),
                  child: const Text('Muat ulang saldo'),
                ),
              ),
            if (!preparing && data.walletsFresh && active.isEmpty)
              const Text('Buat atau aktifkan dompet terlebih dahulu.'),
            if (!preparing && type != 'transfer' && cats.isEmpty)
              StatusNotice(
                icon: Icons.category_outlined,
                tone: colors.transfer,
                title: 'Kategori belum tersedia',
                detail: 'Segarkan data atau kelola kategori dari Profil.',
                action: TextButton(
                  onPressed: busy ? null : () => prepare(force: true),
                  child: const Text('Muat ulang kategori'),
                ),
              ),
            if (error != null && data.pending == null)
              StatusNotice(
                icon: Icons.error_outline,
                tone: colors.expense,
                title: error!,
              ),
          ],
        ),
      ),
    );
  }
}
