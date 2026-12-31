import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/input_formatters.dart';
import '../models/order_model.dart';

/// تعديل خصم الطلب الحالي فقط. يعيد الخصم الجديد أو null عند الإلغاء.
Future<Discount?> showOrderDiscountDialog(
  BuildContext context, {
  required Discount current,
  required double subtotal,
}) {
  return showDialog<Discount>(
    context: context,
    builder: (_) => _DiscountDialog(current: current, subtotal: subtotal),
  );
}

/// تعديل ضريبة الطلب الحالي فقط. يعيد النسبة الجديدة أو null عند الإلغاء.
Future<double?> showOrderTaxDialog(BuildContext context, {required double current}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _TaxDialog(current: current),
  );
}

String _plain(double value) => value <= 0 ? '' : Formatters.percent(value).replaceAll('%', '');

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog({required this.current, required this.subtotal});

  final Discount current;
  final double subtotal;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late final _controller = TextEditingController(text: _plain(widget.current.value));
  late DiscountType _type = widget.current.type;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Discount get _value => Discount(
    _type,
    Formatters.parseAmount(_controller.text.isEmpty ? '0' : _controller.text) ?? -1,
  );

  void _save() {
    final discount = _value;
    if (discount.value < 0) {
      setState(() => _error = tr('أدخل قيمة صحيحة', 'Enter a valid value'));
      return;
    }
    if (_type == DiscountType.percent && discount.value > 100) {
      setState(() => _error = tr('النسبة يجب ألا تتجاوز 100%', 'Must not exceed 100%'));
      return;
    }
    if (_type == DiscountType.amount && discount.value > widget.subtotal) {
      setState(() => _error = tr('الخصم أكبر من المجموع', 'Discount is more than the subtotal'));
      return;
    }
    Navigator.of(context).pop(discount);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _value.value >= 0 ? _value.amountFor(widget.subtotal) : 0.0;
    return AlertDialog(
      icon: Icon(Icons.discount_outlined, color: AppColors.gold, size: 34),
      title: Text(tr('خصم هذا الطلب', 'Discount for this order')),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<DiscountType>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: DiscountType.percent, label: Text(tr('نسبة %', 'Percent %'))),
                ButtonSegment(
                  value: DiscountType.amount,
                  label: Text(tr('مبلغ ر.ع', 'Amount R.O')),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (selection) => setState(() {
                _type = selection.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('order_discount_field'),
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              inputFormatters: [AmountInputFormatter()],
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                hintText: '0',
                suffixText: _type.label,
                errorText: _error,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                'قيمة الخصم: ${Formatters.ltr(Formatters.money(preview))} — لهذا الطلب فقط.',
                'Discount value: ${Formatters.money(preview)} — this order only.',
              ),
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton(onPressed: _save, child: Text(tr('تطبيق', 'Apply'))),
      ],
    );
  }
}

class _TaxDialog extends StatefulWidget {
  const _TaxDialog({required this.current});

  final double current;

  @override
  State<_TaxDialog> createState() => _TaxDialogState();
}

class _TaxDialogState extends State<_TaxDialog> {
  late final _controller = TextEditingController(text: _plain(widget.current));
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = Formatters.parseAmount(_controller.text.isEmpty ? '0' : _controller.text);
    if (value == null || value < 0 || value > 100) {
      setState(() => _error = tr('أدخل نسبة بين 0 و 100', 'Enter a rate between 0 and 100'));
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: Icon(Icons.percent, color: AppColors.gold, size: 34),
      title: Text(tr('ضريبة هذا الطلب', 'Tax for this order')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('order_tax_field'),
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              inputFormatters: [AmountInputFormatter()],
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(hintText: '0', suffixText: '%', errorText: _error),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                'تُطبق على هذا الطلب فقط. النسبة الافتراضية تُعدّل من الإعدادات.',
                'Applies to this order only. The default rate is set in Settings.',
              ),
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton(onPressed: _save, child: Text(tr('تطبيق', 'Apply'))),
      ],
    );
  }
}
