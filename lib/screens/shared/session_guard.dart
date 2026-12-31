import 'dart:async';

import '../../core/app_settings.dart';
import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../services/loyalty_service.dart';
import '../../services/push_service.dart';
import '../pin_login_screen.dart';

/// يراقب حساب المستخدم أثناء الجلسة: إذا حذفه الأدمن أو أوقفه أو غيّر
/// صلاحيته/فرعه يتم إخراجه تلقائياً إلى شاشة الـ PIN.
class SessionGuard {
  SessionGuard({required this.user, required this.onInvalid});

  final UserModel user;
  final ValueChanged<String> onInvalid;
  StreamSubscription<Object?>? _subscription;
  StreamSubscription<bool>? _session;
  bool _fired = false;

  void start() {
    _session = LoyaltyService.instance.streamSessionEnded().listen((ended) {
      if (_fired || !ended) return;
      _invalidate(
        tr(
          'أنهت الإدارة الدخول من هذا الجهاز.',
          'The administration ended the session on this device.',
        ),
      );
    }, onError: (Object error) => debugPrint('SessionGuard device error: $error'));
    _subscription = FirestoreService.instance.userDocumentStream(user.id).listen((snapshot) {
      if (_fired) return;
      if (!snapshot.exists) {
        // لا نعتمد على الذاكرة المؤقتة عند غياب المستند (قد يكون الجهاز غير متصل).
        if (snapshot.metadata.isFromCache) return;
        _invalidate(tr('تم حذف حسابك من النظام.', 'Your account has been deleted.'));
        return;
      }
      final current = UserModel.fromFirestore(snapshot);
      if (!current.isActive) {
        _invalidate(
          tr(
            'تم إيقاف حسابك. راجع الإدارة.',
            'Your account has been deactivated. Contact the administration.',
          ),
        );
      } else if (current.role != user.role || current.branch != user.branch) {
        _invalidate(
          tr(
            'تم تعديل صلاحيتك أو فرعك. الرجاء تسجيل الدخول من جديد.',
            'Your role or branch changed. Please log in again.',
          ),
        );
      }
    }, onError: (Object error) => debugPrint('SessionGuard error: $error'));
  }

  void _invalidate(String message) {
    _fired = true;
    onInvalid(message);
  }

  void dispose() {
    _subscription?.cancel();
    _session?.cancel();
  }
}

/// تسجيل الخروج والعودة لشاشة الـ PIN مع مسح كل الشاشات السابقة.
void logoutToPinScreen(BuildContext context, {String? message}) {
  PushService.unregister();
  Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => PinLoginScreen(message: message)),
    (_) => false,
  );
}
