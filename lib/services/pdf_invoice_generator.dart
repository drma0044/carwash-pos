import 'dart:typed_data';

import 'package:bidi/bidi.dart' as bidi;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/app_constants.dart';
import '../core/formatters.dart';
import '../core/phone_utils.dart';
import '../models/invoice_model.dart';

/// توليد فاتورة PDF عربية (RTL) في الذاكرة كـ [Uint8List] دون حفظها على الجهاز.
///
/// الفاتورة بعرض 105 مم وطول تلقائي حسب عدد الخدمات (مثل الإيصال)،
/// لتكون واضحة عند فتحها على شاشة الجوال من واتساب.
class PdfInvoiceGenerator {
  PdfInvoiceGenerator._();

  static const String regularFontAsset = 'assets/fonts/Tajawal-Regular.ttf';
  static const String boldFontAsset = 'assets/fonts/Tajawal-Bold.ttf';

  static const double pageWidth = 105 * PdfPageFormat.mm;
  static const PdfPageFormat pageFormat = PdfPageFormat(
    pageWidth,
    double.infinity,
    marginAll: 7 * PdfPageFormat.mm,
  );

  static const PdfColor _black = PdfColor.fromInt(0xFF0A0A0A);
  static const PdfColor _emerald = PdfColor.fromInt(0xFF047857);
  static const PdfColor _emeraldSoft = PdfColor.fromInt(0xFFE8F6F0);
  static const PdfColor _gold = PdfColor.fromInt(0xFFD4AF37);
  static const PdfColor _goldSoft = PdfColor.fromInt(0xFFFBF4DC);
  static const PdfColor _grey = PdfColor.fromInt(0xFF6B6B6B);
  static const PdfColor _rowAlt = PdfColor.fromInt(0xFFF6F6F6);
  static const PdfColor _border = PdfColor.fromInt(0xFFE0E0E0);

  static pw.Font? _regularFont;
  static pw.Font? _boldFont;
  static pw.ImageProvider? _logo;
  static bool _logoResolved = false;

  static Future<void> _ensureResources() async {
    _regularFont ??= pw.Font.ttf(await rootBundle.load(regularFontAsset));
    _boldFont ??= pw.Font.ttf(await rootBundle.load(boldFontAsset));
    if (!_logoResolved) {
      try {
        final data = await rootBundle.load(BusinessInfo.logoAsset);
        _logo = pw.MemoryImage(data.buffer.asUint8List());
      } catch (_) {
        _logo = null; // الفاتورة تُولد بدون شعار إذا لم يوجد الملف
      }
      _logoResolved = true;
    }
  }

