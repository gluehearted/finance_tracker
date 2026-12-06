import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../planning/planning_form.dart';

Future<void> openWalletReserves(BuildContext context, Wallet wallet) =>
    showDialog<void>(
      context: context,
      builder: (_) => _WalletReserves(wallet: wallet),
    );

class _WalletReserves extends ConsumerStatefulWidget {
  const _WalletReserves({required this.wallet});
  final Wallet wallet;

  @override
  ConsumerState<_WalletReserves> createState() => _WalletReservesState();
}

class _WalletReservesState extends ConsumerState<_WalletReserves> {
  List<Json>? _reserves;
  String? _error;
  bool _loading = false, _closing = false;
  Timer? _timer;

  String get _path => '/wallets/${widget.wallet.id}/reserves';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final response = await ref.read(apiProvider).request(_path);
      if (!mounted) return;
      setState(() {
        _reserves = (response['data']['reserves'] as List).cast<Json>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit(String action, [Json? reserve]) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ReserveForm(path: _path, action: action, reserve: reserve),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _close(Json reserve) async {
    if (_closing) return;
    final confirmed = await confirm(
      context,
      'Tutup ${reserve['name']}?',
      'Pos akan dikeluarkan dari daftar aktif.',
      action: 'Tutup pos',
    );
    if (!mounted || !confirmed || _closing) return;
    setState(() => _closing = true);
    try {
      await perform(context, () async {
        await ref
            .read(appProvider.notifier)
            .mutate('$_path/${reserve['id']}/close', {});
        if (mounted) await _load();
      }, success: 'Pos ditutup.');
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    final wallet =
        data.wallets.where((w) => w.id == widget.wallet.id).firstOrNull ??
        widget.wallet;
    final canWrite = data.pending == null && !_closing && !wallet.archived;
    String money(int value) => displayMoney(value, hidden: data.hideBalance);
    return FormFrame(
      title: 'Pos tabungan · ${wallet.name}',
      actions: [
        TextButton(
          onPressed: _loading ? null : _load,
          child: const Text('Muat ulang'),
        ),
        FilledButton.icon(
          onPressed: canWrite && _reserves != null
              ? () => _edit('create')
              : null,
          icon: const Icon(Icons.add),
          label: const Text('Buat pos'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Saldo rekening ${money(wallet.balance)}'),
          Text('Dialokasikan ${money(wallet.reserved ?? 0)}'),
          Text('Uang bebas ${money(wallet.free)}'),
          if (wallet.reserveShortfall)
            StatusNotice(
              icon: Icons.warning_amber_rounded,
              tone: context.palette.expense,
              title: 'Pos kekurangan dana',
              detail:
                  'Alokasi melebihi saldo sebesar ${money(wallet.reserved! - wallet.balance)}.',
            ),
          if (_loading && _reserves == null)
            const LinearProgressIndicator(
              semanticsLabel: 'Memuat pos tabungan',
            ),
          if (_error != null)
            StatusNotice(
              icon: Icons.cloud_off_outlined,
              tone: context.palette.expense,
              title: 'Gagal memuat pos tabungan',
              detail: _error!,
            ),
          if (_reserves?.isEmpty == true)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Belum ada pos tabungan aktif.'),
            ),
          for (final reserve in _reserves ?? const <Json>[])
            Card(
              child: ListTile(
                title: Text(reserve['name'] as String),
                subtitle: Text(
                  [
                    'Dialokasikan ${money(reserve['allocated'] as int)}',
                    if (reserve['target'] case final int target)
                      'Target ${money(target)}',
                  ].join('\n'),
                ),
                trailing: PopupMenuButton<String>(
                  enabled: canWrite,
                  tooltip: 'Kelola pos ${reserve['name']}',
                  onSelected: (action) => action == 'close'
                      ? _close(reserve)
                      : _edit(action, reserve),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Ubah pos')),
                    const PopupMenuItem(
                      value: 'add',
                      child: Text('Tambah alokasi'),
                    ),
                    if ((reserve['allocated'] as int) > 0)
                      const PopupMenuItem(
                        value: 'release',
                        child: Text('Lepas alokasi'),
                      )
                    else
                      const PopupMenuItem(
                        value: 'close',
                        child: Text('Tutup pos'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReserveForm extends StatefulWidget {
  const _ReserveForm({required this.path, required this.action, this.reserve});
  final String path, action;
  final Json? reserve;

  @override
  State<_ReserveForm> createState() => _ReserveFormState();
}

class _ReserveFormState extends State<_ReserveForm> {
  late final _name = TextEditingController(
    text: widget.reserve?['name'] as String?,
  );
  late final _target = TextEditingController(
    text: widget.reserve?['target']?.toString(),
  );
  final _amount = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allocation = widget.action == 'add' || widget.action == 'release';
    final release = widget.action == 'release';
    final base = widget.reserve == null
        ? widget.path
        : '${widget.path}/${widget.reserve!['id']}';
    return PlanningForm(
      title: switch (widget.action) {
        'add' => 'Tambah alokasi',
        'release' => 'Lepas alokasi',
        'edit' => 'Ubah pos',
        _ => 'Buat pos',
      },
      path: allocation ? '$base/allocation' : base,
      payload: () => allocation
          ? {'delta': int.parse(_amount.text) * (release ? -1 : 1)}
          : {'name': _name.text.trim(), 'target': int.tryParse(_target.text)},
      fields: (enabled) => allocation
          ? MoneyField(controller: _amount, enabled: enabled)
          : Column(
              children: [
                TextFormField(
                  controller: _name,
                  enabled: enabled,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Nama pos'),
                  validator: requiredText,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _target,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Target (opsional)',
                    prefixText: 'Rp ',
                  ),
                  validator: (value) => value == null || value.isEmpty
                      ? null
                      : moneyValidation(value),
                ),
              ],
            ),
    );
  }
}
