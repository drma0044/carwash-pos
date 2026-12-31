import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';

/// تهيئة Firebase عند تشغيل التطبيق.
class AppBootstrap {
  AppBootstrap._();

  /// 1. تهيئة Firebase من `firebase_options.dart` (يُولد بالأمر flutterfire configure)،
  ///    أو من ملف google-services.json إذا لم تتوفر الخيارات.
  /// 2. الدخول يتم بعد إدخال الـ PIN عبر خادم الولاء (`LoyaltyService.loginWithPin`)
  ///    الذي يعيد جلسة Firebase بدور المستخدم. لا يوجد دخول مجهول.
  static Future<void> initializeFirebase() async {
    if (Firebase.apps.isEmpty) {
      FirebaseOptions? options;
      try {
        options = DefaultFirebaseOptions.currentPlatform;
      } on UnsupportedError {
        options = null;
      }
      await Firebase.initializeApp(options: options);
    }
  }
}
