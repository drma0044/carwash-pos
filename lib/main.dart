import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // التطبيق يعمل بالوضع العمودي فقط
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // اللغة والمظهر المحفوظان على الجهاز (الافتراضي: الإنجليزية + الفاتح)
  await AppSettings.instance.load();
  runApp(const CarwashPosApp());
}
