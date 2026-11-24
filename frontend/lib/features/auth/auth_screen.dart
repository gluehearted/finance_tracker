import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      invite = TextEditingController();
  bool register = false, busy = false, obscured = true;
  String? error;
  @override
  void dispose() {
    for (final c in [email, password, name, invite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        await ref
            .read(apiProvider)
            .request(
              '/auth/register',
              method: 'POST',
              auth: false,
              data: {
                'name': name.text.trim(),
                'email': email.text.trim(),
                'password': password.text,
                'invitation_code': invite.text,
              },
            );
      }
      await ref.read(appProvider.notifier).login(email.text, password.text);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.pets, size: 64, color: terracotta),
                      const SizedBox(height: 24),
                      Text(
                        'KucingKeuangan',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Sedikit dicatat, lebih tenang setiap hari.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 36),
                      Text(
                        register
                            ? 'Buat akun pribadi'
                            : 'Selamat datang kembali',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 20),
                      if (register) ...[
                        TextFormField(
                          controller: name,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            labelText: 'Nama panggilan',
                          ),
                          validator: (v) => (v ?? '').trim().length < 2
                              ? 'Minimal 2 karakter'
                              : null,
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: email,
                        enabled: !busy,
                        autofillHints: const [AutofillHints.username],
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email alias',
                        ),
                        validator: (v) =>
                            RegExp(
                              r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                            ).hasMatch(v ?? '')
                            ? null
                            : 'Isi email yang valid',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: password,
                        enabled: !busy,
                        autofillHints: const [AutofillHints.password],
                        obscureText: obscured,
                        onFieldSubmitted: (_) => busy ? null : submit(),
                        decoration: InputDecoration(
                          labelText: 'Kata sandi',
                          suffixIcon: IconButton(
                            tooltip: obscured
                                ? 'Tampilkan kata sandi'
                                : 'Samarkan kata sandi',
                            onPressed: () =>
                                setState(() => obscured = !obscured),
                            icon: Icon(
                              obscured
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: requiredText,
                      ),
                      if (register) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: invite,
                          enabled: !busy,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Kode undangan',
                          ),
                          validator: requiredText,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Kata sandi 8–72 byte, dengan huruf besar, kecil, dan angka. Simpan di password manager.',
                        ),
                      ],
                      if (error != null || data.error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          error ?? data.error!,
                          style: const TextStyle(color: terracotta),
                        ),
                      ],
                      if (ref.read(apiProvider).hasSession)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => ref.read(appProvider.notifier).restore(),
                          child: const Text('Coba validasi sesi lagi'),
                        ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(
                          busy
                              ? 'Memproses…'
                              : register
                              ? 'Daftar dan masuk'
                              : 'Masuk',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                register = !register;
                                error = null;
                              }),
                        child: Text(
                          register
                              ? 'Sudah punya akun? Masuk'
                              : 'Punya undangan? Daftar',
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Akun pribadi memakai email alias. Pemulihan kata sandi dilakukan oleh pemilik server.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
