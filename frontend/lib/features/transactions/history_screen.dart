import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'transaction_form.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider),
        controller = ref.read(appProvider.notifier);
    final filter = controller.filter;
    void update({
      String? wallet,
      String? category,
      String? type,
      bool setWallet = false,
      bool setCategory = false,
      bool setType = false,
    }) {
      controller.setFilters(
        history: HistoryFilter(
          walletId: setWallet ? wallet : filter.walletId,
          categoryId: setCategory ? category : filter.categoryId,
          type: setType ? type : filter.type,
          start: filter.start,
          end: filter.end,
        ),
      );
    }

    String? date;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Riwayat pencatatan'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: const PageStorageKey('history-filters'),
            leading: const Icon(Icons.tune),
            title: const Text('Filter riwayat'),
            subtitle: Text(
              [
                if (filter.type != null)
                  typeLabels[filter.type] ?? filter.type!,
                if (filter.walletId != null)
                  data.wallets
                          .where((wallet) => wallet.id == filter.walletId)
                          .firstOrNull
                          ?.name ??
                      'Dompet terpilih',
                if (filter.categoryId != null)
                  data.categories
                          .where((category) => category.id == filter.categoryId)
                          .firstOrNull
                          ?.name ??
                      'Kategori terpilih',
                if (filter.start != null) 'Rentang tanggal',
                if (filter.type == null &&
                    filter.walletId == null &&
                    filter.categoryId == null &&
                    filter.start == null)
                  'Semua pencatatan',
              ].join(' · '),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            expandedAlignment: Alignment.centerLeft,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(filter.type),
                      initialValue: filter.type,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Jenis'),
                      items: [
                        const DropdownMenuItem(child: Text('Semua jenis')),
                        ...typeLabels.entries.map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => update(type: v, setType: true),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(filter.walletId),
                      initialValue:
                          data.wallets.any(
                            (wallet) => wallet.id == filter.walletId,
                          )
                          ? filter.walletId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Dompet'),
                      items: [
                        const DropdownMenuItem(child: Text('Semua dompet')),
                        ...data.wallets.map(
                          (w) => DropdownMenuItem(
                            value: w.id,
                            child: Text(
                              w.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => update(wallet: v, setWallet: true),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(filter.categoryId),
                      initialValue:
                          data.categories.any(
                            (category) => category.id == filter.categoryId,
                          )
                          ? filter.categoryId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Kategori'),
                      items: [
                        const DropdownMenuItem(child: Text('Semua kategori')),
                        ...data.categories.map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} · ${typeLabels[c.type]}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => update(category: v, setCategory: true),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final now = wib(DateTime.now());
                      final dates = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(now.year, now.month, now.day),
                      );
                      if (dates != null && context.mounted) {
                        controller.setFilters(
                          history: HistoryFilter(
                            walletId: filter.walletId,
                            categoryId: filter.categoryId,
                            type: filter.type,
                            start: fromWib(dates.start, 0, 0),
                            end: fromWib(
                              dates.end.add(const Duration(days: 1)),
                              0,
                              0,
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      filter.start == null
                          ? 'Semua tanggal'
                          : '${dayLabel(filter.start!)} – ${dayLabel(filter.end!.subtract(const Duration(seconds: 1)))}',
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        controller.setFilters(history: const HistoryFilter()),
                    child: const Text('Reset filter'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (data.ready && data.history.isEmpty)
          const EmptyState(
            'Belum ada pencatatan',
            'Coba ubah filter atau catat transaksi pertama.',
          ),
        ...data.history.expand((entry) {
          final label = dayLabel(entry.at);
          final heading = label != date;
          date = label;
          return [
            if (heading)
              Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 8),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            EntryTile(
              entry,
              hidden: data.hideBalance,
              onTap: () => openDetail(context, entry.id),
            ),
          ];
        }),
        const SizedBox(height: 16),
        if (data.ready && (data.history.isNotEmpty || filter.page > 1))
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              IconButton(
                tooltip: 'Halaman sebelumnya',
                onPressed: !data.loading && filter.page > 1
                    ? () => controller.moveHistory(next: false)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                data.cursorHistory
                    ? 'Halaman ${filter.page}'
                    : 'Halaman ${filter.page} / ${data.totalPages}',
              ),
              IconButton(
                tooltip: 'Halaman berikutnya',
                onPressed:
                    !data.loading &&
                        (data.cursorHistory
                            ? data.hasMoreHistory
                            : filter.page < data.totalPages)
                    ? () => controller.moveHistory(next: true)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}

Future<void> openDetail(BuildContext context, String id) => showDialog(
  context: context,
  builder: (_) => TransactionDetail(id: id),
);

class TransactionDetail extends ConsumerStatefulWidget {
  final String id;
  final Entry? localEntry;
  const TransactionDetail({super.key, required this.id, this.localEntry});
  @override
  ConsumerState<TransactionDetail> createState() => _TransactionDetailState();
}

class _TransactionDetailState extends ConsumerState<TransactionDetail> {
  Entry? entry;
  String? error, reversedBy;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    entry = widget.localEntry;
    if (entry == null) load();
  }

  Future<void> load() async {
    try {
      final j =
          (await ref
                  .read(apiProvider)
                  .request('/transactions/${widget.id}'))['data']
              as Json;
      if (mounted) {
        setState(() {
          entry = Entry.fromJson(j);
          reversedBy = j['reversed_by_transaction_id'];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> reverse() async {
    final e = entry!;
    final hidden = ref.read(appProvider).hideBalance;
    String money(int amount) => displayMoney(amount, hidden: hidden);
    final debit = e.type == 'income' || e.type == 'opening_balance'
        ? e.amount
        : e.type == 'transfer'
        ? e.amount
        : 0;
    final impact = e.type == 'transfer'
        ? '${e.destinationName} −${money(e.amount)}\n${e.sourceName} +${money(e.amount + e.fee)}'
        : e.type == 'expense'
        ? '${e.sourceName} +${money(e.amount)}'
        : '${e.destinationName} −${money(debit)}';
    if (!await confirm(
      context,
      'Batalkan pencatatan?',
      '$impact\n\nHistori asal tetap tersimpan dengan status Dibatalkan. Pembatalan hanya dapat dilakukan sekali.',
      action: 'Batalkan pencatatan',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final response = await ref.read(appProvider.notifier).mutate(
        '/transactions/${e.id}/reverse',
        {'reason': 'Dibatalkan oleh pengguna'},
      );
      if (!mounted) return;
      final reversal = response['data']?['reversal_transaction_id'];
      if (reversal is String) setState(() => reversedBy = reversal);
      message(context, 'Pencatatan dibatalkan.');
      await load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    final e = entry, pending = data.pending;
    final reversed = e?.status == 'reversed' || reversedBy != null;
    String money(int amount) => displayMoney(amount, hidden: data.hideBalance);
    return FormFrame(
      title: 'Detail pencatatan',
      busy: busy,
      actions: [
        if (widget.localEntry == null &&
            e != null &&
            e.type != 'reversal' &&
            !reversed)
          OutlinedButton(
            onPressed: busy || pending != null ? null : reverse,
            child: const Text('Batalkan pencatatan'),
          ),
        if (e != null &&
            reversed &&
            ['income', 'expense', 'transfer'].contains(e.type))
          FilledButton(
            onPressed: () => openTransaction(context, draft: e),
            child: const Text('Catat ulang'),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (e == null && error == null)
            const Center(child: CircularProgressIndicator()),
          if (e != null) ...[
            Text(
              money(e.amount),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Text(
              '${typeLabels[e.type]} · ${reversed ? 'Dibatalkan' : e.statusLabel}\n${dateLabel(e.at)}',
            ),
            if (e.sourceName.isNotEmpty) Text('Dompet asal: ${e.sourceName}'),
            if (e.destinationName.isNotEmpty)
              Text('Dompet tujuan: ${e.destinationName}'),
            if (e.categoryName.isNotEmpty) Text('Kategori: ${e.categoryName}'),
            if (e.type == 'transfer')
              Text(
                'Biaya admin: ${money(e.fee)}\nTotal debit: ${money(e.amount + e.fee)}',
              ),
            if (e.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(e.description),
              ),
            const SizedBox(height: 12),
            SelectableText(
              'ID: ${e.id}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (e.reversalOf != null)
              TextButton(
                onPressed: () => openDetail(context, e.reversalOf!),
                child: const Text('Lihat pencatatan asal'),
              ),
            if (reversedBy != null)
              TextButton(
                onPressed: () => openDetail(context, reversedBy!),
                child: const Text('Lihat pencatatan pembatalan'),
              ),
          ],
          if (error != null) ...[
            Text(
              error!,
              style: TextStyle(color: context.palette.expense.foreground),
            ),
            TextButton(onPressed: load, child: const Text('Muat ulang')),
          ],
        ],
      ),
    );
  }
}
