import 'dart:typed_data';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import 'pdf_invoice_generator.dart';

/// ملصق باركود باب المغسلة (A4) بألوان التطبيق حسب المظهر الحالي (فاتح أو داكن).
class DoorPosterPdf {
  DoorPosterPdf._();

  static const _ink = PdfColor.fromInt(0xFF0E1116);

  static PdfColor _pdf(Color color) => PdfColor.fromInt(color.toARGB32());

  static Future<Uint8List> generate(Branch branch) async {
    final background = _pdf(AppColors.black);
    final textColor = _pdf(AppColors.textPrimary);
    final gold = _pdf(AppColors.gold);
    final label = _pdf(AppColors.textSecondary);
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    final logo = pw.MemoryImage(
      (await rootBundle.load(BusinessInfo.logoAsset)).buffer.asUint8List(),
    );

    // النص العربي يُرتب مسبقاً ويُرسم LTR (نفس أسلوب فاتورة الـ PDF)
    pw.Widget ar(String text, double size, {PdfColor? color, pw.Font? font}) => pw.Text(
      PdfInvoiceGenerator.visualOrder(text),
      textDirection: pw.TextDirection.ltr,
      textAlign: pw.TextAlign.center,
      style: pw.TextStyle(font: font ?? bold, fontSize: size, color: color ?? textColor),
    );

    final document = pw.Document(
      title: 'Carwash VIP door QR - ${branch.nameEn}',
      author: BusinessInfo.nameEn,
    );
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Container(
          color: background,
          width: double.infinity,
          height: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 50, vertical: 54),
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Image(logo, width: 300),
                  pw.SizedBox(height: 18),
                  ar('${BusinessInfo.nameAr} - ${branch.nameAr}', 30),
                  pw.SizedBox(height: 8),
                  ar(branch.activityAr, 20, color: label, font: regular),
                ],
              ),
              pw.Column(
                children: [
                  ar('اجمع 5 نجوم، والغسلة علينا', 37, color: gold),
                  pw.SizedBox(height: 12),
                  ar('امسح الباركود بكاميرا هاتفك واحصل على بطاقتك', 20),
                ],
              ),
              pw.Container(
                width: 320,
                height: 320,
                padding: const pw.EdgeInsets.all(24),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(28),
                  border: pw.Border.all(color: _pdf(AppColors.border), width: 1.5),
                ),
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(
                    errorCorrectLevel: pw.BarcodeQRCorrectionLevel.quartile,
                  ),
                  data: LoyaltyConfig.doorUrlFor(branch),
                  color: _ink,
                ),
              ),
              pw.Text(
                BusinessInfo.contactPhone,
                style: pw.TextStyle(font: regular, fontSize: 20, color: label),
              ),
            ],
          ),
        ),
      ),
    );
    return document.save();
  }
}
