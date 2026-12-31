import 'package:flutter/material.dart';

import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/app_enums.dart';
import '../../models/invoice_model.dart';
import '../../models/order_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../services/invoice_delivery_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/invoice_actions.dart';
import '../../widgets/thank_you_prompt.dart';
import 'order_form_screen.dart';

/// شاشة الدفع: اختيار السيارات المراد دفعها (كلي أو جزئي) ← طريقة الدفع ← تأكيد.
/// كل دفعة تُصدر فاتورة للسيارات المحددة فقط.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key, required this.user, required this.order});

  final UserModel user;
  final OrderModel order;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  PaymentMethod? _method;
  bool _paying = false;

  /// إرسال الفاتورة PDF عبر واتساب بعد الدفع (مغلق افتراضياً).
  bool _sendPdf = false;

  /// السيارات المحددة للدفع (افتراضياً كل غير المدفوعة = دفع كلي).
  late final Set<String> _selected = {for (final car in widget.order.unpaidCars) car.id};

  OrderModel get _order => widget.order;

  /// المبلغ المطلوب للسيارات المحددة (حصتها من الإجمالي بعد الخصم والضريبة).
  /// نفس طريقة الحساب في FirestoreService.payCars.
  double get _amountDue {
    final order = _order;
    final selected = order.unpaidCars.where((c) => _selected.contains(c.id)).toList();
    if (selected.isEmpty) return 0;
    final totals = order.totals;
    if (selected.length == order.unpaidCars.length) {
      return Formatters.roundMoney(totals.total - order.paidAmount);
    }
    final subtotal = selected.fold<double>(0, (sum, car) => sum + car.subtotal);
    if (totals.subtotal == 0) return 0;
    return Formatters.roundMoney(totals.total * subtotal / totals.subtotal);
  }

  Future<void> _pay() async {
    final method = _method;
    if (_selected.isEmpty) {
      showAppSnack(
        context,
        tr('حدد سيارة واحدة على الأقل للدفع', 'Select at least one car to pay'),
        type: SnackType.error,
      );
      return;
    }
    if (method == null) {
      showAppSnack(
        context,
        tr('اختر طريقة الدفع', 'Choose the payment method'),
        type: SnackType.error,
      );
      return;
    }
    setState(() => _paying = true);
    final progress = ProgressDialog.show(
      context,
      tr('جاري إصدار الفاتورة...', 'Issuing invoice...'),
    );

    final InvoiceModel invoice;
    final OrderModel updated;
    try {
      final result = await FirestoreService.instance.payCars(
        order: _order,
        carIds: _selected,
        paymentMethod: method,
        cashier: widget.user,
        sendOnWhatsApp: _sendPdf,
      );
      invoice = result.invoice;
      updated = result.order;
    } catch (e) {
      progress.close();
      if (!mounted) return;
      setState(() => _paying = false);
      await showMessageDialog(
        context,
        title: tr('تعذر إتمام الدفع', 'Payment failed'),
        message: describeError(e),
        icon: Icons.error_outline,
        color: AppColors.danger,
      );
      return;
    }

    if (_sendPdf) {
      final result = await InvoiceDeliveryService.instance.deliver(
        invoice,
        onStep: progress.update,
      );
      progress.close();
      if (!mounted) return;
      if (!result.success) {
        final retry = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 42),
            title: Text(
              tr('تم الدفع ولم يُفتح واتساب', 'Paid, but WhatsApp did not open'),
              textAlign: TextAlign.center,
            ),
            content: Text(
              tr(
                'تم إصدار الفاتورة ${invoice.invoiceNumber} بنجاح، لكن تعذر فتح واتساب:\n\n'
                    '${result.error}\n\nيمكنك إعادة الإرسال لاحقاً من تفاصيل الفاتورة.',
                'Invoice ${invoice.invoiceNumber} was issued, but WhatsApp could not be opened:\n\n'
                    '${result.error}\n\nYou can resend it later from the invoice details.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  tr('لاحقاً', 'Later'),
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.refresh),
                label: Text(tr('إعادة الإرسال', 'Resend')),
              ),
            ],
          ),
        );
        if (retry == true && mounted) await resendInvoice(context, invoice);
      }
    } else {
      progress.close();
    }
    if (!mounted) return;
    await _afterPayment(invoice, updated);
  }

  /// بعد الدفع: دفع جزئي ← يبقى نشطاً، دفع كامل ← بانتظار التسليم، أو اقتراح الإغلاق مباشرة
  /// إذا كانت كل السيارات قد أُشعرت بالجاهزية.
  Future<void> _afterPayment(InvoiceModel invoice, OrderModel updated) async {
    final navigator = Navigator.of(context);
    if (!updated.allPaid) {
      showAppSnack(
        context,
        tr(
          'دفع جزئي — فاتورة ${invoice.invoiceNumber}. المتبقي ${Formatters.money(updated.remainingAmount)}',
          'Partial payment — invoice ${invoice.invoiceNumber}. Remaining ${Formatters.money(updated.remainingAmount)}',
        ),
        type: SnackType.success,
      );
      navigator.pop();
      return;
    }
    if (updated.allNotified) {
      final close = await confirmDialog(
        context,
        title: tr('تم الدفع بالكامل', 'Fully paid'),
        message: tr(
          'تم دفع جميع السيارات وإشعار الزبون بجاهزيتها. هل تريد إغلاق وتسليم الطلب نهائياً الآن؟',
          'All cars are paid and the customer was notified. Close and hand over the order now?',
        ),
        confirmText: tr('إغلاق الطلب ✔️', 'Close order ✔️'),
        cancelText: tr('لاحقاً', 'Later'),
      );
      if (close && mounted) {
        try {
          await FirestoreService.instance.closeOrder(updated, user: widget.user);
          if (mounted) {
            showAppSnack(
              context,
              tr(
                'أُغلق الطلب ${updated.displayNumber} وانتقل إلى المكتملة',
                'Order ${updated.displayNumber} closed and moved to completed',
              ),
              type: SnackType.success,
            );
            // إذا أُرسلت الفاتورة PDF فرسالة الشكر والتقييم مرفقة معها مسبقاً
            if (!_sendPdf) await offerThankYouMessage(context, updated);
          }
        } catch (e) {
          if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
        }
      }
    } else {
      showAppSnack(
        context,
        tr(
          'مدفوع بالكامل — بانتظار تسليم السيارات (فاتورة ${invoice.invoiceNumber})',
          'Fully paid — awaiting car handover (invoice ${invoice.invoiceNumber})',
        ),
        type: SnackType.success,
      );
    }
    if (navigator.mounted) navigator.pop();
  }

  void _editOrder() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            OrderFormScreen(user: widget.user, branchId: _order.branchId, order: _order),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final totals = order.totals;
    final multi = order.unpaidCars.length > 1;
    final amount = _amountDue;
    return PopScope(
      canPop: !_paying,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            tr('الدفع — طلب ${order.displayNumber}', 'Payment — order ${order.displayNumber}'),
          ),
          actions: [
            TextButton.icon(
              onPressed: _paying ? null : _editOrder,
              icon: const Icon(Icons.edit_outlined),
              label: Text(tr('تعديل', 'Edit')),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  MaxWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        IconText(
                          icon: Icons.phone_iphone,
                          text: PhoneUtils.display(order.customerPhone),
                          ltr: true,
                        ),
                        const SizedBox(height: 12),
                        SectionHeader(
                          title: multi
                              ? tr('حدد السيارات المراد دفعها', 'Select the cars to pay')
                              : tr('السيارات', 'Cars'),
                          icon: Icons.directions_car,
                        ),
                        for (final car in order.cars) ...[
                          _CarPayTile(
                            car: car,
                            selectable: multi && !car.isPaid,
                            selected: car.isPaid || _selected.contains(car.id),
                            onChanged: (value) => setState(
                              () => value ? _selected.add(car.id) : _selected.remove(car.id),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 6),
                        SectionCard(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Column(
                            children: [
                              _row(tr('مجموع الطلب', 'Order subtotal'), totals.subtotal),
                              if (totals.discountAmount > 0)
                                _row(
                                  tr(
                                    'الخصم (${totals.discount.display})',
                                    'Discount (${totals.discount.display})',
                                  ),
                                  -totals.discountAmount,
                                ),
                              _row(
                                tr(
                                  'الضريبة (${Formatters.percent(totals.taxRate)})',
                                  'Tax (${Formatters.percent(totals.taxRate)})',
                                ),
                                totals.taxAmount,
                              ),
                              _row(tr('إجمالي الطلب', 'Order total'), totals.total),
                              if (order.paidAmount > 0) ...[
                                _row(tr('مدفوع سابقاً', 'Paid so far'), -order.paidAmount),
                                _row(tr('المتبقي', 'Remaining'), order.remainingAmount),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        SectionHeader(
                          title: tr('طريقة الدفع', 'Payment method'),
                          icon: Icons.account_balance_wallet,
                        ),
                        Row(
                          children: [
                            for (final method in PaymentMethod.values) ...[
                              if (method != PaymentMethod.values.first) const SizedBox(width: 12),
                              Expanded(
                                child: ChoiceCard(
                                  selected: _method == method,
                                  icon: method == PaymentMethod.cash
                                      ? Icons.payments
                                      : Icons.credit_card,
                                  title: method.label,
                                  compact: true,
                                  onTap: () => setState(() => _method = method),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceHigh,
                border: Border(top: BorderSide(color: AppColors.gold.withValues(alpha: 0.45))),
              ),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SafeArea(
                top: false,
                child: MaxWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CheckboxListTile(
                        key: const ValueKey('send_pdf_checkbox'),
                        value: _sendPdf,
                        onChanged: _paying
                            ? null
                            : (value) => setState(() => _sendPdf = value ?? false),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        secondary: Icon(Icons.picture_as_pdf_outlined, color: AppColors.emerald),
                        title: Text(
                          tr('إرسال الفاتورة PDF عبر واتساب', 'Send PDF invoice on WhatsApp'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                multi && _selected.length < order.unpaidCars.length
                                    ? tr('المطلوب (دفع جزئي)', 'Due (partial)')
                                    : tr('المبلغ المطلوب', 'Amount due'),
                                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                              ),
                              LtrText(
                                Formatters.money(amount),
                                style: TextStyle(
                                  color: AppColors.gold,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey('confirm_payment_button'),
                              onPressed: _paying || _selected.isEmpty ? null : _pay,
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                              icon: const Icon(Icons.check_circle_outline),
                              label: Text(
                                _sendPdf
                                    ? tr('تأكيد الدفع وإرسال الفاتورة', 'Confirm & send invoice')
                                    : tr('تأكيد الدفع', 'Confirm payment'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, double amount) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: AppColors.textSecondary)),
          const Spacer(),
          LtrText(
            amount < 0 ? '- ${Formatters.money(-amount)}' : Formatters.money(amount),
            style: TextStyle(color: amount < 0 ? AppColors.danger : AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// سيارة في شاشة الدفع: مربع اختيار (عند تعدد السيارات) + رقمها وفئتها وخدماتها ومبلغها.
class _CarPayTile extends StatelessWidget {
  const _CarPayTile({
    required this.car,
    required this.selectable,
    required this.selected,
    required this.onChanged,
  });

  final CarItem car;
  final bool selectable;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 14, 10),
      decoration: BoxDecoration(
        color: car.isPaid
            ? AppColors.emerald.withValues(alpha: 0.06)
            : selected
            ? AppColors.gold.withValues(alpha: 0.08)
            : AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected && !car.isPaid ? AppColors.gold : AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selectable)
            Checkbox(value: selected, onChanged: (value) => onChanged(value ?? false))
          else
            Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(
                car.isPaid ? Icons.check_circle : vehicleIconFor(car.vehicleType),
                color: car.isPaid ? AppColors.emerald : AppColors.gold,
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          car.label,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                        ),
                      ),
                      if (car.isPaid) Pill(text: tr('مدفوعة', 'Paid'), color: AppColors.emerald),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final item in car.services)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.quantity > 1
                                ? '${item.displayName} ×${item.quantity}'
                                : item.displayName,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                        LtrText(
                          Formatters.money(item.lineTotal),
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: LtrText(
                      Formatters.money(car.subtotal),
                      style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (car.isPaid && car.paidByName.isNotEmpty)
                    Text(
                      tr(
                        'دفعها: ${car.paidByName} • ${car.paymentMethod?.label ?? ''}',
                        'Paid by: ${car.paidByName} • ${car.paymentMethod?.label ?? ''}',
                      ),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
