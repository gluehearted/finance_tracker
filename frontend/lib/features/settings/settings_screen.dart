import 'dart:io';
import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

Future<void> openSettings(BuildContext context) =>
    showDialog(context: context, builder: (_) => const SettingsScreen());

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool busy = false;
  Future<void> export() async {
    final now = wib(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: DateTime(now.year, now.month, now.day),
      ),
    );
    if (range == null || !mounted) return;
    setState(() => busy = true);
    Directory? temporary;
    try {
      final filename =
          'kucingkeuangan_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.csv';
      temporary = await Directory.systemTemp.createTemp(
        'kucingkeuangan-export-',
      );
      final download = File('${temporary.path}/$filename');
      if (!mounted) return;
      final ResponseBody response = await ref
          .read(apiProvider)
          .request(
            '/users/me/export',
            method: 'POST',
            data: {
              'format': 'csv',
              'start_date': fromWib(range.start, 0, 0).toIso8601String(),
              'end_date': fromWib(
                range.end.add(const Duration(days: 1)),
                0,
                0,
              ).toIso8601String(),
            },
            responseType: ResponseType.stream,
          );
      final sink = download.openWrite();
      try {
        await sink.addStream(response.stream);
      } finally {
        await sink.close();
      }
      if (!mounted) return;
      final file = XFile(download.path, mimeType: 'text/csv', name: filename);
      if (Platform.isAndroid) {
        await SharePlus.instance.share(
          ShareParams(
            files: [file],
            fileNameOverrides: [filename],
            subject: 'Histori KucingKeuangan',
          ),
        );
      } else {
        final location = await getSaveLocation(
          suggestedName: filename,
          acceptedTypeGroups: [
            const XTypeGroup(
              label: 'CSV',
              extensions: ['csv'],
              uniformTypeIdentifiers: ['public.comma-separated-values-text'],
            ),
          ],
        );
        if (location == null) return;
        await file.saveTo(location.path);
      }
      if (mounted) message(context, 'Ekspor histori selesai.');
    } catch (e) {
      if (mounted) message(context, e.toString());
    } finally {
      try {
        await temporary?.delete(recursive: true);
      } on FileSystemException {
        // The system still owns the temporary directory if removal fails.
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> rename() async {
    var value = (ref.read(appProvider).profile?['name'] as String?) ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nama panggilan'),
        content: TextFormField(
          initialValue: value,
          onChanged: (name) => value = name,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Nama'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (name == null || name.length < 2 || !mounted) return;
    await perform(
      context,
      () => ref.read(appProvider.notifier).renameProfile(name),
      success: 'Profil diperbarui.',
    );
  }

  Future<void> logout() async {
    final pending = ref.read(appProvider).pending != null;
    if (!await confirm(
      context,
      'Keluar dari perangkat ini?',
      pending
          ? 'Ada simpanan belum terkonfirmasi. Periksa riwayat setelah login kembali sebelum mencatat ulang. Draf lokal akan dibersihkan.'
          : 'Sesi perangkat lain tetap aktif.',
      action: 'Keluar',
    )) {
      return;
    }
    if (!mounted) return;
    await perform(context, () async {
      await ref.read(appProvider.notifier).logout();
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    return FormFrame(
      title: 'Profil & pengaturan',
      busy: busy,
      actions: const [],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            data.profile?['name'] ?? '',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(data.profile?['email'] ?? ''),
          const SizedBox(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: const Text('Ubah nama panggilan'),
            onTap: rename,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Samarkan saldo'),
            subtitle: const Text('Berlaku di perangkat ini.'),
            value: data.hideBalance,
            onChanged: (_) => ref.read(appProvider.notifier).toggleHidden(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.category_outlined),
            title: const Text('Kelola kategori'),
            onTap: () async {
              await ref.read(appProvider.notifier).loadCategories();
              if (!context.mounted) return;
              await showDialog<void>(
                context: context,
                builder: (_) => const CategoriesScreen(),
              );
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.file_download_outlined),
            title: Text(busy ? 'Menyiapkan CSV…' : 'Ekspor histori CSV'),
            subtitle: const Text('Pilih rentang tanggal WIB.'),
            onTap: busy ? null : export,
            trailing: busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: 'Menyiapkan CSV',
                    ),
                  )
                : null,
          ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              data.error == null
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_off_outlined,
            ),
            title: Text(
              data.error != null
                  ? 'Data mungkin belum terbaru'
                  : data.syncedAt == null
                  ? 'Menunggu pembaruan data'
                  : 'Data tersinkron',
            ),
            subtitle: Text(
              data.syncedAt == null
                  ? 'Belum disinkronkan'
                  : 'Sinkronisasi terakhir ${dateLabel(data.syncedAt!)}',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: logout,
            icon: const Icon(Icons.logout),
            label: const Text('Keluar dari perangkat ini'),
          ),
        ],
      ),
    );
  }
}

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appProvider);
    return FormFrame(
      title: 'Kategori',
      actions: [
        FilledButton.icon(
          onPressed: () => categoryForm(context, ref),
          icon: const Icon(Icons.add),
          label: const Text('Tambah kategori'),
        ),
      ],
      child: Column(
        children: data.categories
            .map(
              (c) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.name),
                subtitle: Text(
                  '${typeLabels[c.type]}${c.archived ? ' · Diarsipkan' : ''}${c.system ? ' · Dikelola sistem' : ''}',
                ),
                trailing: c.system || c.archived
                    ? null
                    : PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'edit') {
                            await categoryForm(context, ref, category: c);
                          } else {
                            if (!await confirm(
                              context,
                              'Arsipkan ${c.name}?',
                              'Histori tetap menyimpan kategori ini.',
                              action: 'Arsipkan',
                            )) {
                              return;
                            }
                            if (context.mounted) {
                              await perform(
                                context,
                                () => ref
                                    .read(appProvider.notifier)
                                    .metadata('/categories/${c.id}/archive'),
                                success: 'Kategori diarsipkan.',
                              );
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Ubah nama'),
                          ),
                          const PopupMenuItem(
                            value: 'archive',
                            child: Text('Arsipkan'),
                          ),
                        ],
                      ),
              ),
            )
            .toList(),
      ),
    );
  }
}

