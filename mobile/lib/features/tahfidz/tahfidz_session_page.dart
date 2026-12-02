import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tahfidz_capabilities.dart';
import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';
import 'tahfidz_qr.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzSessionPage extends StatefulWidget {
  const TahfidzSessionPage(
    this.repository,
    this.capabilities,
    this.id, {
    super.key,
    this.listenerOnly = false,
  });
  final TahfidzRepository repository;
  final TahfidzCapabilities capabilities;
  final String id;
  final bool listenerOnly;

  @override
  State<TahfidzSessionPage> createState() => _TahfidzSessionPageState();
}

class _TahfidzSessionPageState extends State<TahfidzSessionPage> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  late final AppLifecycleListener _lifecycle;
  final _comment = TextEditingController();
  final _scores = [for (var i = 0; i < 3; i++) TextEditingController()];
  final _outcomes = <int, String>{};
  Timer? _timer;
  TahfidzSession? _session;
  TahfidzJson? _issued;
  String? _notice;
  bool _foreground = true;
  bool _polling = false;
  bool _refreshFailed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        if (_foreground) {
          _startPolling();
          unawaited(_poll());
        } else {
          _timer?.cancel();
          if (mounted) setState(() => _issued = null);
        }
      },
    );
    unawaited(_load());
    _startPolling();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _startPolling() {
    _timer?.cancel();
    if (_session?.terminal == true) return;
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_poll()),
    );
  }

  void _update(TahfidzSession next) {
    if (widget.listenerOnly && next.reciter) {
      _timer?.cancel();
      setState(() {
        _session = null;
        _notice = 'Sesi penyetor tidak tersedia untuk Murabbi.';
      });
      return;
    }
    final previous = _session;
    if (previous != null && next.revision < previous.revision) return;
    setState(() {
      _session = next;
      if (!next.unpaired) _issued = null;
      if (previous?.status != next.status &&
          next.status == 'disputed' &&
          !next.reciter) {
        _outcomes.clear();
        final review = next.review;
        if (review != null) {
          for (final item in review.list('outcomes').map(tahfidzObject)) {
            _outcomes[item.integer('ayah_no', min: 1)] = item.choice(
              'result',
              _outcomeLabels.keys.toSet(),
            );
          }
          _comment.text = review.optionalText('comment') ?? '';
          if (review['scores'] case final Map<String, Object?> scores) {
            for (final (index, key) in ['tajwid', 'fluency', 'mad'].indexed) {
              _scores[index].text = scores.integer(key, max: 100).toString();
            }
          }
        }
      }
    });
    if (next.terminal) _timer?.cancel();
  }

  Future<void> _load() async {
    final next = await _controller.perform(
      () => widget.repository.session(widget.id),
    );
    if (next != null && mounted) {
      _refreshFailed = false;
      _update(next);
    }
  }

  Future<void> _poll() async {
    if (_polling ||
        !_foreground ||
        _controller.busy ||
        !mounted ||
        _session?.terminal == true) {
      return;
    }
    _polling = true;
    final revision = _session?.revision;
    try {
      final next = await widget.repository.session(widget.id);
      if (mounted &&
          _foreground &&
          !_controller.busy &&
          _session?.revision == revision) {
        _refreshFailed = false;
        _update(next);
      }
    } on Object {
      if (mounted && !_refreshFailed) setState(() => _refreshFailed = true);
    } finally {
      _polling = false;
    }
  }

  Future<void> _send(
    TahfidzMutation operation, [
    TahfidzJson extra = const {},
  ]) async {
    final session = _session!;
    setState(() => _notice = null);
    final data = await _controller.send(operation, {
      'p_session_id': widget.id,
      'p_expected_revision': session.revision,
      ...extra,
    });
    if (!mounted) return;
    if (data == null) {
      if (_controller.error?.code == 'STALE_REVISION') {
        setState(() => _notice = 'Sesi berubah. Periksa status terbaru.');
        await _load();
      }
      return;
    }
    if (operation == TahfidzMutation.issue) {
      _update(TahfidzSession(tahfidzObject(data['session'])));
      if (!mounted) return;
      setState(() {
        _issued = data['ok'] == true && _foreground ? data : null;
        if (data['ok'] != true) {
          _notice = 'QR sebelumnya tidak dapat dipulihkan. Buat QR baru.';
        }
      });
    } else {
      _update(TahfidzSession(data));
    }
  }

  Future<void> _cancel() async {
    if (await confirmTahfidz(
          context,
          'Batalkan sesi?',
          'Sesi akan berakhir tanpa bukti hafalan.',
          'Batalkan sesi',
        ) &&
        mounted) {
      await _send(TahfidzMutation.cancel);
    }
  }

  static const _outcomeLabels = {
    'passed': 'Lulus',
    'retry': 'Ulangi',
    'not_tested': 'Tidak diuji',
  };
  int? _score(TextEditingController field) {
    final score = int.tryParse(field.text);
    return score != null && score >= 0 && score <= 100 ? score : null;
  }

  Future<void> _submit() async {
    final session = _session!;
    if (session.verses.isEmpty ||
        session.verses.any((verse) => !_outcomes.containsKey(verse.ayah))) {
      setState(() => _notice = 'Tandai semua ayat sebelum mengirim hasil.');
      return;
    }
    final scores = [for (final field in _scores) _score(field)];
    if (session.exam && scores.contains(null)) {
      setState(
        () => _notice = 'Isi tiga nilai ujian dengan angka 0 sampai 100.',
      );
      return;
    }
    if (!await confirmTahfidz(
          context,
          'Kirim hasil penyimakan?',
          'Penyetor akan memeriksa hasil ini.',
          'Kirim hasil',
        ) ||
        !mounted) {
      return;
    }
    await _send(TahfidzMutation.submit, {
      'p_outcomes': [
        for (final verse in session.verses)
          verse.outcome(_outcomes[verse.ayah]!),
      ],
      'p_comment': _comment.text.trim().isEmpty ? null : _comment.text.trim(),
      'p_scores': session.exam
          ? {'tajwid': scores[0], 'fluency': scores[1], 'mad': scores[2]}
          : null,
    });
  }

  Future<void> _resolve(bool accept) async {
    final review = _session!.review!;
    String? reason;
    if (accept) {
      if (!await confirmTahfidz(
        context,
        'Terima hasil?',
        'Hasil ini akan menjadi bukti hafalan.',
        'Terima hasil',
      )) {
        return;
      }
    } else {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => const _DisputeDialog(),
      );
      if (reason == null) return;
    }
    if (!mounted) return;
    await _send(TahfidzMutation.resolve, {
      'p_assessment_id': review.id('assessment_id'),
      'p_decision': accept ? 'accept' : 'dispute',
      'p_reason': reason,
    });
  }

  List<Widget> _qrPanel(bool busy) {
    final issued = _issued;
    final expires = issued?.time('token_expires_at');
    final live =
        issued != null && expires != null && expires.isAfter(DateTime.now());
    return [
      if (live) ...[
        TahfidzQr(issued.text('qr_payload')),
        const SizedBox(height: 12),
        Center(
          child: SelectableText(
            issued.text('manual_code'),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        Center(
          child: Text(
            'Berlaku sampai ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(expires.toLocal()))}',
          ),
        ),
      ] else
        const Text('Tampilkan kode untuk teman sekelompok yang akan menyimak.'),
      FilledButton.icon(
        onPressed: busy ? null : () => _send(TahfidzMutation.issue),
        icon: const Icon(Icons.qr_code),
        label: Text(live ? 'Perbarui QR' : 'Buat QR pairing'),
      ),
    ];
  }

  List<Widget> _reviewForm(TahfidzSession session, bool busy) => [
    if (session.review?['resolution'] case final Map<String, Object?> resolution
        when session.status == 'disputed')
      ListTile(
        title: const Text('Permintaan koreksi'),
        subtitle: Text(
          resolution.optionalText('reason') ?? 'Periksa kembali hasil.',
        ),
      ),
    for (final verse in session.verses)
      DropdownButtonFormField<String>(
        key: ValueKey((session.status, verse.ayah)),
        initialValue: _outcomes[verse.ayah],
        decoration: InputDecoration(labelText: verse.label),
        items: [
          for (final (value, label) in _outcomeLabels.entries.map(
            (entry) => (entry.key, entry.value),
          ))
            DropdownMenuItem(value: value, child: Text(label)),
        ],
        onChanged: busy
            ? null
            : (value) {
                if (value != null) {
                  setState(() => _outcomes[verse.ayah] = value);
                }
              },
      ),
    if (session.exam)
      for (final (index, label) in ['Tajwid', 'Kefasihan', 'Mad'].indexed)
        TextField(
          controller: _scores[index],
          enabled: !busy,
          keyboardType: TextInputType.number,
          maxLength: 3,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: '$label (0–100)'),
        ),
    TextField(
      controller: _comment,
      enabled: !busy,
      maxLength: 2000,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
    ),
    FilledButton(
      onPressed: busy || (session.exam && !widget.capabilities.canExam)
          ? null
          : _submit,
      child: Text(
        session.status == 'disputed' ? 'Kirim koreksi' : 'Kirim hasil',
      ),
    ),
  ];

  List<Widget> _reviewSummary(TahfidzJson review) => [
    Text(
      '${review.integer('passed_count')} lulus · ${review.integer('retry_count')} ulangi · ${review.integer('not_tested_count')} tidak diuji',
    ),
    if (review['final_score'] case final num score)
      Text(
        'Nilai $score · Cakupan ${review['coverage_pct']}% · ${review['exam_passed'] == true ? 'Lulus' : 'Belum lulus'}',
      ),
    if (review.optionalText('comment') case final comment?) Text(comment),
    for (final row in review.list('outcomes').map(tahfidzObject))
      ListTile(
        title: Text(TahfidzVerse.fromJson(row).label),
        trailing: Text(_outcomeLabels[row['result']] ?? ''),
      ),
  ];

  List<Widget> _body(TahfidzSession session) {
    final busy = _controller.busy;
    final allow = widget.capabilities.canPair;
    final canReview =
        allow &&
        !session.reciter &&
        const {'in_progress', 'disputed'}.contains(session.status);
    return [
      Card(
        child: ListTile(
          leading: const Icon(Icons.people_outline),
          title: Text(tahfidzStatus(session.status)),
          subtitle: Text(
            '${session.reciter ? 'Penyetor' : 'Penyimak'} · ${session.exam ? 'Ujian' : 'Penyimakan'}'
            '${session.peer == null ? '' : '\nPasangan: ${session.peer}'}',
          ),
        ),
      ),
      if (session.verses.isNotEmpty)
        Text('${session.verses.first.label}–${session.verses.last.ayah}'),
      if (_refreshFailed)
        const ListTile(
          title: Text(
            'Status terakhir tersimpan di layar. Tarik untuk memuat ulang.',
          ),
        ),
      if (_notice case final notice?) ListTile(title: Text(notice)),
      if (session.unpaired && session.reciter && allow) ..._qrPanel(busy),
      if (session.status == 'paired') ...[
        ListTile(
          title: Text(
            'Penyetor ${session.reciterConfirmed ? 'sudah' : 'belum'} mengonfirmasi',
          ),
        ),
        ListTile(
          title: Text(
            'Penyimak ${session.listenerConfirmed ? 'sudah' : 'belum'} mengonfirmasi',
          ),
        ),
        if (allow &&
            !(session.reciter
                ? session.reciterConfirmed
                : session.listenerConfirmed))
          FilledButton(
            onPressed: busy ? null : () => _send(TahfidzMutation.confirm),
            child: const Text('Konfirmasi pasangan'),
          ),
        if (allow && session.reciterConfirmed && session.listenerConfirmed)
          FilledButton(
            onPressed: busy ? null : () => _send(TahfidzMutation.start),
            child: const Text('Mulai sesi'),
          ),
      ],
      if (canReview)
        ..._reviewForm(session, busy)
      else if (session.review case final review?)
        ..._reviewSummary(review),
      if (session.reciter &&
          session.status == 'reviewed' &&
          session.review != null &&
          allow) ...[
        FilledButton(
          onPressed: busy ? null : () => _resolve(true),
          child: const Text('Terima hasil'),
        ),
        OutlinedButton(
          onPressed: busy ? null : () => _resolve(false),
          child: const Text('Minta koreksi'),
        ),
      ],
      if (session.terminal)
        Text(
          session.evidence
              ? 'Bukti hafalan sah'
              : 'Sesi ini tidak dihitung sebagai bukti.',
        ),
      if (allow &&
          const {
            'draft',
            'waiting_peer',
            'paired',
            'in_progress',
            'disputed',
          }.contains(session.status))
        TextButton(
          onPressed: busy ? null : _cancel,
          child: const Text('Batalkan sesi'),
        ),
      OutlinedButton.icon(
        onPressed: busy ? null : _load,
        icon: const Icon(Icons.refresh),
        label: const Text('Muat ulang status'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => TahfidzFrame(
    backLocation: widget.listenerOnly ? '/mentor/hafalan' : tahfidzHome,
    title: 'Sesi Tahfidz',
    controller: _controller,
    refresh: _load,
    emptyLoading: _session == null,
    children: _session == null
        ? [if (_notice case final notice?) Text(notice)]
        : _body(_session!),
  );

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _issued = null;
    _controller.dispose();
    _comment.dispose();
    for (final field in _scores) {
      field.dispose();
    }
    super.dispose();
  }
}

class _DisputeDialog extends StatefulWidget {
  const _DisputeDialog();

  @override
  State<_DisputeDialog> createState() => _DisputeDialogState();
}

class _DisputeDialogState extends State<_DisputeDialog> {
  final _reason = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Minta koreksi'),
    content: TextField(
      controller: _reason,
      maxLines: 3,
      maxLength: 2000,
      decoration: const InputDecoration(labelText: 'Alasan koreksi'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Kembali'),
      ),
      FilledButton(
        onPressed: _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Kirim permintaan'),
      ),
    ],
  );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }
}
