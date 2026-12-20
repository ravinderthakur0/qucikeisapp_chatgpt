import 'package:material_ui/material_ui.dart';

abstract final class QuickiesColors {
  static const Color red = Color(0xffa71313);
  static const Color active = Color(0xffff4d57);
  static const Color chrome = Color(0xff000000);
  static const Color surface = Color(0xff101012);
  static const Color border = Color(0xff27272b);
  static const Color muted = Color(0xffa1a9b7);
  static const Color paper = Color(0xfffcfcfc);
}

ThemeData quickiesTheme(Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  final ColorScheme colors = ColorScheme.fromSeed(
    seedColor: QuickiesColors.red,
    brightness: brightness,
    surface: dark ? QuickiesColors.chrome : QuickiesColors.paper,
    primary: dark ? QuickiesColors.active : QuickiesColors.red,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    fontFamily: 'Plus Jakarta Sans',
    dividerColor: dark ? QuickiesColors.border : const Color(0xffdcdfe4),
  );
}
