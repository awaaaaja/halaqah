import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'attendance.dart';
import 'meeting_controller.dart';

class MeetingPage extends StatefulWidget {
  const MeetingPage({
    super.key,
    required this.repository,
    required this.groupId,
    required this.scanMode,
    this.openHistory,
  });
  final AttendanceRepository repository;
  final String? groupId;
  final bool scanMode;
  final VoidCallback? openHistory;

  @override
  State<MeetingPage> createState() => _MeetingPageState();
}

class _MeetingPageState extends State<MeetingPage> {
  MeetingController? _session;
  MobileScannerController? _camera;
  late final AppLifecycleListener _lifecycle;
  var _foreground = true;
  var _cameraRequested = false;
  var _cameraSyncScheduled = false;
  String? _cameraMeetingId;
  final _scanClock = Stopwatch()..start();
  String? _lastToken;
  int _repeatAfter = 0;
  Future<void> _cameraWork = Future.value();
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    final groupId = widget.groupId;
    if (groupId != null) {
      _session = MeetingController(widget.repository, groupId)
        ..addListener(_update);
      if (widget.scanMode) {
        _camera = MobileScannerController(
          autoStart: false,
          formats: [BarcodeFormat.qrCode],
        );
      }
      unawaited(_session!.reload());
    }
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive &&
            _camera?.value.hasCameraPermission == false) {
          return;
        }
        _foreground = state == AppLifecycleState.resumed;
        if (_foreground) {
          _scheduleCamera();
        } else {
          _syncCamera();
        }
        if (_foreground && _session?.busy == false) {
          unawaited(_session?.reload());
        }
      },
    );
  }

  void _update() {
    if (!mounted) return;
    setState(() {
      if (_session?.meeting?.open != true ||
          _session?.meeting?.id != _cameraMeetingId) {
        _cameraRequested = false;
        _lastToken = null;
      }
    });
    _scheduleCamera();
  }

  void _scheduleCamera() {
    if (_camera == null || _cameraSyncScheduled) return;
    _cameraSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cameraSyncScheduled = false;
      _syncCamera();
    });
  }

  void _syncCamera() {
    final camera = _camera;
    if (camera == null || !mounted) return;
    _cameraWork = _cameraWork.then((_) async {
      if (!mounted) return;
      final shouldRun =
          _foreground && _cameraRequested && _session?.scannerVisible == true;
      try {
        if (shouldRun && !camera.value.isRunning) {
          await camera.start();
        } else if (!shouldRun && camera.value.isRunning) {
          await camera.stop();
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _cameraRequested = false;
            _cameraError = 'Kamera belum dapat digunakan. Periksa izin kamera, lalu coba lagi.';
          });
        }
      }
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (!_foreground || !_cameraRequested || _session?.canScan != true) return;
    final token = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .whereType<String>()
        .where((value) => value.isNotEmpty && value.length <= 128)
        .firstOrNull;
    if (token == null) return;
    final now = _scanClock.elapsedMilliseconds;
    if (token == _lastToken && now < _repeatAfter) return;
    _lastToken = token;
    _repeatAfter = now + 1200;
    unawaited(_session!.scan(token));
  }

  Future<void> _cameraAction(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() => _cameraError = 'Kontrol kamera tidak tersedia.');
      }
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _session?.dispose();
    final camera = _camera;
    if (camera != null) unawaited(_cameraWork.whenComplete(camera.dispose));
    super.dispose();
  }

  Future<void> _open() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _OpenMeetingDialog(),
    );
    if (mounted && title != null) await _session!.open(title.trim());
  }

  Future<void> _confirm(
    String title,
    String detail,
    Future<void> Function() execute,
  ) async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          if (widget.openHistory case final openHistory?)
            IconButton(
              tooltip: 'Riwayat Sesi',
              onPressed: openHistory,
              icon: const Icon(Icons.history),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Konfirmasi'),
          ),
        ],
      ),
    );
    if (allowed == true && mounted) await execute();
  }

  Future<void> _save(AttendanceStatus status) async {
    if (await _session!.save(status) && mounted) {
      _repeatAfter = _scanClock.elapsedMilliseconds + 1200;
      await HapticFeedback.lightImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.scanMode ? 'Scan Absen' : 'Sesi Liqa'),
        actions: [
          if (session != null)
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: session.busy ? null : session.reload,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: session == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Belum ada kelompok. Hubungi Super Admin.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : session.loading
            ? const Center(
                child: CircularProgressIndicator(semanticsLabel: 'Memuat sesi'),
              )
            : _meetingList(session),
      ),
    );
  }

  Widget _meetingList(MeetingController session) {
    final header = _content(session);
    final entries = session.entries;
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: header.length + entries.length,
      itemBuilder: (_, index) => index < header.length
          ? header[index]
          : CheckInTile(entry: entries[index - header.length]),
    );
  }

  List<Widget> _content(MeetingController session) {
    final meeting = session.meeting;
    final active = meeting?.open == true;
    final safeToWrite = widget.repository.writesEnabled;
    final candidate = session.participant;
    final busy = session.busy;
    final counts = <AttendanceStatus, int>{};
    for (final entry in session.entries) {
      if (entry.status case final status?) {
        counts.update(status, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return [
      Text(
        active
            ? 'Sesi aktif'
            : meeting == null
            ? 'Tidak ada sesi aktif'
            : 'Sesi berakhir',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      if (meeting != null) ...[
        Text(meeting.title.isEmpty ? 'Liqa' : meeting.title),
        Text(meeting.groupName ?? meeting.date),
      ],
      if (!safeToWrite)
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.lock_outline),
          title: Text('Perubahan absensi belum diaktifkan di lingkungan ini.'),
        ),
      if (session.notice case final notice?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Semantics(liveRegion: true, child: Text(notice)),
        ),
      if (busy)
        const LinearProgressIndicator(semanticsLabel: 'Memproses absensi'),
      if (active && widget.scanMode && safeToWrite)
        if (candidate != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    candidate.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (candidate.nim case final nim?) Text(nim),
                  if (session.existing case final existing?)
                    Text(
                      'Sudah tercatat · ${existing.status?.label ?? 'Status tidak tersedia'}',
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final status in AttendanceStatus.values)
                        if (status == AttendanceStatus.hadir)
                          FilledButton(
                            onPressed: busy ? null : () => _save(status),
                            child: Text(status.label),
                          )
                        else
                          OutlinedButton(
                            onPressed: busy ? null : () => _save(status),
                            child: Text(status.label),
                          ),
                    ],
                  ),
                  if (session.existing != null)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _confirm(
                              'Hapus kehadiran?',
                              'Catatan peserta pada sesi ini akan dihapus.',
                              () async {
                                if (await session.remove() && mounted) {
                                  await HapticFeedback.lightImpact();
                                }
                              },
                            ),
                      child: const Text('Hapus catatan'),
                    ),
                  TextButton(
                    onPressed: busy ? null : session.discard,
                    child: const Text('Kembali ke scan'),
                  ),
                ],
              ),
            ),
          ),
        ] else
          ..._scanner(),
      if (active && !widget.scanMode && safeToWrite)
        FilledButton.icon(
          onPressed: busy ? null : () => context.replace('/mentor/scan'),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan absen'),
        ),
      if (!active && widget.scanMode && safeToWrite)
        TextButton(
          onPressed: () => context.replace('/mentor/sesi'),
          child: const Text('Kelola sesi'),
        ),
      if (!widget.scanMode && safeToWrite)
        if (active)
          OutlinedButton(
            onPressed: busy
                ? null
                : () => _confirm(
                    'Akhiri sesi?',
                    'Pencatatan kehadiran pada sesi ini akan ditutup.',
                    session.close,
                  ),
            child: const Text('Akhiri sesi'),
          )
        else
          FilledButton(
            onPressed: busy ? null : _open,
            child: const Text('Buka sesi'),
          ),
      if (meeting != null) ...[
        const SizedBox(height: 16),
        Text('Kehadiran', style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 8,
          children: [
            for (final status in AttendanceStatus.values)
              Chip(label: Text('${status.label} ${counts[status] ?? 0}')),
          ],
        ),
        if (session.entries.isEmpty) const Text('Belum ada peserta tercatat.'),
      ],
    ];
  }

  List<Widget> _scanner() {
    final camera = _camera!;
    return [
      if (_cameraError case final error?) Text(error),
      if (!_cameraRequested)
        FilledButton.icon(
          onPressed: () {
            setState(() {
              _cameraRequested = true;
              _cameraMeetingId = _session?.meeting?.id;
              _cameraError = null;
            });
            _scheduleCamera();
          },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Mulai kamera'),
        )
      else ...[
        const SizedBox(height: 8),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: camera,
                      onDetect: _onDetect,
                      errorBuilder: (_, error) => ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              error.errorCode ==
                                      MobileScannerErrorCode.permissionDenied
                                  ? 'Izinkan kamera melalui Pengaturan perangkat, lalu coba lagi.'
                                  : 'Kamera tidak tersedia. Tutup aplikasi lain yang memakai kamera.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_session?.canScan == true)
                      IgnorePointer(
                        child: Center(
                          child: FractionallySizedBox(
                            widthFactor: .65,
                            heightFactor: .65,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3,
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: camera,
          builder: (context, value, _) => Wrap(
            spacing: 8,
            children: [
              if (value.isRunning && value.torchState != TorchState.unavailable)
                OutlinedButton.icon(
                  onPressed: () => _cameraAction(camera.toggleTorch),
                  icon: Icon(
                    value.torchState == TorchState.on
                        ? Icons.flash_on
                        : Icons.flash_off,
                  ),
                  label: Text(
                    value.torchState == TorchState.on
                        ? 'Matikan senter'
                        : 'Nyalakan senter',
                  ),
                ),
              if (value.isRunning)
                OutlinedButton.icon(
                  onPressed: () => _cameraAction(() => camera.switchCamera()),
                  icon: const Icon(Icons.cameraswitch_outlined),
                  label: const Text('Ganti kamera'),
                ),
              TextButton(
                onPressed: () {
                  setState(() => _cameraRequested = false);
                  _scheduleCamera();
                },
                child: const Text('Hentikan kamera'),
              ),
            ],
          ),
        ),
      ],
    ];
  }
}

class CheckInTile extends StatelessWidget {
  const CheckInTile({super.key, required this.entry});
  final CheckIn entry;

  @override
  Widget build(BuildContext context) {
    final time = entry.recordedAt?.toLocal();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(entry.name ?? 'Peserta'),
      subtitle: time == null
          ? null
          : Text(
              MaterialLocalizations.of(context)
                  .formatTimeOfDay(TimeOfDay.fromDateTime(time)),
            ),
      trailing: Chip(
        label: Text(entry.status?.label ?? 'Status tidak tersedia'),
      ),
    );
  }
}

class _OpenMeetingDialog extends StatefulWidget {
  const _OpenMeetingDialog();

  @override
  State<_OpenMeetingDialog> createState() => _OpenMeetingDialogState();
}

class _OpenMeetingDialogState extends State<_OpenMeetingDialog> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Buka sesi'),
    content: TextField(
      controller: _title,
      maxLength: 100,
      decoration: const InputDecoration(labelText: 'Judul materi (opsional)'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _title.text),
        child: const Text('Buka'),
      ),
    ],
  );
}
