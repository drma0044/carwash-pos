import 'package:intl/intl.dart';

import 'app_constants.dart';
import 'app_settings.dart';

/// تنسيق المبالغ والتواريخ والأرقام.
class Formatters {
  Formatters._();

  static final NumberFormat _moneyFormat = NumberFormat('#,##0.000', 'en_US');
  static final DateFormat _dateFormat = DateFormat('yyyy/MM/dd', 'en_US');

  /// تقريب المبلغ إلى 3 خانات عشرية (البيسة).
  static double roundMoney(num value) => (value * 1000).round() / 1000;

  /// مثال: 17.000 R.O
  static String money(num amount) =>
      '${_moneyFormat.format(roundMoney(amount))} ${BusinessInfo.currencySymbol}';

  /// المبلغ بدون رمز العملة. مثال: 17.000
  static String amount(num amount) => _moneyFormat.format(roundMoney(amount));

  /// نسبة مئوية بدون أصفار زائدة. مثال: 5% أو 2.5%
  static String percent(num value) {
    final text = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '$text%';
  }

  /// مثال: 2026/11/09
  static String date(DateTime value) => _dateFormat.format(value);

  /// الوقت بنظام 12 ساعة مع ص/م. مثال: 05:30 م
  static String time(DateTime value) => '${time12(value)} ${amPm(value)}';

  /// الوقت بدون ص/م. مثال: 05:30
  static String time12(DateTime value) {
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    return '${hour.toString().padLeft(2, '0')}:$minute';
  }

  static String amPm(DateTime value) => value.hour < 12 ? tr('ص', 'AM') : tr('م', 'PM');

  /// ص/م دائماً بالعربية (لفاتورة الـ PDF).
  static String amPmAr(DateTime value) => value.hour < 12 ? 'ص' : 'م';

  /// مثال: 2026/11/09 - 05:30 م
  static String dateTime(DateTime value) => '${date(value)} - ${time(value)}';

  /// تحويل الأرقام العربية-الهندية والفارسية إلى أرقام لاتينية.
  static String normalizeDigits(String input) {
    const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
    const easternArabicIndic = '۰۱۲۳۴۵۶۷۸۹';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final arabicIndex = arabicIndic.indexOf(char);
      if (arabicIndex >= 0) {
        buffer.write(arabicIndex);
        continue;
      }
      final easternIndex = easternArabicIndic.indexOf(char);
      if (easternIndex >= 0) {
        buffer.write(easternIndex);
        continue;
      }
      buffer.write(char);
    }
    return buffer.toString();
  }

  /// قراءة مبلغ أدخله المستخدم (يدعم الأرقام العربية والفاصلة العربية).
  static double? parseAmount(String input) {
    final normalized = normalizeDigits(
      input.trim(),
    ).replaceAll('٫', '.').replaceAll(',', '.').replaceAll(BusinessInfo.currencySymbol, '').trim();
    if (normalized.isEmpty) return null;
    final value = double.tryParse(normalized);
    if (value == null || value.isNaN || value.isInfinite) return null;
    return roundMoney(value);
  }

  /// تضمين نص لاتيني/رقمي داخل جملة عربية دون انعكاس ترتيبه.
  static String ltr(String text) => '\u200E$text\u200E';
}
