import '../core/app_constants.dart';
import '../core/business_config.dart';

/// رابط صفحة التقييم الدائمة (Firebase Hosting).
const ratingPageUrl = BusinessConfig.ratingPage;

/// رابط التقييم مع بيانات الطلب: الفرع، الطلب، الهاتف، السيارات، الموظف.
String ratingLink({
  required String branchId,
  required String orderId,
  required String phone,
  required List<String> carNumbers,
  required String employeeName,
}) {
  return Uri.parse(ratingPageUrl)
      .replace(
        queryParameters: {
          'b': branchId,
          if (orderId.isNotEmpty) 'o': orderId,
          'p': phone,
          'c': carNumbers.where((c) => c.trim().isNotEmpty).join('، '),
          if (employeeName.isNotEmpty) 'e': employeeName,
        },
      )
      .toString();
}

/// رسالة الشكر الختامية مع طلب حفظ الرقم ورابط التقييم.
String thankYouMessage({
  required String branchId,
  required String orderId,
  required String phone,
  required List<String> carNumbers,
  required String employeeName,
}) {
  final cars = carNumbers.where((c) => c.trim().isNotEmpty).join('، ');
  final link = ratingLink(
    branchId: branchId,
    orderId: orderId,
    phone: phone,
    carNumbers: carNumbers,
    employeeName: employeeName,
  );
  return [
    'شكراً لاختياركم *${BusinessInfo.nameEn} - ${BusinessInfo.activityArFor(branchId)}* 🚗✨',
    'سعدنا بخدمة سيارتكم اليوم: *( $cars )*، ونتمنى أن تكون الخدمة قد نالت رضاكم.',
    '',
    '📲 *تنبيه مهم:* يرجى حفظ رقمنا لديكم في جهات الاتصال لتصلكم أحدث العروض والخصومات '
        'عبر الواتساب، أو للتواصل معنا في الخاص لأي مساعدة.',
    '',
    '⭐ *رأيكم يهمنا!* قيّم مستوى الخدمة بضغطة واحدة عبر الرابط التالي:',
    link,
  ].join('\n');
}
