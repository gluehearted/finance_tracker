import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Dompet saya',
          action: FilledButton.icon(
            onPressed: () => openWallet(context),
            icon: const Icon(Icons.add),
            label: const Text('Tambah'),
          ),
        ),
        const Text('Satu tempat untuk setiap saldo yang kamu pantau.'),
        const SizedBox(height: 16),
        if (data.wallets.isEmpty)
          const EmptyState(
            'Belum ada dompet',
            'Tambahkan dompet pertama untuk mulai mencatat.',
          ),
        ...data.wallets.map(
          (w) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: w.archived
                            ? Colors.grey.shade200
                            : const Color(0xFFEEDFD6),
                        child: Icon(
                          w.type == 'bank'
                              ? Icons.account_balance_outlined
                              : w.type == 'cash'
                              ? Icons.payments_outlined
                              : Icons.account_balance_wallet_outlined,
                          color: ink,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              w.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${walletTypes[w.type]}${w.isDefault ? ' · Utama' : ''}${w.archived ? ' · Diarsipkan' : ''}',
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Kelola ${w.name}',
                        onSelected: (action) => manage(context, ref, w, action),
                        itemBuilder: (_) => [
                          if (!w.archived) ...[
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Ubah dompet'),
                            ),
                            if (!w.isDefault)
                              const PopupMenuItem(
                                value: 'default',
                                child: Text('Jadikan utama'),
                              ),
                            const PopupMenuItem(
                              value: 'opening',
                              child: Text('Koreksi saldo awal'),
                            ),
                            if (!w.isDefault)
                              const PopupMenuItem(
                                value: 'archive',
                                child: Text('Arsipkan'),
                              ),
                          ] else
                            const PopupMenuItem(
                              value: 'restore',
                              child: Text('Aktifkan kembali'),
                            ),
                          if (!w.isDefault)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Hapus permanen'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    data.hideBalance ? 'Rp ••••••' : rupiah(w.balance),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> manage(
    BuildContext context,
    WidgetRef ref,
    Wallet w,
    String action,
  ) async {
    final controller = ref.read(appProvider.notifier);
    if (action == 'edit') {
      await openWallet(context, wallet: w);
      return;
    }
    if (action == 'opening') {
      await showDialog(
        context: context,
        builder: (_) => OpeningBalanceForm(wallet: w),
      );
      return;
    }
    if (action == 'delete' &&
        !await confirm(
          context,
          'Hapus ${w.name}?',
          'Hanya dompet non-utama bersaldo nol dan tanpa histori yang dapat dihapus. Tindakan ini permanen.',
          action: 'Hapus permanen',
        )) {
      return;
    }
    if (!context.mounted) return;
    if (action == 'archive' &&
        !await confirm(
          context,
          'Arsipkan ${w.name}?',
          'Saldo harus nol. Histori tetap tersedia.',
          action: 'Arsipkan',
        )) {
      return;
    }
    if (!context.mounted) return;
    await perform(
      context,
      () => controller.metadata(
        '/wallets/${w.id}${action == 'archive'
            ? '/archive'
            : action == 'restore'
            ? '/restore'
            : ''}',
        method: action == 'delete'
            ? 'DELETE'
            : action == 'default'
            ? 'PATCH'
            : 'POST',
        data: action == 'default' ? {'is_default': true} : {},
      ),
      success: 'Dompet diperbarui.',
    );
  }
}

Future<void> openWallet(BuildContext context, {Wallet? wallet}) => showDialog(
  context: context,
  barrierDismissible: false,
  builder: (_) => WalletForm(wallet: wallet),
);

class WalletForm extends ConsumerStatefulWidget {
  final Wallet? wallet;
  const WalletForm({super.key, this.wallet});
  @override
  ConsumerState<WalletForm> createState() => _WalletFormState();
}

