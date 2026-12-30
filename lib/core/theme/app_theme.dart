import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Semantic color pair (foreground + tonal background), verified for WCAG AA
/// contrast in both light and dark modes.
class CeilaTone {
  final Color fg;
  final Color bg;

  const CeilaTone({required this.fg, required this.bg});
}

@immutable
class CeilaColors extends ThemeExtension<CeilaColors> {
  final Color canvas;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;

  /// Deep purple behind app bars and the summary blocks under them.
  final Color header;
  final CeilaTone task;
  final CeilaTone income;
  final CeilaTone expense;
  final CeilaTone maintenance;

  /// Text and muted text on [header].
  static const onHeader = Color(0xFFFFFFFF);
  static const onHeaderMuted = Color(0xFFD3C4F2);

  /// Income and expense marks on [header].
  static const incomeOnHeader = Color(0xFF8CBBFF);
  static const expenseOnHeader = Color(0xFFFF8FA3);

  /// Road-marking yellow, only for what needs the user's attention.
  static const signal = Color(0xFFFFC93C);
  static const onSignal = Color(0xFF2B1A00);

  const CeilaColors({
    required this.canvas,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.header,
    required this.task,
    required this.income,
    required this.expense,
    required this.maintenance,
  });

  static const light = CeilaColors(
    canvas: Color(0xFFF7F6FB),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFEEEAF6),
    border: Color(0xFFE0DAEC),
    textPrimary: Color(0xFF1C1530),
    textSecondary: Color(0xFF5D5573),
    header: Color(0xFF3A1A70),
    task: CeilaTone(fg: Color(0xFF5A2BBB), bg: Color(0xFFECE4FB)),
    income: CeilaTone(fg: Color(0xFF1857A8), bg: Color(0xFFE1ECFB)),
    expense: CeilaTone(fg: Color(0xFFB3203F), bg: Color(0xFFFCE4E9)),
    maintenance: CeilaTone(fg: Color(0xFF7A4B00), bg: Color(0xFFFFEFC2)),
  );

  static const dark = CeilaColors(
    canvas: Color(0xFF14101F),
    surface: Color(0xFF1E1830),
    surfaceSubtle: Color(0xFF282040),
    border: Color(0xFF362C52),
    textPrimary: Color(0xFFF3F0FA),
    textSecondary: Color(0xFFB3A9CB),
    header: Color(0xFF2A1650),
    task: CeilaTone(fg: Color(0xFFC4A7FF), bg: Color(0xFF2F2250)),
    income: CeilaTone(fg: Color(0xFF8CBBFF), bg: Color(0xFF172A47)),
    expense: CeilaTone(fg: Color(0xFFFF8FA3), bg: Color(0xFF3E1826)),
    maintenance: CeilaTone(fg: Color(0xFFFFC93C), bg: Color(0xFF372A0C)),
  );

  static CeilaColors of(BuildContext context) {
    return Theme.of(context).extension<CeilaColors>() ??
        (Theme.of(context).brightness == Brightness.dark ? dark : light);
  }

  @override
  CeilaColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? header,
    CeilaTone? task,
    CeilaTone? income,
    CeilaTone? expense,
    CeilaTone? maintenance,
  }) {
    return CeilaColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      header: header ?? this.header,
      task: task ?? this.task,
      income: income ?? this.income,
      expense: expense ?? this.expense,
      maintenance: maintenance ?? this.maintenance,
    );
  }

  @override
  CeilaColors lerp(ThemeExtension<CeilaColors>? other, double t) {
    if (other is! CeilaColors) return this;
    return CeilaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      header: Color.lerp(header, other.header, t)!,
      task: CeilaTone(
        fg: Color.lerp(task.fg, other.task.fg, t)!,
        bg: Color.lerp(task.bg, other.task.bg, t)!,
      ),
      income: CeilaTone(
        fg: Color.lerp(income.fg, other.income.fg, t)!,
        bg: Color.lerp(income.bg, other.income.bg, t)!,
      ),
      expense: CeilaTone(
        fg: Color.lerp(expense.fg, other.expense.fg, t)!,
        bg: Color.lerp(expense.bg, other.expense.bg, t)!,
      ),
      maintenance: CeilaTone(
        fg: Color.lerp(maintenance.fg, other.maintenance.fg, t)!,
        bg: Color.lerp(maintenance.bg, other.maintenance.bg, t)!,
      ),
    );
  }
}

