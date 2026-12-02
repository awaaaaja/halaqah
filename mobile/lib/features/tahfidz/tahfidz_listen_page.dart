import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';
import 'tahfidz_pairing_code.dart';
import 'tahfidz_qr.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzListenPage extends StatefulWidget {
  const TahfidzListenPage(
    this.repository, {
    super.key,
    this.home = tahfidzHome,
  });
  final TahfidzRepository repository;
  final String home;

  @override
  State<TahfidzListenPage> createState() => _TahfidzListenPageState();
}

class _TahfidzListenPageState extends State<TahfidzListenPage> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  final _manual = TextEditingController();
  String? _qr;
  String? _validation;

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _claim({String? qr}) async {
    final manual = qr == null ? normalizeTahfidzManualCode(_manual.text) : null;
    if (qr == null && manual == null) {
      setState(() => _validation = 'Masukkan kode pairing 8 karakter.');
      return;
    }
    setState(() {
      _validation = null;
      _qr = qr;
    });
    final result = await _controller.send(TahfidzMutation.claim, {
      'p_qr_token': qr,
      'p_manual_code': manual,
    });
    if (!mounted) return;
    if (result != null) {
      final session = TahfidzSession(tahfidzObject(result['session']));
      _manual.clear();
      _qr = null;
      context.pushReplacement('${widget.home}/sesi?id=${session.id}');
    } else if (_controller.error?.code != 'OFFLINE') {
      setState(() => _qr = null);
    }
  }

  Future<void> _scan() async {
    final payload = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const TahfidzScanner()));
    if (mounted && payload != null) await _claim(qr: payload);
  }

  @override
  Widget build(BuildContext context) => TahfidzFrame(
    backLocation: widget.home,
    title: 'Simak teman',
    controller: _controller,
    children: [
      const ListTile(
        leading: Icon(Icons.groups_outlined),
        title: Text('Pairing dengan teman sekelompok'),
        subtitle: Text('Pindai QR Tahfidz atau masukkan kode dari penyetor.'),
      ),
      FilledButton.icon(
        onPressed: _controller.busy ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Pindai QR Tahfidz'),
      ),
      if (_qr != null)
        TextButton(
          onPressed: _controller.busy ? null : () => _claim(qr: _qr),
          child: const Text('Ulangi klaim QR'),
        ),
      TextField(
        controller: _manual,
        maxLength: 8,
        enabled: !_controller.busy,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[a-zA-Z2-9]')),
        ],
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: 'Kode pairing',
          errorText: _validation,
        ),
        onSubmitted: (_) => _claim(),
      ),
      OutlinedButton(
        onPressed: _controller.busy ? null : () => _claim(),
        child: const Text('Klaim kode'),
      ),
    ],
  );

  @override
  void dispose() {
    _qr = null;
    _controller.dispose();
    _manual.dispose();
    super.dispose();
  }
}
