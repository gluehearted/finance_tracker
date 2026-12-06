import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class PlanningForm extends ConsumerStatefulWidget {
  const PlanningForm({
    super.key,
    required this.title,
    required this.path,
    required this.payload,
    required this.fields,
    this.action = 'Simpan',
  });

  final String title, path, action;
  final Json Function() payload;
  final Widget Function(bool enabled) fields;

  @override
  ConsumerState<PlanningForm> createState() => _PlanningFormState();
}

class _PlanningFormState extends ConsumerState<PlanningForm> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(appProvider.notifier)
          .mutate(widget.path, widget.payload());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    return FormFrame(
      title: widget.title,
      busy: _busy,
      actions: [
        FilledButton(
          onPressed: _busy || data.pending != null ? null : _submit,
          child: Text(_busy ? 'Menyimpan…' : widget.action),
        ),
      ],
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.fields(!_busy),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: context.palette.expense.foreground),
                ),
              ),
            if (data.pending != null)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Selesaikan simpanan belum terkonfirmasi di layar utama.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
