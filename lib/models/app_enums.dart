/// القيم الثابتة المخزنة في Firestore مع تسمياتها (عربي/إنجليزي).
library;

import '../core/app_settings.dart';

enum UserRole {
  admin('admin', 'أدمن', 'Admin'),
  employee('employee', 'موظف', 'Employee');

  const UserRole(this.value, this.labelAr, this.labelEn);

  final String value;
  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);

  static UserRole fromValue(Object? value) => value == admin.value ? admin : employee;
}

enum VehicleType {
  saloon('saloon', 'سيارة صالون', 'Small car (Saloon)', 'صالون', 'Small car'),
  pickup4x4(
    'pickup_4x4',
    'سيارة بيكب فورويل 4/4',
    'Large car (4x4 / SUV)',
    'بيكب فورويل 4/4',
    'Large car',
  );

  const VehicleType(this.value, this.labelAr, this.labelEn, this.shortAr, this.shortEn);

  final String value;

  /// الاسم العربي الثابت (يُستخدم في فاتورة الـ PDF).
  final String labelAr;
  final String labelEn;
  final String shortAr;
  final String shortEn;

  String get label => tr(labelAr, labelEn);
  String get shortLabel => tr(shortAr, shortEn);

  static VehicleType fromValue(Object? value) => value == pickup4x4.value ? pickup4x4 : saloon;
}

enum PaymentMethod {
  cash('cash', 'كاش', 'Cash'),
  visa('visa', 'فيزا', 'Visa');

  const PaymentMethod(this.value, this.labelAr, this.labelEn);

  final String value;
  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);

  static PaymentMethod fromValue(Object? value) => value == visa.value ? visa : cash;
}

/// حالة إرسال الفاتورة عبر واتساب.
enum WhatsAppStatus {
  pending('pending', 'بانتظار الإرسال', 'Pending'),
  sent('sent', 'تم الإرسال', 'Sent'),
  failed('failed', 'فشل الإرسال', 'Failed'),

  /// لم يُطلب الإرسال عند الدفع (يمكن الإرسال لاحقاً).
  skipped('skipped', 'لم تُرسل', 'Not sent');

  const WhatsAppStatus(this.value, this.labelAr, this.labelEn);

  final String value;
  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);

  static WhatsAppStatus fromValue(Object? value) {
    for (final status in values) {
      if (status.value == value) return status;
    }
    return pending;
  }
}