  /// يولد الفاتورة ويعيد بايتات ملف الـ PDF.
  static Future<Uint8List> generate(InvoiceModel invoice) async {
    await _ensureResources();

    final document = pw.Document(
      title: 'Invoice ${invoice.invoiceNumber}',
      author: BusinessInfo.nameEn,
      creator: '${BusinessInfo.nameEn} POS',
      subject: 'Invoice ${invoice.invoiceNumber}',
    );

    document.addPage(
      pw.Page(
        pageFormat: pageFormat,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: _regularFont!, bold: _boldFont!),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _header(invoice),
            pw.SizedBox(height: 8),
            _registration(),
            pw.SizedBox(height: 10),
            _titleBar(invoice),
            pw.SizedBox(height: 6),
            _details(invoice),
            pw.SizedBox(height: 10),
            _servicesTable(invoice),
            pw.SizedBox(height: 8),
            _totalBox(invoice),
            pw.SizedBox(height: 6),
            _paymentRow(invoice),
            pw.SizedBox(height: 12),
            _footer(),
          ],
        ),
      ),
    );

    return document.save();
  }

  // ---------------------------------------------------------------------------
  // أقسام الفاتورة
  // ---------------------------------------------------------------------------

  static pw.Widget _header(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 2)),
      ),
      child: pw.Column(
        children: [
          if (_logo != null) ...[
            // يدعم الشعار العريض والمربع: أقصى ارتفاع 60 وأقصى عرض 190
            pw.ConstrainedBox(
              constraints: const pw.BoxConstraints(maxWidth: 190, maxHeight: 60),
              child: pw.Image(_logo!, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(height: 4),
          ],
          _ltr(
            BusinessInfo.nameEn,
            style: pw.TextStyle(
              color: _black,
              fontSize: 17,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          pw.SizedBox(height: 2),
          _ar(
            BusinessInfo.activityArFor(invoice.branchId),
            style: const pw.TextStyle(color: _emerald, fontSize: 10.5),
            align: pw.TextAlign.center,
          ),
          pw.SizedBox(height: 5),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 2.5),
            decoration: pw.BoxDecoration(
              color: _emerald,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: _ar(
              Branch.arabicName(invoice.branchId),
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _registration() {
    const labelStyle = pw.TextStyle(fontSize: 8, color: _black);
    final valueStyle = pw.TextStyle(fontSize: 8, color: _black, fontWeight: pw.FontWeight.bold);

    pw.Widget line(String label, String value) => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      children: [
        _ar('$label :', style: labelStyle),
        pw.SizedBox(width: 4),
        _ltr(value, style: valueStyle),
      ],
    );

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
      decoration: pw.BoxDecoration(
        color: _goldSoft,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _gold, width: 0.6),
      ),
      child: pw.Column(
        children: [
          line(BusinessInfo.commercialRegistrationLabel, BusinessInfo.commercialRegistration),
          pw.SizedBox(height: 2),
          line('للتواصل', BusinessInfo.contactPhone),
        ],
      ),
    );
  }

  static pw.Widget _titleBar(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(color: _black, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _ar(
            'فاتورة',
            style: pw.TextStyle(color: _gold, fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          _ltr(
            invoice.invoiceNumber,
            style: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _details(InvoiceModel invoice) {
    const valueStyle = pw.TextStyle(fontSize: 9, color: _black);
    final rows = <(String, pw.Widget)>[
      ('التاريخ', _dateTime(invoice.createdAt)),
      ('الفرع', _ar(Branch.arabicName(invoice.branchId), style: valueStyle)),
      ('فتح الطلب بواسطة', _arFree(invoice.openedByName, style: valueStyle)),
      ('تم الدفع بواسطة', _arFree(invoice.paidByName, style: valueStyle)),
      ('رقم الهاتف', _ltr(PhoneUtils.display(invoice.customerPhone), style: valueStyle)),
      ('رقم السيارة', _car(invoice)),
      ('فئة السيارة', _ar(invoice.vehicleType.labelAr, style: valueStyle)),
    ];

    return pw.Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 3.5, horizontal: 2),
            decoration: i == rows.length - 1
                ? null
                : const pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.5)),
                  ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _ar(rows[i].$1, style: const pw.TextStyle(fontSize: 9, color: _grey)),
                rows[i].$2,
              ],
            ),
          ),
      ],
    );
  }

  static pw.Widget _servicesTable(InvoiceModel invoice) {
    final headerStyle = pw.TextStyle(
      color: PdfColors.white,
      fontSize: 9,
      fontWeight: pw.FontWeight.bold,
    );
    const cellStyle = pw.TextStyle(fontSize: 9, color: _black);
    final carStyle = pw.TextStyle(fontSize: 9, color: _black, fontWeight: pw.FontWeight.bold);
    const indexWidth = 18.0;
    const qtyWidth = 26.0;
    const priceWidth = 64.0;

    pw.Widget row({
      required pw.Widget index,
      required pw.Widget name,
      required pw.Widget qty,
      required pw.Widget price,
      PdfColor? color,
      bool header = false,
    }) {
      return pw.Container(
        color: color,
        padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: header ? 4 : 4.5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(width: indexWidth, child: index),
            pw.Expanded(child: name),
            pw.SizedBox(width: qtyWidth, child: qty),
            pw.SizedBox(width: priceWidth, child: price),
          ],
        ),
      );
    }

    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border, width: 0.8),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.ClipRRect(
        horizontalRadius: 5.5,
        verticalRadius: 5.5,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              color: _emerald,
              child: row(
                header: true,
                index: _ltr('#', style: headerStyle, align: pw.TextAlign.center),
                name: _ar('الخدمة', style: headerStyle, align: pw.TextAlign.right),
                qty: _ar('العدد', style: headerStyle, align: pw.TextAlign.center),
                price: _ar('المبلغ', style: headerStyle, align: pw.TextAlign.left),
              ),
            ),
            if (invoice.cars.isEmpty)
              for (var i = 0; i < invoice.servicesList.length; i++)
                row(
                  color: i.isOdd ? _rowAlt : PdfColors.white,
                  index: _ltr('${i + 1}', style: cellStyle, align: pw.TextAlign.center),
                  name: _arFree(
                    invoice.servicesList[i].labelAr,
                    style: cellStyle,
                    align: pw.TextAlign.right,
                  ),
                  qty: _ltr(
                    '${invoice.servicesList[i].quantity}',
                    style: cellStyle,
                    align: pw.TextAlign.center,
                  ),
                  price: _ltr(
                    Formatters.money(invoice.servicesList[i].lineTotal),
                    style: cellStyle,
                    align: pw.TextAlign.left,
                  ),
                )
            else
              // الخدمات مقسمة حسب كل سيارة: رقمها + فئتها + خدماتها + مجموعها + حالة الدفع
              for (var c = 0; c < invoice.cars.length; c++) ...[
                row(
                  color: _goldSoft,
                  index: _ltr('${c + 1}', style: carStyle, align: pw.TextAlign.center),
                  name: _arFree(
                    'سيارة ${invoice.cars[c].carDisplay} - ${invoice.cars[c].vehicleType.shortAr} (مدفوع)',
                    style: carStyle,
                    align: pw.TextAlign.right,
                  ),
                  qty: pw.SizedBox(),
                  price: _ltr(
                    Formatters.money(invoice.cars[c].subtotal),
                    style: carStyle,
                    align: pw.TextAlign.left,
                  ),
                ),
                for (var i = 0; i < invoice.cars[c].services.length; i++)
                  row(
                    color: i.isOdd ? _rowAlt : PdfColors.white,
                    index: pw.SizedBox(),
                    name: _arFree(
                      invoice.cars[c].services[i].name,
                      style: cellStyle,
                      align: pw.TextAlign.right,
                    ),
                    qty: _ltr(
                      '${invoice.cars[c].services[i].quantity}',
                      style: cellStyle,
                      align: pw.TextAlign.center,
                    ),
                    price: _ltr(
                      Formatters.money(invoice.cars[c].services[i].lineTotal),
                      style: cellStyle,
                      align: pw.TextAlign.left,
                    ),
                  ),
              ],
          ],
        ),
      ),
    );
  }

  static pw.Widget _totalBox(InvoiceModel invoice) {
    const small = pw.TextStyle(fontSize: 9.5, color: _black);
    pw.Widget line(String label, double amount) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _ar(label, style: small),
          _ltr(Formatters.money(amount), style: small),
        ],
      ),
    );
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        line('المجموع', invoice.subtotalAmount),
        if (invoice.discountAmount > 0)
          line('الخصم ${invoice.discountLabel}', -invoice.discountAmount),
        line('الضريبة ${Formatters.percent(invoice.taxRate)}', invoice.taxAmount),
        pw.SizedBox(height: 4),
        _grandTotal(invoice),
      ],
    );
  }

  static pw.Widget _grandTotal(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: pw.BoxDecoration(
        color: _black,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _gold, width: 1.2),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _ar(
            'الإجمالي',
            style: pw.TextStyle(color: _gold, fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          _ltr(
            Formatters.money(invoice.totalAmount),
            style: pw.TextStyle(color: _gold, fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static pw.Widget _paymentRow(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(color: _emeraldSoft, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _ar('طريقة الدفع', style: const pw.TextStyle(fontSize: 9.5, color: _black)),
          _ar(
            invoice.paymentMethod.labelAr,
            style: pw.TextStyle(fontSize: 10.5, color: _emerald, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static pw.Widget _footer() {
    return pw.Column(
      children: [
        pw.Container(height: 1, color: _gold),
        pw.SizedBox(height: 6),
        _ar(
          'شكراً لزيارتكم .. نسعد بخدمتكم دائماً',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _black),
          align: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 3),
        _ltr(
          '${BusinessInfo.nameEn}  •  ${BusinessInfo.contactPhone}',
          style: const pw.TextStyle(fontSize: 8, color: _grey),
          align: pw.TextAlign.center,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // أدوات النصوص
  // ---------------------------------------------------------------------------

  /// يحوّل النص إلى ترتيب العرض المرئي مع تشكيل الحروف العربية (Bidi + Shaping).
  ///
  /// نرسم النص العربي بعد تحويله كنص LTR بدلاً من ترك مكتبة pdf تعكسه بنفسها،
  /// لأن محاذاة RTL في pdf 3.12 تعتمد على حدود الحروف بدل عرضها الفعلي
  /// فتختفي المسافة بين بعض الكلمات (مثل: «وتغير زيوت»).
  static String visualOrder(String text) {
    final paragraphs = bidi.BidiString.fromLogical(text).paragraphs;
    return paragraphs
        .map((p) => String.fromCharCodes(p.bidiText.where((c) => c != 0x0A && c != 0x0D)))
        .join(' ');
  }

  /// نص عربي (أو مختلط) قصير بسطر واحد.
  static pw.Widget _ar(String text, {pw.TextStyle? style, pw.TextAlign? align}) => pw.Text(
    visualOrder(text),
    style: style,
    textAlign: align,
    textDirection: pw.TextDirection.ltr,
  );

  /// نص يدخله المستخدم (اسم خدمة/موظف): إذا كان طويلاً قد يلتف لأكثر من سطر،
  /// فنتركه لمعالجة RTL الافتراضية حتى يبقى ترتيب الأسطر صحيحاً.
  static pw.Widget _arFree(String text, {pw.TextStyle? style, pw.TextAlign? align}) {
    if (text.length <= 34) return _ar(text, style: style, align: align);
    return pw.Text(text, style: style, textDirection: pw.TextDirection.rtl);
  }

  /// نص لاتيني/رقمي باتجاه LTR (أرقام، مبالغ، هواتف).
  static pw.Widget _ltr(String text, {pw.TextStyle? style, pw.TextAlign? align}) =>
      pw.Text(text, style: style, textDirection: pw.TextDirection.ltr, textAlign: align);

  static pw.Widget _dateTime(DateTime value) {
    const style = pw.TextStyle(fontSize: 9, color: _black);
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        _ltr(Formatters.date(value), style: style),
        pw.SizedBox(width: 6),
        _ltr(Formatters.time12(value), style: style),
        pw.SizedBox(width: 2),
        _ar(Formatters.amPmAr(value), style: style),
      ],
    );
  }

  static pw.Widget _car(InvoiceModel invoice) {
    final style = pw.TextStyle(fontSize: 9.5, color: _black, fontWeight: pw.FontWeight.bold);
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        _ltr(invoice.carNumber, style: style),
        if (invoice.carCode.isNotEmpty) ...[
          pw.SizedBox(width: 4),
          _ar(invoice.carCode, style: style),
        ],
      ],
    );
  }
}
