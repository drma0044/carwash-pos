import 'dart:async';

import '../core/app_settings.dart';
import 'package:flutter/material.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import '../services/app_bootstrap.dart';
import '../widgets/app_logo.dart';
import 'pin_login_screen.dart';

enum _BootStage { loading, firebaseError }

/// شاشة البداية: تهيئة Firebase ثم شاشة الـ PIN.
class BootstrapScreen extends StatefulWidget {
  const BootstrapScreen({super.key});

  @override
  State<BootstrapScreen> createState() => _BootstrapScreenState();
}

class _BootstrapScreenState extends State<BootstrapScreen> with TickerProviderStateMixin {
  _BootStage _stage = _BootStage.loading;
  String _status = tr('جاري تهيئة النظام...', 'Starting up...');
  String? _error;

  /// دخول الشعار: تكبير من الصغير مع ظهور تدريجي.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  /// زوم بطيء متواصل أثناء التحميل.
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  /// لمعة ذهبية تمر على الشعار.
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// الخروج: تكبير أخير مع تلاشي ثم الانتقال لشاشة الدخول.
  late final AnimationController _outro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  /// تظهر رسالة الحالة فقط إذا طال التحميل (إنترنت بطيء).
  bool _showStatus = false;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    _intro.forward().whenComplete(() {
      if (mounted && _stage == _BootStage.loading) _breath.repeat(reverse: true);
    });
    _shine.repeat();
    _start();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _intro.dispose();
    _breath.dispose();
    _shine.dispose();
    _outro.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    _statusTimer?.cancel();
    _statusTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showStatus = true);
    });
    setState(() {
      _stage = _BootStage.loading;
      _error = null;
      _showStatus = false;
      _status = tr('جاري الاتصال بـ Firebase...', 'Connecting to Firebase...');
    });
    if (_intro.isCompleted && !_breath.isAnimating) _breath.repeat(reverse: true);

    try {
      await AppBootstrap.initializeFirebase();
    } catch (e) {
      _fail(_BootStage.firebaseError, e.toString());
      return;
    }

    // ننتظر اكتمال حركة الدخول حتى لا تُقطع، ثم حركة الخروج
    await _intro.forward().orCancel.catchError((_) {});
    if (!mounted) return;
    _statusTimer?.cancel();
    _breath.stop();
    await _outro.forward().orCancel.catchError((_) {});
    _goToLogin();
  }

  void _fail(_BootStage stage, String error) {
    if (!mounted) return;
    _statusTimer?.cancel();
    _breath.stop();
    _breath.animateTo(0, duration: const Duration(milliseconds: 300));
    setState(() {
      _stage = stage;
      _error = error;
    });
  }

  void _goToLogin() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, _, _) => const PinLoginScreen(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loading = _stage == _BootStage.loading;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AnimatedBuilder(
                animation: Listenable.merge([_intro, _breath, _outro]),
                builder: (context, child) {
                  final outro = Curves.easeInCubic.transform(_outro.value);
                  return Opacity(opacity: 1 - outro, child: child);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _animatedLogo(),
                    const SizedBox(height: 22),
                    _fadeIn(
                      start: 0.45,
                      child: Text(
                        BusinessInfo.nameEn,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: AppColors.brand,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _fadeIn(
                      start: 0.6,
                      child: Text(
                        BusinessInfo.activity,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 15,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),
                    if (loading)
                      SizedBox(
                        height: 24,
                        child: AnimatedOpacity(
                          opacity: _showStatus ? 1 : 0,
                          duration: const Duration(milliseconds: 600),
                          child: Text(
                            _status,
                            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      _firebaseError(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// الشعار مع: تكبير الدخول ← زوم متنفس أثناء التحميل ← تكبير الخروج، ولمعة ذهبية وهالة خلفه.
  Widget _animatedLogo() {
    return AnimatedBuilder(
      animation: Listenable.merge([_intro, _breath, _shine, _outro]),
      builder: (context, child) {
        final intro = Curves.easeOutBack.transform(_intro.value);
        final breath = Curves.easeInOut.transform(_breath.value);
        final outro = Curves.easeInCubic.transform(_outro.value);
        final scale = (0.55 + 0.45 * intro) * (1 + 0.07 * breath) * (1 + 0.35 * outro);
        final opacity = Curves.easeOut.transform(_intro.value.clamp(0.0, 0.6) / 0.6);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // هالة ذهبية ناعمة
                Container(
                  width: 300,
                  height: 150,
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        AppColors.logo.withValues(alpha: 0.10 + 0.10 * breath),
                        AppColors.logo.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (bounds) {
                    // اللمعة تتحرك من اليسار لليمين ثم تنتظر قليلاً قبل التكرار
                    final t = _shine.value * 1.6 - 0.3;
                    return LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0.75),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: [t - 0.12, t, t + 0.12].map((v) => v.clamp(0.0, 1.0)).toList(),
                    ).createShader(bounds);
                  },
                  child: child,
                ),
              ],
            ),
          ),
        );
      },
      child: const AppLogo(size: 120),
    );
  }

  /// ظهور تدريجي مع انزلاق بسيط للأعلى بدءاً من نسبة [start] من حركة الدخول.
  Widget _fadeIn({required double start, required Widget child}) {
    final curve = CurvedAnimation(
      parent: _intro,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(curve),
        child: child,
      ),
    );
  }

  Widget _firebaseError() {
    return _ErrorPanel(
      title: tr('لم يتم ربط التطبيق بـ Firebase', 'The app is not connected to Firebase'),
      message: tr(
        'نفّذ الأمر التالي داخل مجلد المشروع ثم أعد تشغيل التطبيق:\n'
            'flutterfire configure --platforms=android\n\n'
            'وتأكد من إنشاء قاعدة Cloud Firestore.',
        'Run this command in the project folder, then restart the app:\nflutterfire configure --platforms=android\n\nAlso make sure a Cloud Firestore database exists.',
      ),
      details: _error,
      actions: [
        FilledButton.icon(
          onPressed: _start,
          icon: const Icon(Icons.refresh),
          label: Text(tr('إعادة المحاولة', 'Try again')),
        ),
      ],
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({
    required this.title,
    required this.message,
    required this.actions,
    this.details,
  });

  final String title;
  final String message;
  final String? details;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.cloud_off, color: AppColors.danger, size: 44),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          SelectableText(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, height: 1.6),
          ),
          if (details != null) ...[
            const SizedBox(height: 10),
            SelectableText(
              details!,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 18),
          ...actions,
        ],
      ),
    );
  }
}
