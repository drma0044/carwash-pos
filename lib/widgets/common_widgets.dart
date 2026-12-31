import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../models/app_enums.dart';

/// نص لاتيني/رقمي (هواتف، مبالغ، أرقام فواتير) باتجاه LTR
/// حتى لا ينعكس ترتيب أجزائه داخل الواجهة العربية.
class LtrText extends StatelessWidget {
  const LtrText(this.text, {super.key, this.style, this.textAlign, this.maxLines, this.overflow});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      textDirection: TextDirection.ltr,
    );
  }
}

/// عنوان قسم مع أيقونة.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: AppColors.gold, size: 22),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// بطاقة قسم بحواف ناعمة.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: padding, child: child),
    );
  }
}

/// بطاقة إحصائية (الإجمالي، عدد الفواتير...).
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color,
    this.ltrValue = true,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final bool ltrValue;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.gold;
    final valueStyle = TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: ltrValue
                      ? LtrText(value, style: valueStyle)
                      : Text(value, style: valueStyle),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// شبكة متجاوبة لبطاقات الإحصائيات.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children, this.minTileWidth = 165});

  final List<Widget> children;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final columns = (constraints.maxWidth / minTileWidth).floor().clamp(1, 4);
        final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      },
    );
  }
}

/// شارة ملونة صغيرة.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.text, this.color, this.icon});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.emerald;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(
            text,
            style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class PaymentPill extends StatelessWidget {
  const PaymentPill(this.method, {super.key});

  final PaymentMethod method;

  @override
  Widget build(BuildContext context) {
    final isCash = method == PaymentMethod.cash;
    return Pill(
      text: method.label,
      color: isCash ? AppColors.emerald : AppColors.info,
      icon: isCash ? Icons.payments_outlined : Icons.credit_card,
    );
  }
}

class WhatsAppStatusIcon extends StatelessWidget {
  const WhatsAppStatusIcon(this.status, {super.key, this.size = 22});

  final WhatsAppStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (status) {
      WhatsAppStatus.sent => (Icons.mark_chat_read, AppColors.emerald),
      WhatsAppStatus.failed => (Icons.sms_failed, AppColors.danger),
      WhatsAppStatus.pending => (Icons.schedule_send, AppColors.warning),
      WhatsAppStatus.skipped => (Icons.speaker_notes_off_outlined, AppColors.textMuted),
    };
    return Tooltip(
      message: tr('واتساب: ${status.label}', 'WhatsApp: ${status.label}'),
      child: Icon(icon, color: color, size: size),
    );
  }
}

/// أيقونة + نص صغير.
class IconText extends StatelessWidget {
  const IconText({super.key, required this.icon, required this.text, this.ltr = false, this.color});

  final IconData icon;
  final String text;
  final bool ltr;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: color ?? AppColors.textSecondary, fontSize: 13);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color ?? AppColors.textMuted),
        const SizedBox(width: 4),
        Flexible(
          child: ltr
              ? LtrText(text, style: style, overflow: TextOverflow.ellipsis)
              : Text(text, style: style, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// حالة فارغة.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// حالة خطأ مع زر إعادة المحاولة.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.error_outline,
      message: message,
      action: onRetry == null
          ? null
          : OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(tr('إعادة المحاولة', 'Try again')),
            ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          if (message != null) ...[
            const SizedBox(height: 14),
            Text(message!, style: TextStyle(color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

/// يحد عرض المحتوى على الأجهزة اللوحية ويوسطه.
class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, required this.child, this.maxWidth = 980});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
