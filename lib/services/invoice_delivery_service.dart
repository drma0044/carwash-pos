import 'package:flutter/foundation.dart';

import '../core/app_constants.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../models/app_enums.dart';
import '../models/invoice_model.dart';
import 'firestore_service.dart';
import 'pdf_invoice_generator.dart';
import 'thank_you_message.dart';
import 'whatsapp_sender.dart';

/// ينسق العمليات بعد حفظ الفاتورة:
/// توليد الـ PDF ← حفظه في المجلد المؤقت ← فتح محادثة العميل في واتساب الجهاز
/// والملف مرفق (يضغط الموظف إرسال) ← تحديث حالة الإرسال في الفاتورة.
class InvoiceDeliveryService {
  InvoiceDeliveryService({FirestoreService? firestore, WhatsAppSender? sender})
    : _firestore = firestore,
      _sender = sender;

  static InvoiceDeliveryService _instance = InvoiceDeliveryService();

  static InvoiceDeliveryService get instance => _instance;

  @visibleForTesting
  static set instance(InvoiceDeliveryService value) => _instance = value;

  final FirestoreService? _firestore;
  final WhatsAppSender? _sender;

  FirestoreService get _db => _firestore ?? FirestoreService.instance;
  WhatsAppSender get _whatsapp => _sender ?? WhatsAppSender.instance;

  /// لا يرمي استثناءات: يعيد النتيجة دائماً لتعرضها الواجهة.
  Future<WhatsAppSendResult> deliver(
    InvoiceModel invoice, {
    void Function(String step)? onStep,
  }) async {
    WhatsAppSendResult result;
    try {
      onStep?.call(tr('جاري إنشاء فاتورة PDF...', 'Creating the PDF invoice...'));
      final pdfBytes = await PdfInvoiceGenerator.generate(invoice);

      onStep?.call(tr('جاري فتح واتساب...', 'Opening WhatsApp...'));
      result = await _whatsapp.sendPdf(
        pdfBytes: pdfBytes,
        fileName: invoice.pdfFileName,
        phone: invoice.customerPhone,
        contactName: contactNameFor(invoice),
        caption: buildCaption(invoice),
      );
    } catch (e) {
      result = WhatsAppSendResult.failure(
        tr('تعذر إنشاء أو إرسال الفاتورة: $e', 'Could not create or send the invoice: $e'),
      );
    }

    try {
      await _db.updateInvoiceWhatsAppStatus(
        invoice: invoice,
        status: result.success ? WhatsAppStatus.sent : WhatsAppStatus.failed,
        error: result.success ? null : result.error,
      );
    } catch (e) {
      debugPrint('Failed to update WhatsApp status for ${invoice.invoiceNumber}: $e');
    }
    return result;
  }

  /// اسم العميل في جهات اتصال الهاتف (رقم السيارة). مثال: Carwash - 12345
  static String contactNameFor(InvoiceModel invoice) =>
      customerContactName(invoice.primaryCarNumber, invoice.customerPhone);

  /// النص المرافق لملف الفاتورة في واتساب.
  /// نص الفاتورة: رسالة الشكر والتقييم (مع رابط التقييم) ثم ملخص الفاتورة.
  static String buildCaption(InvoiceModel invoice) {
    final cars = invoice.cars.isEmpty
        ? [invoice.carDisplay]
        : [for (final car in invoice.cars) car.carDisplay];
    return [
      thankYouMessage(
        branchId: invoice.branchId,
        orderId: invoice.orderId ?? invoice.id,
        phone: invoice.customerPhone,
        carNumbers: cars,
        employeeName: invoice.openedByName,
      ),
      '',
      '🧾 فاتورة رقم: ${Formatters.ltr(invoice.invoiceNumber)}',
      'الخدمات: ${invoice.servicesSummaryAr}',
      if (invoice.discountAmount > 0)
        'الخصم: ${Formatters.ltr(Formatters.money(invoice.discountAmount))}',
      'الإجمالي: ${Formatters.ltr(Formatters.money(invoice.totalAmount))}',
      'طريقة الدفع: ${invoice.paymentMethod.labelAr}',
      Branch.arabicName(invoice.branchId),
      'للتواصل: ${Formatters.ltr(BusinessInfo.contactPhone)}',
    ].join('\n');
  }
}
