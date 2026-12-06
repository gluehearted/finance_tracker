import 'package:flutter/material.dart';

typedef Tone = ({Color foreground, Color background});

class KucingPalette {
  final Color canvas, surface, text, muted, balance, onBalance, border, focus;
  final Tone action, income, expense, transfer, pending;
  const KucingPalette({
    required this.canvas,
    required this.surface,
    required this.text,
    required this.muted,
    required this.balance,
    required this.onBalance,
    required this.border,
    required this.focus,
    required this.action,
    required this.income,
    required this.expense,
    required this.transfer,
    required this.pending,
  });

  static const gold = (
    foreground: Color(0xFF322308),
    background: Color(0xFFF6C65B),
  );

  static const light = KucingPalette(
    canvas: Color(0xFFF6F8FB),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF19223A),
    muted: Color(0xFF52617A),
    balance: Color(0xFF232C54),
    onBalance: Color(0xFFFFFFFF),
    border: Color(0xFF74819B),
    focus: Color(0xFF315BB4),
    action: (foreground: Color(0xFFFFFFFF), background: Color(0xFF176B5A)),
    income: (foreground: Color(0xFF166451), background: Color(0xFFE7F5EF)),
    expense: (foreground: Color(0xFFA33D36), background: Color(0xFFFCECE9)),
    transfer: (foreground: Color(0xFF28478F), background: Color(0xFFEAF0FF)),
    pending: (foreground: Color(0xFF74500C), background: Color(0xFFFFF2D5)),
  );

  static const dark = KucingPalette(
    canvas: Color(0xFF101521),
    surface: Color(0xFF191F2E),
    text: Color(0xFFF2F5FC),
    muted: Color(0xFFABB8CD),
    balance: Color(0xFF263359),
    onBalance: Color(0xFFF2F5FC),
    border: Color(0xFF8191AA),
    focus: Color(0xFF9FC1FF),
    action: (foreground: Color(0xFF10281F), background: Color(0xFF8FDFC5)),
    income: (foreground: Color(0xFFA0E7CD), background: Color(0xFF17342D)),
    expense: (foreground: Color(0xFFFFC1B8), background: Color(0xFF43272A)),
    transfer: (foreground: Color(0xFFBED0FF), background: Color(0xFF273652)),
    pending: (foreground: Color(0xFFFFD783), background: Color(0xFF403217)),
  );

  Tone toneFor(String type) => switch (type) {
    'income' => income,
    'expense' => expense,
    'transfer' => transfer,
    _ => (foreground: muted, background: canvas),
  };
}

extension KucingTheme on BuildContext {
  KucingPalette get palette => Theme.of(this).brightness == Brightness.dark
      ? KucingPalette.dark
      : KucingPalette.light;
}

const tabularFigures = [FontFeature.tabularFigures()];

ThemeData kucingTheme(Brightness brightness) {
  final palette = brightness == Brightness.dark
      ? KucingPalette.dark
      : KucingPalette.light;
  final scheme = ColorScheme.fromSeed(
    brightness: brightness,
    seedColor: const Color(0xFF176B5A),
    primary: palette.action.background,
    onPrimary: palette.action.foreground,
    secondaryContainer: palette.income.background,
    onSecondaryContainer: palette.income.foreground,
    surface: palette.surface,
    onSurface: palette.text,
    onSurfaceVariant: palette.muted,
    outline: palette.border,
    error: palette.expense.foreground,
    errorContainer: palette.expense.background,
    onErrorContainer: palette.expense.foreground,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.canvas,
  );
  OutlineInputBorder fieldBorder(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    focusColor: palette.focus.withValues(alpha: .2),
    textTheme: base.textTheme.merge(
      TextTheme(
        headlineSmall: const TextStyle(
          fontSize: 24,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: const TextStyle(
          fontSize: 18,
          height: 1.33,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          height: 1.25,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: const TextStyle(fontSize: 14, height: 1.43),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.33,
          color: scheme.onSurfaceVariant,
        ),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.canvas,
      surfaceTintColor: Colors.transparent,
      foregroundColor: palette.text,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface,
      enabledBorder: fieldBorder(palette.border),
      focusedBorder: fieldBorder(palette.focus, width: 2),
      errorBorder: fieldBorder(scheme.error),
      focusedErrorBorder: fieldBorder(scheme.error, width: 2),
      border: fieldBorder(palette.border),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: palette.surface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border.withValues(alpha: .24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.income.background,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