Future<void> categoryForm(
  BuildContext context,
  WidgetRef ref, {
  Category? category,
}) async {
  await showDialog(
    context: context,
    builder: (_) => CategoryForm(category: category),
  );
}

class CategoryForm extends ConsumerStatefulWidget {
  final Category? category;
  const CategoryForm({super.key, this.category});
  @override
  ConsumerState<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<CategoryForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  String type = 'expense';
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    name.text = widget.category?.name ?? '';
    type = widget.category?.type ?? 'expense';
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final category = widget.category;
      await ref
          .read(appProvider.notifier)
          .metadata(
            category == null ? '/categories' : '/categories/${category.id}',
            method: category == null ? 'POST' : 'PATCH',
            data: {
              'name': name.text.trim(),
              if (category == null) 'type': type,
            },
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: widget.category == null ? 'Tambah kategori' : 'Ubah kategori',
    busy: busy,
    actions: [
      FilledButton(onPressed: busy ? null : save, child: const Text('Simpan')),
    ],
    child: Form(
      key: form,
      child: Column(
        children: [
          TextFormField(
            controller: name,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Nama kategori'),
            validator: requiredText,
          ),
          if (widget.category == null)
            DropdownButtonFormField<String>(
              key: ValueKey(type),
              initialValue: type,
              decoration: const InputDecoration(labelText: 'Jenis'),
              items: const [
                DropdownMenuItem(value: 'expense', child: Text('Pengeluaran')),
                DropdownMenuItem(value: 'income', child: Text('Pemasukan')),
              ],
              onChanged: busy ? null : (v) => setState(() => type = v!),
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