class CeilaTheme {
  static const String fontFamily = 'PlusJakartaSans';
  static const Color brandPrimaryLight = Color(0xFF6233C4);
  static const Color brandPrimaryDark = Color(0xFFC4A7FF);
  static const Color brandOnPrimaryDark = Color(0xFF26104F);

  static ThemeData light() => _build(
    brightness: Brightness.light,
    colors: CeilaColors.light,
    primary: brandPrimaryLight,
    onPrimary: Colors.white,
  );

  static ThemeData dark() => _build(
    brightness: Brightness.dark,
    colors: CeilaColors.dark,
    primary: brandPrimaryDark,
    onPrimary: brandOnPrimaryDark,
  );

  static ThemeData _build({
    required Brightness brightness,
    required CeilaColors colors,
    required Color primary,
    required Color onPrimary,
  }) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: colors.task.bg,
      onPrimaryContainer: colors.task.fg,
      secondary: colors.maintenance.fg,
      onSecondary: isDark ? const Color(0xFF231904) : Colors.white,
      secondaryContainer: colors.maintenance.bg,
      onSecondaryContainer: colors.maintenance.fg,
      error: colors.expense.fg,
      onError: isDark ? const Color(0xFF330A0A) : Colors.white,
      errorContainer: colors.expense.bg,
      onErrorContainer: colors.expense.fg,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.border,
      outlineVariant: colors.border,
      surfaceContainerHighest: colors.surfaceSubtle,
    );

    final baseText =
        (isDark ? Typography.whiteMountainView : Typography.blackMountainView)
            .apply(
              fontFamily: fontFamily,
              bodyColor: colors.textPrimary,
              displayColor: colors.textPrimary,
            );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.canvas,
      extensions: [colors],
      textTheme: baseText.copyWith(
        headlineSmall: baseText.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleLarge: baseText.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        titleSmall: baseText.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        bodyLarge: baseText.bodyLarge?.copyWith(letterSpacing: 0),
        labelLarge: baseText.labelLarge?.copyWith(letterSpacing: 0),
        labelMedium: baseText.labelMedium?.copyWith(letterSpacing: 0),
        bodyMedium: baseText.bodyMedium?.copyWith(
          letterSpacing: 0,
          color: colors.textPrimary,
          height: 1.35,
        ),
        bodySmall: baseText.bodySmall?.copyWith(
          letterSpacing: 0,
          color: colors.textSecondary,
          height: 1.35,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.header,
        foregroundColor: CeilaColors.onHeader,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: CeilaColors.onHeader,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.border),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: TextStyle(color: colors.textSecondary),
        labelStyle: TextStyle(color: colors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.expense.fg),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.expense.fg, width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          side: BorderSide(color: colors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceSubtle,
        selectedColor: colors.task.bg,
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          color: colors.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          color: colors.task.fg,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          side: WidgetStatePropertyAll(BorderSide(color: colors.border)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.task.bg;
            }
            return colors.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.task.fg;
            }
            return colors.textSecondary;
          }),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Reusable identity motif: rounded-square tonal icon badge (12dp radius).
class CeilaIconBadge extends StatelessWidget {
  final IconData icon;
  final CeilaTone tone;
  final double size;
  final double iconSize;

  const CeilaIconBadge({
    super.key,
    required this.icon,
    required this.tone,
    this.size = 40,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: tone.fg, size: iconSize),
    );
  }
}

/// Functional status label (never decorative; used only for real states like
/// Terlambat, Jatuh tempo, Default, Harian).
class CeilaStatusTag extends StatelessWidget {
  final String label;
  final CeilaTone tone;
  final IconData? icon;

  const CeilaStatusTag({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: tone.fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: tone.fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}
