import 'package:flutter/material.dart';
import '../core/app_settings.dart';
import 'package:printing/printing.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/phone_utils.dart';
import '../models/app_enums.dart';
import '../core/app_exception.dart';
import '../models/invoice_model.dart';
import '../models/user_model.dart';
import '../services/firestore_service.dart';
import '../services/invoice_delivery_service.dart';
import '../services/pdf_invoice_generator.dart';
import 'common_widgets.dart';
import 'dialogs.dart';

/// إعادة توليد الـ PDF وإرساله للعميل عبر واتساب مع مؤشر تحميل.
Future<bool> resendInvoice(BuildContext context, InvoiceModel invoice) async {
  final progress = ProgressDialog.show(
    context,
    tr('جاري تجهيز الفاتورة...', 'Preparing invoice...'),
  );
  final result = await InvoiceDeliveryService.instance.deliver(invoice, onStep: progress.update);
  progress.close();
  if (!context.mounted) return result.success;
  if (result.success) {
    showAppSnack(
      context,
      tr(
        'تم فتح واتساب والفاتورة ${invoice.invoiceNumber} مرفقة — اضغط (إرسال)',
        'WhatsApp opened with invoice ${invoice.invoiceNumber} attached — tap Send',
      ),
      type: SnackType.success,
    );
  } else {
    await showMessageDialog(
      context,
      title: tr('تعذر إرسال الفاتورة', 'Could not send the invoice'),
      message: result.error ?? tr('خطأ غير معروف', 'Unknown error'),
      icon: Icons.sms_failed,
      color: AppColors.danger,
    );
  }
  return result.success;
}

/// فتح شاشة معاينة الـ PDF (طباعة / مشاركة).
Future<void> previewInvoicePdf(BuildContext context, InvoiceModel invoice) {
  return Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => InvoicePdfPreviewScreen(invoice: invoice)));
}

/// شاشة معاينة فاتورة PDF.
class InvoicePdfPreviewScreen extends StatelessWidget {
  const InvoicePdfPreviewScreen({super.key, required this.invoice});

  final InvoiceModel invoice;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr(
            'معاينة الفاتورة ${invoice.invoiceNumber}',
            'Invoice ${invoice.invoiceNumber} preview',
          ),
        ),
      ),
      body: PdfPreview(
        build: (_) => PdfInvoiceGenerator.generate(invoice),
        pdfFileName: invoice.pdfFileName,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowPrinting: true,
        allowSharing: true,
        loadingWidget: LoadingView(message: tr('جاري إنشاء الفاتورة...', 'Generating invoice...')),
      ),
    );
  }
}

/// تفاصيل الفاتورة في ورقة سفلية مع أزرار الإجراءات.
///
/// [deleteAs]: الأدمن الحالي — إذا مُرر يظهر زر حذف الفاتورة (تُنقل لسلة المحذوفات)،
/// ويُستدعى [onDeleted] بعد الحذف لتحديث القائمة.
Future<void> showInvoiceDetailsSheet(
  BuildContext context,
  InvoiceModel invoice, {
  UserModel? deleteAs,
  VoidCallback? onDeleted,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => InvoiceDetailsSheet(invoice: invoice, deleteAs: deleteAs, onDeleted: onDeleted),
  );
}

