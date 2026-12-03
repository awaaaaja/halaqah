import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/session.dart';
import '../../app/brand.dart';
import 'attendance.dart';

class MemberQrPage extends StatefulWidget {
  const MemberQrPage({
    super.key,
    required this.repository,
    required this.profile,
  });

  final AttendanceRepository repository;
  final Profile profile;

  @override
  State<MemberQrPage> createState() => _MemberQrPageState();
}

class _MemberQrPageState extends State<MemberQrPage> {
  final _card = GlobalKey();
  late Future<String?> _token;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _token = widget.repository.myQr();
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final target =
          _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final button = buttonContext.findRenderObject() as RenderBox?;
      if (target == null || button == null) return;
      final origin = button.localToGlobal(Offset.zero) & button.size;
      final image = await target.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null || !mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['kartu-qr-halaqah.png'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        showHalaqahNotice(
          context,
          'Kartu QR belum dapat dibagikan.',
          tone: HalaqahNoticeTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('QR Saya')),
    body: SafeArea(
      child: FutureBuilder(
        future: _token,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Memuat kartu QR',
              ),
            );
          }
          final token = snapshot.data;
          if (snapshot.hasError || token == null || token.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Kartu QR belum tersedia.'),
                  TextButton(
                    onPressed: () =>
                        setState(() => _token = widget.repository.myQr()),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  RepaintBoundary(
                    key: _card,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xff103d30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xffdbbc73),
                          width: 2,
                        ),
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Text(
                            'Kartu Absensi',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: const Color(0xffdbbc73)),
                          ),
                          const SizedBox(height: 16),
                          LayoutBuilder(
                            builder: (context, constraints) => Semantics(
                              label: 'Kartu QR absensi',
                              image: true,
                              child: ColoredBox(
                                color: Colors.white,
                                child: QrImageView(
                                  data: token,
                                  version: QrVersions.auto,
                                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                                  padding: EdgeInsets.all(
                                    constraints.maxWidth * .14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            widget.profile.name,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: Colors.white),
                          ),
                          if (widget.profile.groupName case final group?)
                            Text(
                              group,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Builder(
                    builder: (buttonContext) => OutlinedButton.icon(
                      onPressed: _sharing ? null : () => _share(buttonContext),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Bagikan atau simpan PNG'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
