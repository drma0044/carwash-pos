import 'formatters.dart';

/// أدوات أرقام الهواتف: إضافة مفتاح سلطنة عمان تلقائياً والتنسيق.
class PhoneUtils {
  PhoneUtils._();

  static const String omanCountryCode = '968';
  static const int omanLocalLength = 8;

  /// يعيد الرقم بالصيغة الدولية (أرقام فقط بدون +) أو `null` إذا كان غير صالح.
  ///
  /// - 8 أرقام (رقم عماني محلي) ← يُضاف المفتاح 968 تلقائياً.
  /// - رقم يبدأ بـ 00 أو + ← يُزال البادئ ويُعتمد كرقم دولي.
  /// - رقم يبدأ بـ 968 يجب أن يكون 11 رقماً.
  static String? normalize(String input) {
    var digits = Formatters.normalizeDigits(input).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.isEmpty || digits.startsWith('0')) return null;

    if (digits.length == omanLocalLength) return '$omanCountryCode$digits';

    if (digits.startsWith(omanCountryCode)) {
      return digits.length == omanCountryCode.length + omanLocalLength ? digits : null;
    }

    if (digits.length >= 10 && digits.length <= 15) return digits;
    return null;
  }

  static bool isValid(String input) => normalize(input) != null;

  /// عرض الرقم بشكل مقروء. مثال: +968 9123 4567
  static String display(String normalized) {
    final digits = normalized.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith(omanCountryCode) &&
        digits.length == omanCountryCode.length + omanLocalLength) {
      final local = digits.substring(omanCountryCode.length);
      return '+$omanCountryCode ${local.substring(0, 4)} ${local.substring(4)}';
    }
    return '+$digits';
  }

  /// الرقم بالصيغة الدولية مع +.
  static String international(String normalized) => '+${normalized.replaceAll(RegExp(r'\D'), '')}';
}
