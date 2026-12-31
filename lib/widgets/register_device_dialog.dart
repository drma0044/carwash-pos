import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../models/staff_phone_model.dart';

/// يعرض بيانات الهاتف قبل تسجيله باسم العامل. يعيد true عند الموافقة.
class RegisterDeviceDialog extends StatelessWidget {
  const RegisterDeviceDialog({super.key, required this.phone, required this.userName});

  final PhoneInfo phone;
  final String userName;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      icon: Icon(Icons.phonelink_lock_outlined, color: AppColors.gold, size: 40),
      title: Text(tr('تسجيل هذا الجهاز', 'Register this device'), textAlign: TextAlign.center),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(Icons.person_outline, tr('المستخدم', 'User'), userName),
            _row(Icons.phone_android, tr('الجهاز', 'Device'), phone.model, ltr: true),
            _row(Icons.android, tr('النظام', 'System'), phone.os, ltr: true),
            const SizedBox(height: 14),
            Text(
              tr(
                'بعد الموافقة لن يعمل رمزك إلا على هذا الجهاز. لتغييره لاحقاً راجع الإدارة.',
                'After you approve, your PIN works on this device only. To change it later, contact the administration.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('رفض', 'Decline'), style: TextStyle(color: AppColors.danger)),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('موافق', 'Approve')),
        ),
      ],
    ),
  );

  Widget _row(IconData icon, String label, String value, {bool ltr = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppColors.textMuted),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: AppColors.textSecondary)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            // طرف السطر حسب لغة الواجهة، لا حسب اتجاه نص القيمة
            textAlign: AppSettings.instance.language == AppLanguage.arabic
                ? TextAlign.left
                : TextAlign.right,
            textDirection: ltr ? TextDirection.ltr : null,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