class _WalletFormState extends ConsumerState<WalletForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      balance = TextEditingController(text: '0');
  String type = 'cash';
  bool primary = false, busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final w = widget.wallet;
    if (w != null) {
      name.text = w.name;
      type = w.type;
      primary = w.isDefault;
    }
  }

  @override
  void dispose() {
    name.dispose();
    balance.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final controller = ref.read(appProvider.notifier);
      if (widget.wallet == null) {
        await controller.mutate('/wallets', {
          'name': name.text.trim(),
          'wallet_type': type,
          'opening_balance': int.parse(balance.text),
          'currency': 'IDR',
          'is_default': primary,
        });
      } else {
        await controller.metadata(
          '/wallets/${widget.wallet!.id}',
          method: 'PATCH',
          data: {
            'name': name.text.trim(),
            'wallet_type': type,
            if (primary) 'is_default': true,
          },
        );
      }
      if (mounted) {
        Navigator.pop(context);
        message(context, 'Dompet tersimpan.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(appProvider).pending != null;
    return FormFrame(
      title: widget.wallet == null ? 'Tambah dompet' : 'Ubah dompet',
      busy: busy,
      actions: [
        FilledButton(
          onPressed: busy || pending || !ref.watch(appProvider).online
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
            TextFormField(
              controller: name,
              enabled: !busy,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Nama dompet'),
              validator: requiredText,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(type),
              initialValue: type,
              decoration: const InputDecoration(labelText: 'Tipe dompet'),
              items: walletTypes.entries
                  .map(
                    (t) => DropdownMenuItem(value: t.key, child: Text(t.value)),
                  )
                  .toList(),
              onChanged: busy ? null : (v) => setState(() => type = v!),
            ),
            if (widget.wallet == null) ...[
              const SizedBox(height: 16),
              MoneyField(
                controller: balance,
                label: 'Saldo awal (opsional)',
                zero: true,
                enabled: !busy,
              ),
              const Text('Saldo awal tidak dihitung sebagai pemasukan.'),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Jadikan dompet utama'),
              subtitle: const Text('Terpilih otomatis saat mencatat.'),
              value: primary,
              onChanged: busy || widget.wallet?.isDefault == true
                  ? null
                  : (v) => setState(() => primary = v),
            ),
            if (!ref.watch(appProvider).online)
              const Text(
                'Tidak dapat terhubung. Isian tetap ada; tunggu sinkronisasi atau periksa koneksi.',
              ),
            if (pending)
              const Text(
                'Selesaikan simpanan belum terkonfirmasi di layar utama.',
              ),
            if (error != null)
              Text(error!, style: const TextStyle(color: terracotta)),
          ],
        ),
      ),
    );
  }
}

class OpeningBalanceForm extends ConsumerStatefulWidget {
  final Wallet wallet;
  const OpeningBalanceForm({super.key, required this.wallet});
  @override
  ConsumerState<OpeningBalanceForm> createState() => _OpeningBalanceFormState();
}

class _OpeningBalanceFormState extends ConsumerState<OpeningBalanceForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (!await confirm(
      context,
      'Koreksi saldo awal ${widget.wallet.name}?',
      'Ganti nominal saldo awal menjadi ${rupiah(int.parse(amount.text))}. Sistem membalik saldo awal lama dan membukukan pengganti secara atomik. Pemasukan periode tetap sama.',
      action: 'Koreksi saldo awal',
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      await ref.read(appProvider.notifier).mutate(
        '/wallets/${widget.wallet.id}/opening-balance',
        {'amount': int.parse(amount.text)},
      );
      if (mounted) {
        Navigator.pop(context);
        message(context, 'Saldo awal dikoreksi.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Koreksi saldo awal',
    busy: busy,
    actions: [
      FilledButton(
        onPressed:
            busy ||
                ref.watch(appProvider).pending != null ||
                !ref.watch(appProvider).online
            ? null
            : save,
        child: const Text('Konfirmasi koreksi'),
      ),
    ],
    child: Form(
      key: form,
      child: Column(
        children: [
          Text(widget.wallet.name),
          const SizedBox(height: 16),
          MoneyField(
            controller: amount,
            label: 'Saldo awal pengganti',
            zero: true,
            enabled: !busy,
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: terracotta)),
        ],
      ),
    ),
  );
}
