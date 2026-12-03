import 'package:material_ui/material_ui.dart';

import '../../core/auth/session.dart';
import 'auth_pages.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.profile,
    required this.session,
    required this.allowEmailChange,
    this.shortcuts = const [],
  });

  final Profile profile;
  final SessionController session;
  final bool allowEmailChange;
  final List<Widget> shortcuts;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.name);
  late final _phone = TextEditingController(text: widget.profile.phone);
  bool _busy = false;
  bool _error = false;
  String? _feedback;

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final phone = _phone.text.trim();
      await widget.session.repository.updateProfile(
        widget.profile.id,
        _name.text.trim(),
        phone.isEmpty ? null : phone,
      );
      await widget.session.review();
      if (mounted) {
        setState(() {
          _error = false;
          _feedback = 'Profil diperbarui.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = true;
          _feedback = formError(error, 'Profil belum tersimpan. Coba lagi.');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.profile.role.label,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (widget.profile.nim case final nim?) Text('NIM $nim'),
          if (widget.profile.email case final email?) Text(email),
          if (widget.profile.groupName case final group?) Text(group),
          const SizedBox(height: 24),
          Form(
            key: _form,
            child: Column(
              children: [
                TextFormField(
                  controller: _name,
                  validator: requiredText,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Nama lengkap'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  maxLength: 20,
                  decoration: const InputDecoration(labelText: 'No. HP'),
                ),
              ],
            ),
          ),
          if (_feedback != null) FeedbackText(_feedback!, error: _error),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Menyimpan…' : 'Simpan profil'),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: _busy ? null : () => _securityDialog(false),
            child: const Text('Ubah kata sandi'),
          ),
          if (widget.allowEmailChange)
            OutlinedButton(
              onPressed: _busy ? null : () => _securityDialog(true),
              child: const Text('Ubah email'),
            ),
          ...widget.shortcuts,
          TextButton(
            onPressed: _busy ? null : widget.session.logout,
            child: const Text('Keluar'),
          ),
        ],
      ),
    ),
  );

  Future<void> _securityDialog(bool email) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _SecurityDialog(repository: widget.session.repository, email: email),
    );
    if (mounted && result != null) {
      setState(() {
        _feedback = result;
        _error = false;
      });
      if (email) await widget.session.review();
    }
  }
}

class _SecurityDialog extends StatefulWidget {
  const _SecurityDialog({required this.repository, required this.email});
  final AuthRepository repository;
  final bool email;

  @override
  State<_SecurityDialog> createState() => _SecurityDialogState();
}

class _SecurityDialogState extends State<_SecurityDialog> {
  final _form = GlobalKey<FormState>();
  final _input = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.email) {
        await widget.repository.requestEmailChange(_input.text.trim());
      } else {
        await widget.repository.updatePassword(_input.text);
      }
      if (mounted) {
        Navigator.pop(
          context,
          widget.email
              ? 'Permintaan dikirim. Ikuti konfirmasi email bila diminta.'
              : 'Kata sandi diperbarui.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = formError(error, 'Perubahan belum tersimpan. Coba lagi.');
          _busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(widget.email ? 'Ubah email' : 'Ubah kata sandi'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.email)
              TextFormField(
                controller: _input,
                keyboardType: TextInputType.emailAddress,
                validator: emailField,
                decoration: const InputDecoration(labelText: 'Email baru'),
              )
            else ...[
              PasswordInput(
                controller: _input,
                label: 'Kata sandi baru',
                validator: passwordField,
                newPassword: true,
              ),
              const SizedBox(height: 12),
              PasswordInput(
                controller: _confirmation,
                label: 'Ulangi kata sandi',
                validator: (value) =>
                    value == _input.text ? null : 'Kata sandi tidak cocok',
                newPassword: true,
              ),
            ],
            if (_error != null) FeedbackText(_error!, error: true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Mengirim…' : 'Simpan'),
        ),
      ],
    ),
  );
}
