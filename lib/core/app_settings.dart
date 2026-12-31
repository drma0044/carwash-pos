import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLanguage {
  english('en', 'English'),
  arabic('ar', 'العربية');

  const AppLanguage(this.code, this.nativeName);

  final String code;
  final String nativeName;

  static AppLanguage fromCode(String? code) => code == arabic.code ? arabic : english;
}

/// إعدادات الجهاز: اللغة والمظهر (فاتح/داكن) والفرع ونسخة واتساب — تُحفظ محلياً على كل جهاز.
/// Device preferences (language + light/dark), persisted with SharedPreferences.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const _languageKey = 'app_language';
  static const _themeKey = 'app_theme_mode';
  static const _branchKey = 'device_branch';
  static const _whatsappKey = 'whatsapp_package';

  /// واتساب الأعمال هو الافتراضي.
  static const defaultWhatsAppPackage = 'com.whatsapp.w4b';

  /// الإنجليزية هي اللغة الافتراضية، ومظهر النظام (يتبع الهاتف) هو الافتراضي.
  AppLanguage _language = AppLanguage.english;
  ThemeMode _themeMode = ThemeMode.system;

  /// فرع هذا الجهاز (null = لم يُحدد بعد).
  String? _branchId;

  /// نسخة واتساب المستخدمة على هذا الجهاز (com.whatsapp أو com.whatsapp.w4b).
  String _whatsappPackage = defaultWhatsAppPackage;

  AppLanguage get language => _language;
  ThemeMode get themeMode => _themeMode;
  String? get branchId => _branchId;
  String get whatsappPackage => _whatsappPackage;
  bool get isArabic => _language == AppLanguage.arabic;

  /// المظهر الفعلي: "النظام" يتبع وضع الهاتف (فاتح/داكن).
  bool get isDark => switch (_themeMode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
  };
  Locale get locale => Locale(_language.code);
  TextDirection get textDirection => isArabic ? TextDirection.rtl : TextDirection.ltr;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _language = AppLanguage.fromCode(prefs.getString(_languageKey));
      _themeMode = switch (prefs.getString(_themeKey)) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
      _branchId = prefs.getString(_branchKey);
      _whatsappPackage = prefs.getString(_whatsappKey) ?? defaultWhatsAppPackage;
    } catch (_) {
      // نستخدم القيم الافتراضية إذا تعذرت القراءة
    }
  }

  /// يطبق الإعدادات ويحفظها على الجهاز.
  Future<void> save({
    required AppLanguage language,
    required ThemeMode themeMode,
    String? branchId,
    String? whatsappPackage,
  }) async {
    _language = language;
    _themeMode = themeMode;
    _branchId = branchId ?? _branchId;
    _whatsappPackage = whatsappPackage ?? _whatsappPackage;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, _language.code);
    await prefs.setString(_themeKey, switch (_themeMode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    });
    await prefs.setString(_whatsappKey, _whatsappPackage);
    if (_branchId != null) await prefs.setString(_branchKey, _branchId!);
  }

  /// تغيير فرع الجهاز فقط.
  Future<void> saveBranch(String branchId) =>
      save(language: _language, themeMode: _themeMode, branchId: branchId);

  /// تغيير نسخة واتساب فقط (الزر السريع في شاشة الكاشير).
  Future<void> saveWhatsAppPackage(String packageName) =>
      save(language: _language, themeMode: _themeMode, whatsappPackage: packageName);

  /// يُستدعى عند تغيير وضع الهاتف (فاتح/داكن): يحدّث الشاشات إذا كان المظهر "النظام".
  void onPlatformBrightnessChanged() {
    if (_themeMode == ThemeMode.system) notifyListeners();
  }

  @visibleForTesting
  void debugSet({AppLanguage? language, ThemeMode? themeMode, String? branchId}) {
    _language = language ?? _language;
    _themeMode = themeMode ?? _themeMode;
    _branchId = branchId ?? _branchId;
  }
}

/// ترجمة نص واجهة: يعيد العربي أو الإنجليزي حسب لغة التطبيق الحالية.
/// UI string helper: `tr('عربي', 'English')`.
String tr(String arabic, String english) => AppSettings.instance.isArabic ? arabic : english;
