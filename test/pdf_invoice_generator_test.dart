import 'dart:io';

import 'package:carwash_pos/models/app_enums.dart';
import 'package:carwash_pos/models/invoice_model.dart';
import 'package:carwash_pos/services/pdf_invoice_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates an Arabic invoice PDF in memory', () async {
    final invoice = InvoiceModel(
      id: 'test',
      invoiceNumber: 'NTH-000123',
      customerPhone: '96891234567',
      carNumber: '12345',
      carCode: 'أ ب',
      vehicleType: VehicleType.pickup4x4,
      servicesList: const [
        InvoiceItem(serviceId: 'service_2', name: 'غسيل خارجي+داخلي', price: 2),
        InvoiceItem(serviceId: 'service_5', name: 'تلميع خارجي+داخلي', price: 35),
        InvoiceItem(serviceId: 'service_7', name: 'تلميع الليتات', price: 4),
        InvoiceItem(serviceId: 'service_8', name: 'تلميع المحرك', price: 4),
      ],
      totalAmount: 45,
      paymentMethod: PaymentMethod.cash,
      employeeName: 'سالم الكعبي',
      branchId: 'north',
      createdAt: DateTime(2026, 11, 9, 17, 30),
    );

    final bytes = await PdfInvoiceGenerator.generate(invoice);

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

    // اختياري: حفظ نسخة للمراجعة البصرية — PDF_OUT=/path/invoice.pdf flutter test
    final out = Platform.environment['PDF_OUT'];
    if (out != null && out.isNotEmpty) await File(out).writeAsBytes(bytes);
  });
}
