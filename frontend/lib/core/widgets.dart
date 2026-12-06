import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'kosi.dart';
import 'models.dart';
import 'state.dart';
import 'theme.dart';

String displayMoney(int amount, {required bool hidden}) =>
    hidden ? 'Rp ••••••' : rupiah(amount);

IconData walletIcon(String type) => switch (type) {
  'cash' => Icons.payments_outlined,
  'bank' => Icons.account_balance_outlined,
  'e_wallet' => Icons.phone_android_outlined,
  'investment' => Icons.trending_up,
  _ => Icons.account_balance_wallet_outlined,
};

void message(BuildContext context, String text, {KosiMotion? motion}) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: motion == null
          ? Text(text)
          : Row(
              children: [
                Kosi(size: 48, motion: motion),
                const SizedBox(width: 10),
                Expanded(child: Text(text)),
              ],
            ),
      showCloseIcon: motion != null,
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String action = 'Konfirmasi',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
Future<void> perform(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (context.mounted && success != null) message(context, success);
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

String? requiredText(String? s) =>
    (s ?? '').trim().isEmpty ? 'Isi kolom ini' : null;
String? moneyValidation(String? s, {bool zero = false}) {
  final n = int.tryParse(s ?? '');
  return n == null || n < (zero ? 0 : 1) || n > 1000000000000000
      ? 'Isi rupiah bulat ${zero ? 'mulai 0' : 'lebih dari 0'} (maks. 10¹⁵)'
      : null;
}

class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool zero, enabled;
  final ValueChanged<String>? onChanged;
  const MoneyField({
    super.key,
    required this.controller,
    this.label = 'Nominal',
    this.zero = false,
    this.enabled = true,
    this.onChanged,
  });
  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(
      labelText: label,
      prefixText: 'Rp ',
      helperText: 'Rupiah bulat',
    ),
    validator: (v) => moneyValidation(v, zero: zero),
    onChanged: onChanged,
  );
}

class FormFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  final bool busy, sheet;
  const FormFrame({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
    this.busy = false,
    this.sheet = false,
  });
  @override
  Widget build(BuildContext context) {
    final contents = Padding(
      padding: EdgeInsets.all(sheet ? 16 : 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              IconButton(
                tooltip: 'Tutup',
                onPressed: busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Flexible(child: SingleChildScrollView(child: child)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ],
      ),
    );
    return PopScope(
      canPop: !busy,
      child: sheet
          ? Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(top: false, child: contents),
            )
          : Dialog(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: contents,
              ),
            ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? action;
  const SectionTitle(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext context) {
    final heading = Text(title, style: Theme.of(context).textTheme.titleLarge);
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: action == null
          ? heading
          : SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [heading, action!],
              ),
            ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final String title, body;
  const EmptyState(this.title, this.body, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
    child: Column(
      children: [
        Icon(Icons.inbox_outlined, size: 36, color: context.palette.muted),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center),
      ],
    ),
  );
}

class ToneIcon extends StatelessWidget {
  final IconData icon;
  final Tone tone;
  const ToneIcon({super.key, required this.icon, required this.tone});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 40,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: tone.foreground, size: 22),
    ),
  );
}

class FetchNotice extends StatelessWidget {
  const FetchNotice({
    super.key,
    required this.status,
    required this.hasData,
    required this.subject,
    required this.retry,
  });

  final FetchStatus status;
  final bool hasData;
  final String subject;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    if (status.loading && !hasData) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(semanticsLabel: 'Memuat $subject'),
      );
    }
    if (status.error != null) {
      return StatusNotice(
        icon: Icons.cloud_off_outlined,
        tone: context.palette.expense,
        title: 'Gagal memuat $subject',
        detail: [
          status.error!,
          if (status.syncedAt case final time?)
            'Data terakhir disinkronkan ${dateLabel(time)}',
        ].join('\n'),
        action: TextButton(onPressed: retry, child: const Text('Coba lagi')),
      );
    }
    return const SizedBox.shrink();
  }
}

class StatusNotice extends StatelessWidget {
  final IconData icon;
  final Tone tone;
  final String title;
  final String? detail;
  final Widget? action;
  final Widget? illustration;
  const StatusNotice({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    this.detail,
    this.action,
    this.illustration,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          illustration ?? Icon(icon, size: 22, color: tone.foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: tone.foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (detail != null)
                  Text(detail!, style: TextStyle(color: tone.foreground)),
                if (action != null)
                  TextButtonTheme(
                    data: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: tone.foreground,
                      ),
                    ),
                    child: action!,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class EntryTile extends StatelessWidget {
  final Entry entry;
  final VoidCallback onTap;
  final bool hidden;
  const EntryTile(
    this.entry, {
    super.key,
    required this.onTap,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) {
    final tone = context.palette.toneFor(entry.type);
    final icon = switch (entry.type) {
      'income' => Icons.south_west,
      'expense' => Icons.north_east,
      'transfer' => Icons.swap_horiz,
      'reversal' => Icons.undo,
      _ => Icons.account_balance_wallet_outlined,
    };
    final sign = switch (entry.type) {
      'income' => '+',
      'expense' => '−',
      _ => '',
    };
    final amount = Text(
      '${hidden ? '' : sign}${displayMoney(entry.amount, hidden: hidden)}',
      style: TextStyle(
        color: tone.foreground,
        fontWeight: FontWeight.w700,
        fontFeatures: tabularFigures,
        decoration: entry.status == 'reversed'
            ? TextDecoration.lineThrough
            : null,
      ),
    );
    final type = typeLabels[entry.type] ?? entry.type;
    final detail = Text(
      '$type · ${entry.statusLabel} · ${dateLabel(entry.at)}'
      '${entry.type == 'transfer' && entry.fee > 0 ? '\nAdmin ${displayMoney(entry.fee, hidden: hidden)}' : ''}',
      style: Theme.of(context).textTheme.bodySmall,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        return ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          leading: ToneIcon(icon: icon, tone: tone),
          title: Text(
            entry.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          subtitle: stacked
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [amount, detail],
                )
              : detail,
          trailing: stacked
              ? null
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * .40,
                  ),
                  child: amount,
                ),
        );
      },
    );
  }
}
