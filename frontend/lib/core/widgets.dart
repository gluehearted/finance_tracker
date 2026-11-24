import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models.dart';

const terracotta = Color(0xFFAF5B45);
const ink = Color(0xFF332C29);
const sage = Color(0xFF4F7764);
void message(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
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
      helperText: 'Rupiah bulat, tanpa titik atau koma',
    ),
    validator: (v) => moneyValidation(v, zero: zero),
    onChanged: onChanged,
  );
}

class FormFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  final bool busy;
  const FormFrame({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.all(24),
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
              const SizedBox(height: 20),
              Flexible(child: SingleChildScrollView(child: child)),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? action;
  const SectionTitle(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (action != null) action!,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  final String title, body;
  const EmptyState(this.title, this.body, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
    child: Column(
      children: [
        const Icon(Icons.pets_outlined, size: 42, color: terracotta),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center),
      ],
    ),
  );
}

class EntryTile extends StatelessWidget {
  final Entry entry;
  final VoidCallback onTap;
  const EntryTile(this.entry, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final income = entry.type == 'income';
    final color = income
        ? sage
        : entry.type == 'expense'
        ? terracotta
        : ink;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .10),
        child: Icon(
          income
              ? Icons.south_west
              : entry.type == 'transfer'
              ? Icons.swap_horiz
              : entry.type == 'reversal'
              ? Icons.undo
              : Icons.north_east,
          color: color,
        ),
      ),
      title: Text(entry.title),
      subtitle: Text(
        '${entry.statusLabel} · ${dateLabel(entry.at)}${entry.type == 'transfer' ? '\nAdmin ${rupiah(entry.fee)}' : ''}',
      ),
      isThreeLine: entry.type == 'transfer',
      trailing: Text(
        '${income ? '+' : ''}${rupiah(entry.amount)}',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          decoration: entry.status == 'reversed'
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
    );
  }
}
