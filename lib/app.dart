import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_settings.dart';
import 'core/app_theme.dart';
import 'screens/bootstrap_screen.dart';

class CarwashPosApp extends StatefulWidget {
  const CarwashPosApp({super.key});

  @override
  State<CarwashPosApp> createState() => _CarwashPosAppState();
}

class _CarwashPosAppState extends State<CarwashPosApp> with WidgetsBindingObserver {
  final _settings = AppSettings.instance;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  /// مظهر النظام: يتغير التطبيق فوراً عند تغيير وضع الهاتف.
  @override
  void didChangePlatformBrightness() => _settings.onPlatformBrightnessChanged();

  /// عند تغيير اللغة أو المظهر: نعيد بناء كل الشاشات المفتوحة (مع الحفاظ على الجلسة)
  /// لأن النصوص والألوان تُقرأ من الإعدادات أثناء البناء.
  void _onSettingsChanged() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void rebuild(Element element) {
        element.markNeedsBuild();
        element.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Carwash POS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.current(),
      locale: _settings.locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const BootstrapScreen(),
    );
  }
}
