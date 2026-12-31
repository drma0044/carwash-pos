// getToken يبقى مستخدماً لأن الخادم يرسل بالرمز (token) عبر FCM HTTP v1.
// ignore_for_file: deprecated_member_use
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'loyalty_service.dart';

/// إشعارات الموظفين خارج التطبيق (FCM). داخل التطبيق يعرضها `LoyaltySession` من Firestore.
class PushService {
  PushService._();

  static bool _listening = false;

  /// يسجل هذا الجهاز بعد الدخول. لا يعطل التطبيق إذا رُفض الإذن أو تعذر الاتصال.
  static Future<void> register() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null) await LoyaltyService.instance.savePushToken(token);
      if (!_listening) {
        _listening = true;
        messaging.onTokenRefresh.listen(
          (token) => LoyaltyService.instance.savePushToken(token).catchError(_log),
        );
      }
    } catch (e) {
      _log(e);
    }
  }

  /// عند الخروج: لا تصل أسماء العملاء وأرقامهم لجهاز بلا مستخدم.
  static Future<void> unregister() => LoyaltyService.instance.savePushToken(null).catchError(_log);

  static void _log(Object error) => debugPrint('Push: $error');
}
