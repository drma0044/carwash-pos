import 'package:flutter/material.dart';

import 'app_settings.dart';

/// لوحة ألوان دلالية تتبدل تلقائياً بين المظهر الفاتح والداكن.
/// Semantic palette — every getter switches with the current light/dark setting.
class AppColors {
  AppColors._();

  static bool get _dark => AppSettings.instance.isDark;

  static Color _pick(int light, int dark) => Color(_dark ? dark : light);

  // الخلفيات والأسطح
  static Color get black => _pick(0xFFF4F6F8, 0xFF0E1116); // خلفية الشاشات
  static Color get surface => _pick(0xFFF0F2F5, 0xFF161A21); // الحقول والأشرطة
  static Color get surfaceHigh => _pick(0xFFFFFFFF, 0xFF1B2029); // البطاقات
  static Color get surfaceHighest => _pick(0xFFE9ECF1, 0xFF262C37);
  static Color get border => _pick(0xFFE3E7ED, 0xFF2A313D);

  // ألوان الهوية
  static Color get emerald => _pick(0xFF059669, 0xFF34D399);
  static Color get emeraldDark => _pick(0xFF047857, 0xFF10B981);
  static Color get emeraldDeep => _pick(0xFFE3F5EE, 0xFF0F3B2E);
  static Color get gold => _pick(0xFFB7850F, 0xFFF2C14E);
  static Color get goldLight => _pick(0xFF9A6B00, 0xFFF7D57E);
  static Color get goldDeep => _pick(0xFFFFF4D6, 0xFF3A2F12);

  // الحالات
  static Color get danger => _pick(0xFFDC2626, 0xFFF87171);
  static Color get warning => _pick(0xFFD97706, 0xFFFBBF24);
  static Color get info => _pick(0xFF2563EB, 0xFF60A5FA);

  // النصوص
  /// لون الشعار واسم المغسلة: غامق على الخلفية الفاتحة، وفاتح على الداكنة.
  static Color get brand => _pick(0xFF1F2937, 0xFFF3F4F6);

  /// لون الشعار: أصفر ذهبي أغمق قليلاً من الأصلي (أوضح على الأبيض، ومشرق على الداكن).
  static Color get logo => _pick(0xFFE0AE00, 0xFFF4C51F);

  static Color get textPrimary => _pick(0xFF111827, 0xFFF3F4F6);
  static Color get textSecondary => _pick(0xFF5B6475, 0xFFA8B0BE);
  static Color get textMuted => _pick(0xFF98A1B2, 0xFF6B7484);

  /// لون النص فوق الأزرار الملونة
  static Color get onAccent => _pick(0xFFFFFFFF, 0xFF06281D);
}

class AppTheme {
  AppTheme._();

  static const String fontFamily = 'IBMPlexSansArabic';