/// حذف فاتورة بعد تحذير، مع نقلها إلى سلة المحذوفات.
Future<bool> deleteInvoiceWithConfirm(
  BuildContext context,
  InvoiceModel invoice, {
  required UserModel deletedBy,
}) async {
  final confirmed = await confirmDialog(
    context,
    title: tr('حذف الفاتورة', 'Delete invoice'),
    message: tr(
      'هل تريد حذف الفاتورة ${invoice.invoiceNumber} بمبلغ ${Formatters.money(invoice.totalAmount)}؟\n\n'
          'ستُخصم من التقارير وإحصائيات العميل، وتُنقل إلى سلة المحذوفات ويمكنك استعادتها من (الإعدادات).',
      'Delete invoice ${invoice.invoiceNumber} (${Formatters.money(invoice.totalAmount)})?\n\n'
          'It will be removed from reports and customer stats, and moved to the recycle bin where you can restore it from Settings.',
    ),
    confirmText: tr('حذف', 'Delete'),
    destructive: true,
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await FirestoreService.instance.deleteInvoice(invoice, deletedBy: deletedBy.name);
    if (context.mounted) {
      showAppSnack(
        context,
        tr('تم نقل الفاتورة إلى سلة المحذوفات', 'Invoice moved to the recycle bin'),
        type: SnackType.success,
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    return false;
  }
}

class InvoiceDetailsSheet extends StatelessWidget {
  const InvoiceDetailsSheet({super.key, required this.invoice, this.deleteAs, this.onDeleted});

  final InvoiceModel invoice;
  final UserModel? deleteAs;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, Widget)>[
      (tr('التاريخ', 'Date'), Text(Formatters.dateTime(invoice.createdAt))),
      (tr('الفرع', 'Branch'), Text(invoice.branchName)),
      (tr('فتح الطلب بواسطة', 'Opened by'), Text(invoice.openedByName)),
      (tr('تم الدفع بواسطة', 'Paid by'), Text(invoice.employeeDisplayName)),
      (tr('رقم الهاتف', 'Phone number'), LtrText(PhoneUtils.display(invoice.customerPhone))),
      (tr('رقم السيارة', 'Car number'), Text(invoice.carDisplay)),
      (tr('فئة السيارة', 'Vehicle category'), Text(invoice.vehicleType.label)),
      (tr('طريقة الدفع', 'Payment method'), PaymentPill(invoice.paymentMethod)),
      (
        tr('واتساب', 'WhatsApp'),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WhatsAppStatusIcon(invoice.whatsappStatus, size: 18),
            const SizedBox(width: 6),
            Text(invoice.whatsappStatus.label),
          ],
        ),
      ),
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long, color: AppColors.gold),
              const SizedBox(width: 8),
              Text(
                tr('فاتورة', 'Invoice'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              LtrText(
                invoice.invoiceNumber,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Text(label, style: TextStyle(color: AppColors.textSecondary)),
                        const Spacer(),
                        value,
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (invoice.whatsappStatus == WhatsAppStatus.failed && invoice.whatsappError != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
              ),
              child: Text(
                tr(
                  'سبب فشل الإرسال: ${invoice.whatsappError}',
                  'Failure reason: ${invoice.whatsappError}',
                ),
                style: TextStyle(color: AppColors.danger),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionHeader(title: tr('الخدمات', 'Services'), icon: Icons.local_car_wash),
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (final item in invoice.servicesList)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.quantity > 1
                                ? '${item.displayLabel} ×${item.quantity}'
                                : item.displayLabel,
                          ),
                        ),
                        LtrText(Formatters.money(item.lineTotal)),
                      ],
                    ),
                  ),
                const Divider(),
                for (final (label, amount) in [
                  (tr('المجموع', 'Subtotal'), invoice.subtotalAmount),
                  if (invoice.discountAmount > 0)
                    (
                      tr('الخصم (${invoice.discountLabel})', 'Discount (${invoice.discountLabel})'),
                      -invoice.discountAmount,
                    ),
                  (
                    tr(
                      'الضريبة (${Formatters.percent(invoice.taxRate)})',
                      'Tax (${Formatters.percent(invoice.taxRate)})',
                    ),
                    invoice.taxAmount,
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(label, style: TextStyle(color: AppColors.textSecondary)),
                        ),
                        LtrText(
                          amount < 0 ? '- ${Formatters.money(-amount)}' : Formatters.money(amount),
                          style: TextStyle(
                            color: amount < 0 ? AppColors.danger : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('الإجمالي', 'Total'),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                      ),
                      LtrText(
                        Formatters.money(invoice.totalAmount),
                        style: TextStyle(
                          color: AppColors.gold,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () async {
              final navigator = Navigator.of(context);
              final sent = await resendInvoice(context, invoice);
              if (sent && navigator.mounted) navigator.pop();
            },
            icon: const Icon(Icons.send),
            label: Text(tr('إعادة إرسال الفاتورة عبر واتساب', 'Resend invoice on WhatsApp')),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => previewInvoicePdf(context, invoice),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(tr('معاينة / طباعة / مشاركة PDF', 'Preview / print / share PDF')),
          ),
          if (deleteAs != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                final navigator = Navigator.of(context);
                final deleted = await deleteInvoiceWithConfirm(
                  context,
                  invoice,
                  deletedBy: deleteAs!,
                );
                if (!deleted) return;
                if (navigator.mounted) navigator.pop();
                onDeleted?.call();
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('حذف الفاتورة', 'Delete invoice')),
            ),
          ],
        ],
      ),
    );
  }
}
