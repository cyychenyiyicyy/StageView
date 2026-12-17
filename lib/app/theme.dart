import 'package:material_ui/material_ui.dart';

/// Strict Material Design 3 theme crafted for StageView classroom visualizers.
///
/// Uses a deep neutral dark canvas surface so paper worksheets, books, and
/// ink annotations maintain maximum legibility with zero eye strain.
class StageViewTheme {
  static const Color seedColor = Color(0xFF1A64E8);
  static const Color stageCanvasBg = Color(0xFF111318);
  static const Color drawerSurface = Color(0xFF171A21);
  static const Color dockSurface = Color(0xE81D2028);

  static ThemeData dark({String? fontFamily}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
      surface: const Color(0xFF14171E),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: stageCanvasBg,
      fontFamily: fontFamily,
      fontFamilyFallback: const <String>[
        'Microsoft YaHei UI',
        'Noto Sans CJK SC',
        'Noto Sans SC',
        'WenQuanYi Zen Hei',
        'PingFang SC',
        'sans-serif',
      ],
      visualDensity: VisualDensity.standard,
      cardTheme: CardThemeData(
        color: colorScheme.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: TextStyle(
          color: colorScheme.onInverseSurface,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colorScheme.surfaceContainerHighest,
        contentTextStyle: TextStyle(color: colorScheme.onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
