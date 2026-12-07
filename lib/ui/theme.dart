import 'package:material_ui/material_ui.dart';

/// Large, high-contrast controls suitable for school-age users (spec §6, §11).
ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2E5AAC));
  const buttonText = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
  return ThemeData(
    colorScheme: scheme,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 12),
  );
}

const double kGap = 16;
