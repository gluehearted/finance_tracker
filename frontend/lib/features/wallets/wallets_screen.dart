import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'wallet_reserves.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    final active = data.wallets.where((wallet) => !wallet.archived);
    final archived = data.wallets.where((wallet) => wallet.archived);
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
        if (data.ready && active.isEmpty)
          const EmptyState(
            'Belum ada dompet aktif',
            'Tambah atau aktifkan dompet untuk mulai mencatat.',
          ),
        if (active.isNotEmpty) ...[
          const SectionTitle('Aktif'),
          for (final wallet in active)
            walletCard(context, ref, wallet, data.hideBalance),
        ],
        if (archived.isNotEmpty) ...[
          const SectionTitle('Diarsipkan'),
          for (final wallet in archived)
            walletCard(context, ref, wallet, data.hideBalance),
        ],
      ],
    );
  }

  Widget walletCard(
    BuildContext context,
    WidgetRef ref,
    Wallet wallet,
    bool hidden,
  ) {
    final colors = context.palette;
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        leading: ToneIcon(
          icon: walletIcon(wallet.type),
          tone: wallet.archived ? colors.toneFor(wallet.type) : colors.income,
        ),
        title: Text(wallet.name, style: text.titleMedium),
        subtitle: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${walletTypes[wallet.type]}${wallet.isDefault ? ' · Utama' : ''}',
              style: text.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              displayMoney(wallet.balance, hidden: hidden),
              style: text.titleLarge?.copyWith(fontFeatures: tabularFigures),
            ),
            if (!wallet.archived && wallet.reserved != null)
              Text('Uang bebas ${displayMoney(wallet.free, hidden: hidden)}'),
            if (wallet.reserveCount > 0)
              Text('${wallet.reserveCount} pos tabungan aktif'),
            if (wallet.reserveShortfall)
              Text(
                'Pos kekurangan dana',
                style: TextStyle(color: colors.expense.foreground),
              ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          tooltip: 'Kelola ${wallet.name}',
          onSelected: (action) => manage(context, ref, wallet, action),
          itemBuilder: (_) => [
            if (!wallet.archived) ...[
              const PopupMenuItem(value: 'edit', child: Text('Ubah dompet')),
              if (wallet.reserved != null)
                const PopupMenuItem(
                  value: 'reserves',
                  child: Text('Pos tabungan'),
                ),
              if (!wallet.isDefault)
                const PopupMenuItem(
                  value: 'default',
                  child: Text('Jadikan utama'),
                ),
              const PopupMenuItem(
                value: 'opening',
                child: Text('Koreksi saldo awal'),
              ),
              if (!wallet.isDefault && wallet.balance == 0)
                const PopupMenuItem(value: 'archive', child: Text('Arsipkan')),
            ] else
              const PopupMenuItem(
                value: 'restore',
                child: Text('Aktifkan kembali'),
              ),
            if (!wallet.isDefault && wallet.balance == 0)
              const PopupMenuItem(
                value: 'delete',
                child: Text('Hapus permanen'),
              ),
          ],
        ),
      ),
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
    if (action == 'reserves') {
      await openWalletReserves(context, w);
      return;
    }
    if ((action == 'archive' || action == 'delete') && w.reserveCount > 0) {
      final manageReserves = await confirm(
        context,
        '${w.reserveCount} pos tabungan aktif',
        'Lepas alokasi dan tutup pos di ${w.name} terlebih dahulu.',
        action: 'Kelola pos',
      );
      if (manageReserves && context.mounted) {
        await openWalletReserves(context, w);
      }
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
              Text(
                error!,
                style: TextStyle(color: context.palette.expense.foreground),
              ),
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
    if (!mounted) return;
    final hidden = ref.read(appProvider).hideBalance;
    setState(() => busy = true);
    try {
      final result = await ref.read(appProvider.notifier).mutate(
        '/wallets/${widget.wallet.id}/opening-balance',
        {'amount': int.parse(amount.text)},
      );
      if (mounted) {
        final balance = result['data']?['balance'];
        Navigator.pop(context);
        message(
          context,
          balance is int
              ? 'Saldo awal dikoreksi. Saldo saat ini ${displayMoney(balance, hidden: hidden)}.'
              : 'Saldo awal dikoreksi.',
        );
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
    final wallet = data.wallets
        .where((wallet) => wallet.id == widget.wallet.id)
        .firstOrNull;
    final balance = wallet == null
        ? '—'
        : displayMoney(wallet.balance, hidden: data.hideBalance);
    return FormFrame(
      title: 'Koreksi saldo awal',
      busy: busy,
      actions: [
        FilledButton(
          onPressed:
              busy ||
                  data.pending != null ||
                  !data.walletsFresh ||
                  wallet == null
              ? null
              : save,
          child: const Text('Konfirmasi koreksi'),
        ),
      ],
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.wallet.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Saldo saat ini · $balance',
              style: const TextStyle(fontFeatures: tabularFigures),
            ),
            const SizedBox(height: 16),
            MoneyField(
              controller: amount,
              label: 'Saldo awal pengganti',
              zero: true,
              enabled: !busy,
            ),
            const SizedBox(height: 8),
            const Text(
              'Saldo saat ini akan mengikuti selisih saldo awal. Pemasukan periode tetap sama.',
            ),
            if (!data.walletsFresh)
              TextButton(
                onPressed: () =>
                    ref.read(appProvider.notifier).refresh(force: true),
                child: const Text('Muat ulang saldo'),
              ),
            if (error != null)
              StatusNotice(
                icon: Icons.error_outline,
                tone: context.palette.expense,
                title: error!,
              ),
          ],
        ),
      ),
    );
  }
}
