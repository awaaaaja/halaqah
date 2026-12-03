import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const halaqahLogoAsset = 'assets/brand/logo-halaqah.png';

class HalaqahLogo extends StatelessWidget {
  const HalaqahLogo({this.size = 44, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Image.asset(
      halaqahLogoAsset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      semanticLabel: 'Logo Halaqah',
    ),
  );
}

enum HalaqahNoticeTone { success, warning, error }

void showHalaqahNotice(
  BuildContext context,
  String message, {
  HalaqahNoticeTone tone = HalaqahNoticeTone.success,
}) {
  context.getInheritedWidgetOfExactType<_HalaqahNoticeScope>()?.host.show(
    message,
    tone,
  );
}

class HalaqahNoticeHost extends StatefulWidget {
  const HalaqahNoticeHost({required this.child, super.key});
  final Widget child;

  @override
  State<HalaqahNoticeHost> createState() => _HalaqahNoticeHostState();
}

class _HalaqahNoticeHostState extends State<HalaqahNoticeHost> {
  Timer? _timer;
  ({String text, HalaqahNoticeTone tone, int revision})? _notice;
  int _revision = 0;

  void show(String text, HalaqahNoticeTone tone) {
    _timer?.cancel();
    setState(() => _notice = (text: text, tone: tone, revision: ++_revision));
    _timer = Timer(const Duration(seconds: 4), _dismiss);
  }

  void _dismiss() {
    _timer?.cancel();
    if (mounted) setState(() => _notice = null);
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return _HalaqahNoticeScope(
      host: this,
      child: Stack(
        children: [
          widget.child,
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    reverseDuration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position:
                            Tween<Offset>(
                                  begin: const Offset(0, -.22),
                                  end: Offset.zero,
                                )
                                .chain(CurveTween(curve: Curves.easeOutCubic))
                                .animate(animation),
                        child: child,
                      ),
                    ),
                    child: notice == null
                        ? const SizedBox.shrink()
                        : _noticeCard(
                            notice.text,
                            notice.tone,
                            notice.revision,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noticeCard(String text, HalaqahNoticeTone tone, int revision) {
    final (color, icon) = switch (tone) {
      HalaqahNoticeTone.success => (halaqahGreen, Icons.check_circle_outline),
      HalaqahNoticeTone.warning => (
        const Color(0xff92400e),
        Icons.warning_amber_rounded,
      ),
      HalaqahNoticeTone.error => (const Color(0xffb91c1c), Icons.error_outline),
    };
    return Semantics(
      key: ValueKey(revision),
      liveRegion: true,
      container: true,
      child: Material(
        color: color,
        elevation: 7,
        shadowColor: color.withValues(alpha: .25),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 3),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Semantics(
                label: 'Tutup notifikasi',
                child: IconButton(
                  onPressed: _dismiss,
                  icon: const Icon(Icons.close, color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class _HalaqahNoticeScope extends InheritedWidget {
  const _HalaqahNoticeScope({required this.host, required super.child});
  final _HalaqahNoticeHostState host;

  @override
  bool updateShouldNotify(_HalaqahNoticeScope oldWidget) =>
      host != oldWidget.host;
}
