import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/session.dart';

String formError(Object error, String fallback) {
  if (error is SessionIssue) return error.message;
  if (error is AuthException) {
    return switch (error.code) {
      'invalid_credentials' => 'NIM, email, atau kata sandi tidak cocok.',
      'email_not_confirmed' => 'Konfirmasi email Anda sebelum masuk.',
      'user_already_exists' || 'email_exists' => 'Email sudah terdaftar.',
      'weak_password' => 'Gunakan kata sandi yang lebih kuat.',
      'over_request_rate_limit' || 'over_email_send_rate_limit' =>
        'Terlalu banyak percobaan. Coba lagi nanti.',
      'reauthentication_needed' => 'Masuk ulang sebelum mengubah kata sandi.',
      _ => fallback,
    };
  }
  if (error is PostgrestException && error.code == '23505') {
    return 'Identitas ini sudah terdaftar.';
  }
  return fallback;
}

String? requiredText(String? value) =>
    value == null || value.trim().isEmpty ? 'Wajib diisi' : null;

String? emailField(String? value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
    ? null
    : 'Masukkan alamat email yang valid';

String? passwordField(String? value) =>
    (value?.length ?? 0) < 6 ? 'Minimal 6 karakter' : null;

class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: children,
          ),
        ),
      ),
    ),
  );
}

class PasswordInput extends StatefulWidget {
  const PasswordInput({
    super.key,
    required this.controller,
    required this.label,
    required this.validator,
    this.newPassword = false,
  });
  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;
  final bool newPassword;

  @override
  State<PasswordInput> createState() => _PasswordInputState();
}

class _PasswordInputState extends State<PasswordInput> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    validator: widget.validator,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.newPassword ? AutofillHints.newPassword : AutofillHints.password,
    ],
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Tampilkan kata sandi' : 'Sembunyikan kata sandi',
        icon: Icon(
          _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.session,
    required this.allowSignup,
  });
  final SessionController session;
  final bool allowSignup;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.login(_identifier.text, _password.text);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = formError(
            error,
            'Gagal masuk. Periksa data dan koneksi, lalu coba lagi.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Halaqah',
    children: [
      Icon(
        Icons.groups_outlined,
        size: 48,
        color: Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(height: 16),
      Text('Masuk', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 24),
      AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            children: [
              TextFormField(
                controller: _identifier,
                validator: requiredText,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(labelText: 'NIM atau email'),
              ),
              const SizedBox(height: 16),
              PasswordInput(
                controller: _password,
                label: 'Kata sandi',
                validator: requiredText,
              ),
            ],
          ),
        ),
      ),
      if (_error != null) FeedbackText(_error!, error: true),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: Text(_busy ? 'Memeriksa…' : 'Masuk'),
      ),
      if (widget.allowSignup)
        TextButton(
          onPressed: _busy ? null : () => context.push('/register'),
          child: const Text('Daftar'),
        ),
    ],
  );
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, required this.session});
  final SessionController session;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{
    for (final label in [
      'Nama lengkap',
      'NIM',
      'Program studi',
      'Kelas',
      'Angkatan',
      'No. HP',
      'Email',
      'Kata sandi',
      'Ulangi kata sandi',
    ])
      label: TextEditingController(),
  };
  bool _busy = false;
  bool _confirmation = false;
  String? _error;

  String _value(String label) => _fields[label]!.text.trim();

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final phone = _value('No. HP');
      final signedIn = await widget.session.repository.register((
        name: _value('Nama lengkap'),
        nim: _value('NIM'),
        program: _value('Program studi'),
        classroom: _value('Kelas'),
        cohort: _value('Angkatan'),
        phone: phone.isEmpty ? null : phone,
        email: _value('Email'),
        password: _fields['Kata sandi']!.text,
      ));
      if (signedIn) {
        await widget.session.review();
      } else if (mounted) {
        setState(() => _confirmation = true);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = formError(
            error,
            'Pendaftaran belum berhasil. Periksa data dan koneksi.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Daftar',
    children: [
      if (_confirmation) ...[
        const FeedbackText(
          'Periksa email untuk konfirmasi akun. Setelah itu, masuk untuk melihat status pendaftaran.',
        ),
        FilledButton(
          onPressed: () => context.go('/login'),
          child: const Text('Kembali ke login'),
        ),
      ] else ...[
        Form(
          key: _form,
          child: Column(
            children: [
              for (final label in _fields.keys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: label.toLowerCase().contains('kata sandi')
                      ? PasswordInput(
                          controller: _fields[label]!,
                          label: label,
                          newPassword: true,
                          validator: label == 'Kata sandi'
                              ? passwordField
                              : (value) => value == _fields['Kata sandi']!.text
                                    ? null
                                    : 'Kata sandi tidak cocok',
                        )
                      : TextFormField(
                          controller: _fields[label],
                          decoration: InputDecoration(labelText: label),
                          keyboardType: switch (label) {
                            'Email' => TextInputType.emailAddress,
                            'No. HP' => TextInputType.phone,
                            _ => TextInputType.text,
                          },
                          validator: switch (label) {
                            'Email' => emailField,
                            'No. HP' => null,
                            _ => requiredText,
                          },
                        ),
                ),
            ],
          ),
        ),
        if (_error != null) FeedbackText(_error!, error: true),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Mendaftar…' : 'Daftar'),
        ),
        TextButton(
          onPressed: _busy ? null : () => context.go('/login'),
          child: const Text('Kembali ke login'),
        ),
      ],
    ],
  );
}

class FeedbackText extends StatelessWidget {
  const FeedbackText(this.text, {super.key, this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(
          color: error ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    ),
  );
}

class SessionPage extends StatelessWidget {
  const SessionPage({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final (title, message) = switch (session.phase) {
        SessionPhase.pending => (
          'Akun sedang ditinjau',
          'Super Admin akan meninjau akun Anda.',
        ),
        SessionPhase.inactive => (
          'Akun nonaktif',
          'Hubungi Super Admin untuk bantuan.',
        ),
        _ => ('Periksa sesi', session.message ?? 'Sesi belum tersedia.'),
      };
      return FormPage(
        title: 'Halaqah',
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          FeedbackText(message),
          if (session.phase != SessionPhase.inactive)
            FilledButton(
              onPressed: session.review,
              child: const Text('Periksa status'),
            ),
          TextButton(
            onPressed: session.returnToLogin,
            child: const Text('Kembali ke login'),
          ),
        ],
      );
    },
  );
}
