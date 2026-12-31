import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';

/// حوار تحميل غير قابل للإغلاق مع نص خطوة قابل للتحديث.
class ProgressDialog {
  ProgressDialog._(this._navigator, this._message);

  final NavigatorState _navigator;
  final ValueNotifier<String> _message;
  bool _closed = false;

  static ProgressDialog show(BuildContext context, String message) {
    final navigator = Navigator.of(context, rootNavigator: true);
    final notifier = ValueNotifier<String>(message);
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: notifier,
                  builder: (_, value, _) =>
                      Text(value, style: TextStyle(fontSize: 16, color: AppColors.textPrimary)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ProgressDialog._(navigator, notifier);
  }

  void update(String message) {
    if (!_closed) _message.value = message;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _navigator.pop();
  }
}

/// حوار تأكيد. يعيد true عند الموافقة.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmText,
  String? cancelText,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: destructive
          ? Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 44)
          : null,
      title: Text(title, textAlign: destructive ? TextAlign.center : null),
      content: Text(message, textAlign: destructive ? TextAlign.center : null),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            cancelText ?? tr('إلغاء', 'Cancel'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmText ?? tr('تأكيد', 'Confirm')),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// حوار رسالة بسيط.
Future<void> showMessageDialog(
  BuildContext context, {
  required String title,
  required String message,
  IconData icon = Icons.info_outline,
  Color? color,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(icon, color: color ?? AppColors.gold, size: 40),
      title: Text(title, textAlign: TextAlign.center),
      content: Text(message, textAlign: TextAlign.center),
      actions: [
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('حسناً', 'OK'))),
      ],
    ),
  );
}

enum SnackType { info, success, error }

void showAppSnack(BuildContext context, String message, {SnackType type = SnackType.info}) {
  final (icon, color) = switch (type) {
    SnackType.success => (Icons.check_circle, AppColors.emerald),
    SnackType.error => (Icons.error, AppColors.danger),
    SnackType.info => (Icons.info, AppColors.gold),
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: Duration(seconds: type == SnackType.error ? 6 : 4),
        content: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}
