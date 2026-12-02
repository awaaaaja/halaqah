import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'tahfidz_pairing_code.dart';

class TahfidzQr extends StatelessWidget {
  const TahfidzQr(this.payload, {super.key});
  final String payload;

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: 'QR pairing Tahfidz',
      excludeSemantics: true,
      child: ColoredBox(
        color: Colors.white,
        child: QrImageView(data: payload, size: 216),
      ),
    ),
  );
}

class TahfidzScanner extends StatefulWidget {
  const TahfidzScanner({super.key});

  @override
  State<TahfidzScanner> createState() => _TahfidzScannerState();
}

class _TahfidzScannerState extends State<TahfidzScanner> {
  final _camera = MobileScannerController(
    autoStart: false,
    formats: [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  late final AppLifecycleListener _lifecycle;
  Future<void> _work = Future.value();
  bool _delivered = false;
  bool _active = true;
  bool _closed = false;
  bool _wrongQr = false;
  bool _cameraFailed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive &&
            !_camera.value.hasCameraPermission) {
          return;
        }
        _active = state == AppLifecycleState.resumed;
        _syncCamera();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncCamera());
  }

  void _syncCamera() {
    _work = _work.then((_) async {
      if (_closed) return;
      try {
        if (_active && !_delivered) {
          await _camera.start();
        } else {
          await _camera.stop();
        }
      } on MobileScannerException {
        if (mounted) setState(() => _cameraFailed = true);
      }
    });
  }

  void _scan(BarcodeCapture capture) {
    if (!_active || _delivered || _closed || !mounted) return;
    for (final barcode in capture.barcodes) {
      final payload = parseTahfidzPairingQr(barcode.rawValue ?? '');
      if (payload == null) continue;
      _delivered = true;
      _syncCamera();
      unawaited(HapticFeedback.selectionClick());
      Navigator.of(context).pop(payload);
      return;
    }
    if (capture.barcodes.isNotEmpty && !_wrongQr) {
      setState(() => _wrongQr = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pindai QR Tahfidz')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: _cameraFailed
                ? const Center(
                    child: Text(
                      'Kamera tidak tersedia. Kembali untuk memasukkan kode.',
                    ),
                  )
                : MobileScanner(
                    controller: _camera,
                    onDetect: _scan,
                    errorBuilder: (_, error) => Center(
                      child: Text(
                        error.errorCode ==
                                MobileScannerErrorCode.permissionDenied
                            ? 'Izin kamera ditolak. Gunakan kode manual.'
                            : 'Kamera tidak tersedia. Gunakan kode manual.',
                      ),
                    ),
                  ),
          ),
          if (_wrongQr) const Text('QR ini bukan kode pairing Tahfidz.'),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Gunakan kode manual'),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _closed = true;
    _lifecycle.dispose();
    unawaited(_work.whenComplete(_camera.dispose));
    super.dispose();
  }
}
