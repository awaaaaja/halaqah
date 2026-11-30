import 'package:material_ui/material_ui.dart';

ThemeData halaqahTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xff0b684d))
      .copyWith(
        primary: const Color(0xff0b684d),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xffd8efe5),
        onPrimaryContainer: const Color(0xff103d30),
        surface: const Color(0xfffcfbf7),
        onSurface: const Color(0xff162823),
        onSurfaceVariant: const Color(0xff435752),
        outline: const Color(0xff62766e),
        error: const Color(0xff922d26),
        errorContainer: const Color(0xfffde4e0),
        onErrorContainer: const Color(0xff8f271f),
      );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}