  /// يبني الثيم حسب المظهر الحالي في [AppSettings].
  static ThemeData current() {
    final dark = AppSettings.instance.isDark;
    final brightness = dark ? Brightness.dark : Brightness.light;

    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF059669), brightness: brightness)
        .copyWith(
          primary: AppColors.emerald,
          onPrimary: AppColors.onAccent,
          primaryContainer: AppColors.emeraldDeep,
          onPrimaryContainer: AppColors.emerald,
          secondary: AppColors.gold,
          onSecondary: dark ? Colors.black : Colors.white,
          secondaryContainer: AppColors.goldDeep,
          onSecondaryContainer: AppColors.goldLight,
          surface: AppColors.surfaceHigh,
          onSurface: AppColors.textPrimary,
          onSurfaceVariant: AppColors.textSecondary,
          surfaceContainerLowest: AppColors.black,
          surfaceContainerLow: AppColors.surface,
          surfaceContainer: AppColors.surface,
          surfaceContainerHigh: AppColors.surfaceHigh,
          surfaceContainerHighest: AppColors.surfaceHighest,
          outline: AppColors.border,
          outlineVariant: AppColors.border,
          error: AppColors.danger,
          onError: Colors.white,
        );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: AppColors.black,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    final text = base.textTheme.apply(
      fontFamily: fontFamily,
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color, width: width),
    );

    RoundedRectangleBorder rounded(double r, {bool bordered = false}) => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: bordered ? BorderSide(color: AppColors.border) : BorderSide.none,
    );

    final buttonText = TextStyle(
      fontFamily: fontFamily,
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    );

    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.black,
        foregroundColor: AppColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: rounded(18, bordered: true),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: inputBorder(Colors.transparent),
        enabledBorder: inputBorder(Colors.transparent),
        focusedBorder: inputBorder(AppColors.emerald, 1.6),
        errorBorder: inputBorder(AppColors.danger),
        focusedErrorBorder: inputBorder(AppColors.danger, 1.6),
        labelStyle: TextStyle(color: AppColors.textSecondary),
        floatingLabelStyle: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: AppColors.textMuted),
        helperStyle: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        prefixIconColor: AppColors.textSecondary,
        suffixIconColor: AppColors.textSecondary,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.emerald,
          foregroundColor: AppColors.onAccent,
          disabledBackgroundColor: AppColors.surfaceHighest,
          disabledForegroundColor: AppColors.textMuted,
          minimumSize: const Size(64, 52),
          elevation: 0,
          textStyle: buttonText,
          shape: rounded(14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          backgroundColor: AppColors.surfaceHigh,
          side: BorderSide(color: AppColors.border),
          minimumSize: const Size(48, 48),
          textStyle: buttonText,
          shape: rounded(14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.emerald, textStyle: buttonText),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.emerald,
        foregroundColor: AppColors.onAccent,
        elevation: 2,
        focusElevation: 2,
        hoverElevation: 3,
        highlightElevation: 4,
        shape: rounded(18),
        extendedTextStyle: buttonText,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.emeraldDeep,
        elevation: 0,
        height: 70,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? AppColors.emerald
                : AppColors.textSecondary,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.emerald
                : AppColors.textSecondary,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.surfaceHigh,
        indicatorColor: AppColors.emeraldDeep,
        selectedIconTheme: IconThemeData(color: AppColors.emerald),
        unselectedIconTheme: IconThemeData(color: AppColors.textSecondary),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w600,
          color: AppColors.emerald,
        ),
        unselectedLabelTextStyle: TextStyle(fontFamily: fontFamily, color: AppColors.textSecondary),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: AppColors.emerald,
        unselectedLabelColor: AppColors.textSecondary,
        indicatorColor: AppColors.emerald,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: AppColors.border,
        labelStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? AppColors.emerald : AppColors.surfaceHigh,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.onAccent
                : AppColors.textSecondary,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
          textStyle: WidgetStatePropertyAll(
            TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surfaceHigh,
        selectedColor: AppColors.emerald,
        side: BorderSide(color: AppColors.border),
        labelStyle: TextStyle(fontFamily: fontFamily, color: AppColors.textPrimary),
        secondaryLabelStyle: TextStyle(fontFamily: fontFamily, color: AppColors.onAccent),
        checkmarkColor: AppColors.onAccent,
        shape: rounded(12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.white : AppColors.textMuted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? AppColors.emerald : AppColors.surfaceHighest,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? AppColors.emerald : AppColors.border,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? AppColors.emerald : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: AppColors.textMuted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? AppColors.surfaceHighest : const Color(0xFF1F2937),
        contentTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontSize: 14.5,
        ),
        shape: rounded(14),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: rounded(24),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          height: 1.55,
          color: AppColors.textSecondary,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.black,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: AppColors.textMuted,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: DividerThemeData(color: AppColors.border, space: 1, thickness: 1),
      listTileTheme: ListTileThemeData(iconColor: AppColors.textSecondary),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.emerald,
        linearTrackColor: AppColors.surfaceHighest,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(fontFamily: fontFamily, color: AppColors.textPrimary),
        shape: rounded(16, bordered: true),
      ),
      tooltipTheme: TooltipThemeData(
        textStyle: const TextStyle(fontFamily: fontFamily, color: Colors.white, fontSize: 13),
        decoration: BoxDecoration(
          color: const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}
