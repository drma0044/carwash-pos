import 'dart:async';
import '../core/app_settings.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_constants.dart';
import '../core/app_exception.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/user_model.dart';
import '../services/firestore_service.dart';
import '../services/loyalty_service.dart';
import '../services/phone_identity.dart';
import '../widgets/app_logo.dart';
import '../widgets/pin_pad.dart';
import '../widgets/register_device_dialog.dart';
import 'admin/admin_dashboard_screen.dart';
import 'employee/employee_pos_screen.dart';

/// شاشة الدخول برمز PIN من 4 أرقام مع التوجيه التلقائي حسب الصلاحية:
/// - موظف ← واجهة الموظف (POS) مقيدة بفرعه.
/// - أدمن ← لوحة تحكم الأدمن.
class PinLoginScreen extends StatefulWidget {
  const PinLoginScreen({super.key, this.message});

  /// رسالة اختيارية تظهر عند فتح الشاشة (مثل سبب تسجيل الخروج).
  final String? message;

  @override
  State<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends State<PinLoginScreen> with SingleTickerProviderStateMixin {
  String _pin = '';
  bool _loading = false;
  String? _error;
  String? _info;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  Timer? _lockTimer;
  late final AnimationController _shake;

  bool get _isLocked => _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  int get _lockSecondsLeft => _lockedUntil == null
      ? 0
      : math.max(0, _lockedUntil!.difference(DateTime.now()).inSeconds + 1);

  @override
  void initState() {
    super.initState();
    _info = widget.message;
    _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _shake.dispose();
    super.dispose();
  }

  void _onDigit(String digit) {
    if (_loading || _isLocked || _pin.length >= AppDefaults.pinLength) return;
    setState(() {
      _pin += digit;
      _error = null;
      _info = null;
    });
    if (_pin.length == AppDefaults.pinLength) _submit();
  }

  void _onBackspace() {
    if (_loading || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _onClear() {
    if (_loading) return;
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  Future<void> _submit({bool registerDevice = false}) async {
    setState(() => _loading = true);
    try {
      final user = await LoyaltyService.instance.loginWithPin(_pin, registerDevice: registerDevice);
      // تجهيز البيانات الأساسية من جلسة الأدمن فقط، ولا يؤخر الدخول
      if (user.isAdmin) {
        FirestoreService.instance.ensureSeedData().catchError((Object e) => debugPrint('Seed: $e'));
      }
      if (!mounted) return;
      _failedAttempts = 0;
      _openHome(user);
    } on LoyaltyException catch (e) {
      if (!mounted) return;
      switch (e.code) {
        case 'register_device':
          final approved = await _askRegister(e);
          if (!mounted) return;
          if (approved) {
            await _submit(registerDevice: true);
          } else {
            setState(() {
              _loading = false;
              _pin = '';
              _info = tr(
                'لم يُسجَّل الجهاز ولم يتم الدخول.',
                'Device not registered. Not logged in.',
              );
            });
          }
        case 'invalid_pin':
          _failedAttempts++;
          if (_failedAttempts >= AppDefaults.maxLoginAttempts) {
            _startLock();
            _fail(
              tr(
                'تم إيقاف المحاولة مؤقتاً بسبب تكرار الرمز الخاطئ.',
                'Too many wrong attempts. Login is temporarily locked.',
              ),
            );
          } else {
            final left = AppDefaults.maxLoginAttempts - _failedAttempts;
            _fail(
              tr('رمز الدخول غير صحيح (متبقي $left محاولات)', 'Wrong PIN ($left attempts left)'),
            );
          }
        default:
          _fail(e.message);
      }
    } catch (e) {
      if (!mounted) return;
      _fail(describeError(e));
    }
  }

  /// أول دخول للعامل: يوافق على أن يصبح هذا الهاتف هاتفه الوحيد، أو يرفض.
  Future<bool> _askRegister(LoyaltyException request) async {
    final phone = await PhoneIdentity.load();
    if (!mounted) return false;
    final name = (request.data['user_name'] ?? '').toString();
    final nameEn = (request.data['user_name_en'] ?? '').toString();
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => RegisterDeviceDialog(
            phone: phone,
            userName: tr(name, nameEn.trim().isEmpty ? name : nameEn),
          ),
        ) ??
        false;
  }

  void _fail(String message) {
    setState(() {
      _loading = false;
      _error = message;
      _pin = '';
    });
    HapticFeedback.heavyImpact();
    _shake.forward(from: 0);
  }

  void _startLock() {
    _failedAttempts = 0;
    _lockedUntil = DateTime.now().add(AppDefaults.loginLockDuration);
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (!_isLocked) {
        timer.cancel();
        setState(() {
          _lockedUntil = null;
          _error = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  void _openHome(UserModel user) {
    final Widget home;
    if (user.isAdmin) {
      home = AdminDashboardScreen(user: user);
    } else {
      // فرع الجهاز (من الإعدادات) أولاً، ثم فرع الموظف المسجل
      final branch =
          Branch.tryParse(AppSettings.instance.branchId) ??
          Branch.tryParse(user.branch) ??
          Branch.only;
      if (branch == null) {
        _fail(
          tr(
            'لم يتم تحديد فرع لهذا الموظف. راجع الإدارة.',
            'No branch is assigned to this employee. Contact the administration.',
          ),
        );
        return;
      }
      home = EmployeePosScreen(user: user, branchId: branch.id);
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => home));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onBackspace();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character != null) {
      final digit = Formatters.normalizeDigits(character);
      if (RegExp(r'^\d$').hasMatch(digit)) {
        _onDigit(digit);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final locked = _isLocked;
    return Scaffold(
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.black,
                AppColors.emeraldDeep.withValues(alpha: 0.6),
                AppColors.black,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppLogo(size: 108),
                      const SizedBox(height: 12),
                      Text(
                        BusinessInfo.nameEn,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppColors.brand,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        BusinessInfo.activity,
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
                      ),
                      const SizedBox(height: 30),
                      Text(
                        tr('أدخل رمز الدخول', 'Enter your PIN'),
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 18),
                      AnimatedBuilder(
                        animation: _shake,
                        builder: (context, child) {
                          final t = _shake.value;
                          final dx = math.sin(t * math.pi * 6) * 12 * (1 - t);
                          return Transform.translate(offset: Offset(dx, 0), child: child);
                        },
                        child: PinDots(
                          length: AppDefaults.pinLength,
                          filled: _pin.length,
                          hasError: _error != null,
                        ),
                      ),
                      SizedBox(height: 58, child: Center(child: _statusLine(locked))),
                      PinPad(
                        enabled: !_loading && !locked,
                        onDigit: _onDigit,
                        onBackspace: _onBackspace,
                        onClear: _onClear,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        tr(
                          '${BusinessInfo.commercialRegistrationLabel} : ${BusinessInfo.commercialRegistration}',
                          'CR: ${BusinessInfo.commercialRegistration}',
                        ),
                        style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusLine(bool locked) {
    if (_loading) {
      return const SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(strokeWidth: 3),
      );
    }
    if (locked) {
      return Text(
        tr('أعد المحاولة بعد $_lockSecondsLeft ثانية', 'Try again in $_lockSecondsLeft seconds'),
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700),
      );
    }
    if (_error != null) {
      return Text(
        _error!,
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
      );
    }
    if (_info != null) {
      return Text(
        _info!,
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.goldLight),
      );
    }
    return const SizedBox.shrink();
  }
}
