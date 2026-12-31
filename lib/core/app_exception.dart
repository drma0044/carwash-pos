import 'dart:async';

import 'app_settings.dart';
import 'package:firebase_core/firebase_core.dart';

/// خطأ منطقي برسالة عربية جاهزة للعرض للمستخدم.
class AppException implements Exception {
  const AppException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// تحويل أي خطأ إلى رسالة عربية مفهومة للمستخدم.
String describeError(Object error) {
  if (error is AppException) return error.message;

  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return tr(
          'ليست لديك صلاحية لهذه العملية. سجّل الخروج ثم ادخل من جديد، أو راجع الإدارة.',
          'You do not have permission for this. Log out and in again, or contact the administration.',
        );
      case 'unavailable':
        return tr(
          'تعذر الاتصال بالخادم. تحقق من اتصال الإنترنت ثم أعد المحاولة.',
          'Could not reach the server. Check your internet connection and try again.',
        );
      case 'deadline-exceeded':
        return tr(
          'انتهت مهلة الاتصال بالخادم. أعد المحاولة.',
          'The server took too long to respond. Please try again.',
        );
      case 'not-found':
        return tr(
          'العنصر المطلوب غير موجود في قاعدة البيانات.',
          'The requested item was not found in the database.',
        );
      case 'aborted':
        return tr(
          'تعارضت العملية مع عملية أخرى في نفس اللحظة. أعد المحاولة.',
          'The operation conflicted with another one. Please try again.',
        );
      case 'failed-precondition':
        return tr(
          'تعذر تنفيذ العملية: ${error.message ?? error.code}',
          'Operation failed: ${error.message ?? error.code}',
        );
      case 'operation-not-allowed':
        return tr(
          'الدخول المجهول (Anonymous) غير مفعّل في Firebase Authentication.',
          'Anonymous sign-in is not enabled in Firebase Authentication.',
        );
      case 'network-request-failed':
        return tr('لا يوجد اتصال بالإنترنت.', 'No internet connection.');
      default:
        return tr(
          'خطأ من Firebase (${error.code}): ${error.message ?? ''}',
          'Firebase error (${error.code}): ${error.message ?? ''}',
        );
    }
  }

  if (error is TimeoutException) {
    return tr(
      'انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.',
      'Connection timed out. Check the internet and try again.',
    );
  }

  return error.toString();
}
