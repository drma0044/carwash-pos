import 'package:flutter/material.dart';
import '../core/app_settings.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';

/// لوحة أرقام احترافية لإدخال رمز PIN.
/// تبقى بترتيب الهاتف المعتاد (1 2 3 من اليسار) حتى داخل الواجهة العربية.
class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    this.enabled = true,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in rows)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [for (final digit in row) _DigitKey(digit, onDigit, enabled)],
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ActionKey(
                icon: Icons.close_rounded,
                tooltip: tr('مسح الكل', 'Clear all'),
                onTap: enabled ? onClear : null,
              ),
              _DigitKey('0', onDigit, enabled),
              _ActionKey(
                icon: Icons.backspace_outlined,
                tooltip: tr('حذف', 'Delete'),
                onTap: enabled ? onBackspace : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DigitKey extends StatelessWidget {
  const _DigitKey(this.digit, this.onDigit, this.enabled);

  final String digit;
  final ValueChanged<String> onDigit;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: AppColors.surfaceHigh,
        shape: CircleBorder(side: BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('pin_key_$digit'),
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onDigit(digit);
                }
              : null,
          splashColor: AppColors.gold.withValues(alpha: 0.25),
          child: SizedBox(
            width: 74,
            height: 74,
            child: Center(
              child: Text(
                digit,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: enabled ? AppColors.textPrimary : AppColors.textMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionKey extends StatelessWidget {
  const _ActionKey({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 74,
            height: 74,
            child: Icon(
              icon,
              size: 28,
              color: onTap == null ? AppColors.textMuted : AppColors.gold,
            ),
          ),
        ),
      ),
    );
  }
}

/// مؤشرات الأرقام المدخلة (4 نقاط).
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.length, required this.filled, this.hasError = false});

  final int length;
  final int filled;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(length, (index) {
          final isFilled = index < filled;
          final color = hasError ? AppColors.danger : AppColors.gold;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.symmetric(horizontal: 10),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isFilled ? color : Colors.transparent,
              border: Border.all(color: isFilled ? color : AppColors.textMuted, width: 2),
            ),
          );
        }),
      ),
    );
  }
}
