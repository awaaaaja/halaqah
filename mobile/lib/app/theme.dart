import 'package:material_ui/material_ui.dart';

const halaqahGreen = Color(0xff0c613a);
const halaqahGreenDark = Color(0xff083f27);
const halaqahMint = Color(0xfff0faf4);
const halaqahMintBorder = Color(0xff8eb69d);
const halaqahCanvas = Color(0xffebf2ed);
const halaqahBorder = Color(0xffa8bbae);
const halaqahControlBorder = Color(0xff7a8d80);
const halaqahInk = Color(0xff111827);
const halaqahMuted = Color(0xff4b5563);

ThemeData halaqahTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: halaqahGreen).copyWith(
    primary: halaqahGreen,
    onPrimary: Colors.white,
    primaryContainer: halaqahMint,
    onPrimaryContainer: halaqahGreenDark,
    surface: Colors.white,
    surfaceContainerLow: halaqahCanvas,
    surfaceContainer: const Color(0xfff3f4f6),
    onSurface: halaqahInk,
    onSurfaceVariant: halaqahMuted,
    outline: halaqahControlBorder,
    outlineVariant: halaqahBorder,
    error: const Color(0xffb91c1c),
    errorContainer: const Color(0xfffef2f2),
    onErrorContainer: const Color(0xff991b1b),
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: halaqahControlBorder),
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Outfit',
  );
  return base.copyWith(
    scaffoldBackgroundColor: halaqahCanvas,
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    appBarTheme: const AppBarThemeData(
      centerTitle: false,
      backgroundColor: Colors.white,
      foregroundColor: halaqahInk,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 54,
      shape: Border(bottom: BorderSide(color: halaqahBorder)),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: halaqahBorder),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        side: BorderSide(color: halaqahBorder),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: halaqahBorder),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: halaqahGreen, width: 2),
      ),
      filled: true,
      fillColor: const Color(0xfff4f8f5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: buttonShape,
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: buttonShape,
        side: const BorderSide(color: halaqahGreen),
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: buttonShape,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: HalaqahPageTransition(),
        TargetPlatform.iOS: HalaqahPageTransition(),
        TargetPlatform.windows: HalaqahPageTransition(),
        TargetPlatform.macOS: HalaqahPageTransition(),
        TargetPlatform.linux: HalaqahPageTransition(),
        TargetPlatform.fuchsia: HalaqahPageTransition(),
      },
    ),
  );
}

class HalaqahPageTransition extends PageTransitionsBuilder {
  const HalaqahPageTransition();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 170);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final travel = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).chain(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
      child: SlideTransition(position: animation.drive(travel), child: child),
    );
  }
}
