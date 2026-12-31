import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../models/order_model.dart';
import '../services/thank_you_message.dart';
import '../services/whatsapp_sender.dart';
import 'dialogs.dart';

/// بعد إغلاق الطلب: عرض رسالة الشكر والتقييم وإرسالها للعميل عبر واتساب.
Future<void> offerThankYouMessage(BuildContext context, OrderModel order) async {
  final message = thankYouMessage(
    branchId: order.branchId,
    orderId: order.id,
    phone: order.customerPhone,
    carNumbers: [for (final car in order.cars) car.carDisplay],
    employeeName: order.createdByName,
  );
  final send = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.star_rate_rounded, color: AppColors.gold, size: 42),
      title: Text(tr('رسالة الشكر والتقييم', 'Thank-you & rating message')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.emerald.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.emerald.withValues(alpha: 0.35)),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(message, style: const TextStyle(height: 1.6)),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('تخطي', 'Skip'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton.icon(
          key: const ValueKey('send_thank_you'),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.send),
          label: Text(tr('إرسال عبر واتساب', 'Send on WhatsApp')),
        ),
      ],
    ),
  );
  if (send != true || !context.mounted) return;
  final result = await WhatsAppSender.instance.openChat(phone: order.customerPhone, text: message);
  if (!result.success && context.mounted) {
    showAppSnack(context, result.error ?? '', type: SnackType.error);
  }
}
