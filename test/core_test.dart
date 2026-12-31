import 'package:carwash_pos/core/app_settings.dart';
import 'package:carwash_pos/core/formatters.dart';
import 'package:carwash_pos/core/phone_utils.dart';
import 'package:carwash_pos/services/csv_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppSettings.instance.debugSet(language: AppLanguage.arabic));

  group('PhoneUtils.normalize', () {
    test('adds Oman country code to 8-digit local numbers', () {
      expect(PhoneUtils.normalize('91234567'), '96891234567');
      expect(PhoneUtils.normalize('9000 0001'), '96890000001');
    });

    test('accepts Arabic-Indic digits', () {
      expect(PhoneUtils.normalize('٩١٢٣٤٥٦٧'), '96891234567');
    });

    test('keeps numbers that already include 968, with + or 00 prefix', () {
      expect(PhoneUtils.normalize('96891234567'), '96891234567');
      expect(PhoneUtils.normalize('+968 9123 4567'), '96891234567');
      expect(PhoneUtils.normalize('0096891234567'), '96891234567');
    });

    test('accepts other international numbers (e.g. UAE)', () {
      expect(PhoneUtils.normalize('+971501234567'), '971501234567');
    });

    test('rejects invalid numbers', () {
      expect(PhoneUtils.normalize(''), isNull);
      expect(PhoneUtils.normalize('1234'), isNull);
      expect(PhoneUtils.normalize('0501234567'), isNull); // محلي بدون مفتاح دولي
      expect(PhoneUtils.normalize('9689123456'), isNull); // 968 + 7 أرقام فقط
    });

    test('display and international formats', () {
      expect(PhoneUtils.display('96890000001'), '+968 9000 0001');
      expect(PhoneUtils.international('96890000001'), '+96890000001');
    });
  });

  group('Formatters', () {
    test('money uses 3 decimals with R.O', () {
      expect(Formatters.money(1), '1.000 R.O');
      expect(Formatters.money(17.5), '17.500 R.O');
      expect(Formatters.money(0.1 + 0.2), '0.300 R.O');
      expect(Formatters.money(1234.5), '1,234.500 R.O');
    });

    test('parseAmount handles Arabic digits and separators', () {
      expect(Formatters.parseAmount('1.500'), 1.5);
      expect(Formatters.parseAmount('١٫٥'), 1.5);
      expect(Formatters.parseAmount('22,000'), 22.0);
      expect(Formatters.parseAmount(''), isNull);
      expect(Formatters.parseAmount('abc'), isNull);
    });

    test('time uses 12h with Arabic AM/PM marker', () {
      expect(Formatters.time(DateTime(2026, 11, 9, 17, 5)), '05:05 م');
      expect(Formatters.time(DateTime(2026, 11, 9, 0, 30)), '12:30 ص');
      expect(Formatters.date(DateTime(2026, 1, 9)), '2026/01/09');
      AppSettings.instance.debugSet(language: AppLanguage.english);
      expect(Formatters.time(DateTime(2026, 11, 9, 17, 5)), '05:05 PM');
      expect(Formatters.amPmAr(DateTime(2026, 11, 9, 17, 5)), 'م');
    });
  });

  group('CsvExporter', () {
    test('adds BOM, escapes quotes/commas and blocks formula injection', () {
      final csv = CsvExporter.toCsv([
        ['الاسم', 'ملاحظة'],
        ['=SUM(A1)', 'قيمة, مع "فاصلة"'],
      ]);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains("'=SUM(A1)"));
      expect(csv, contains('"قيمة, مع ""فاصلة"""'));
    });
  });
}
