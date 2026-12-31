import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_settings.dart';
import '../core/app_constants.dart';
import '../core/formatters.dart';
import 'app_enums.dart';
import 'model_utils.dart';

/// بند خدمة داخل الفاتورة (نسخة ثابتة من اسم الخدمة وسعرها لحظة الإصدار).
class InvoiceItem {
  const InvoiceItem({
    required this.serviceId,
    required this.name,
    this.nameEn = '',
    required this.price,
    this.quantity = 1,
    this.vehicleType,
  });

  final String serviceId;

  /// الاسم العربي (يُطبع في الـ PDF ورسالة الواتساب).
  final String name;
  final String nameEn;

  /// سعر الوحدة.
  final double price;

  /// العدد (الفواتير القديمة = 1).
  final int quantity;

  /// فئة السيارة لهذا البند (يمكن أن يحتوي الطلب على سيارة صغيرة وكبيرة معاً).
  final VehicleType? vehicleType;

  /// مفتاح البند في السلة: الخدمة + فئة السيارة (لا تُدمج الصغيرة مع الكبيرة).
  String get key => cartKey(serviceId, vehicleType);

  static String cartKey(String serviceId, VehicleType? type) => '$serviceId|${type?.value ?? ''}';

  /// مثال: صالون - غسيل خارجي
  String get displayLabel =>
      vehicleType == null ? displayName : '${vehicleType!.shortLabel} - $displayName';

  /// بالعربية دائماً (للـ PDF والواتساب).
  String get labelAr => vehicleType == null ? name : '${vehicleType!.shortAr} - $name';

  double get lineTotal => Formatters.roundMoney(price * quantity);

  InvoiceItem withQuantity(int value) =>
      InvoiceItem(serviceId: serviceId, name: name, nameEn: nameEn, price: price, quantity: value);

  /// الاسم بلغة الواجهة.
  String get displayName => tr(name, nameEn.trim().isEmpty ? name : nameEn);

  factory InvoiceItem.fromMap(Map<String, dynamic> map) => InvoiceItem(
    serviceId: parseString(map['service_id']),
    name: parseString(map['name']),
    nameEn: parseString(map['name_en']),
    price: parseDouble(map['price']),
    quantity: parseInt(map['quantity'], 1) < 1 ? 1 : parseInt(map['quantity'], 1),
    vehicleType: map['vehicle_type'] == null ? null : VehicleType.fromValue(map['vehicle_type']),
  );

  Map<String, dynamic> toMap() => {
    'service_id': serviceId,
    'name': name,
    if (nameEn.isNotEmpty) 'name_en': nameEn,
    'price': price,
    'quantity': quantity,
    if (vehicleType != null) 'vehicle_type': vehicleType!.value,
  };
}

/// سيارة داخل الفاتورة (لعرض الخدمات مقسمة حسب كل سيارة في الـ PDF).
class InvoiceCar {
  const InvoiceCar({
    required this.carNumber,
    this.carCode = '',
    required this.vehicleType,
    required this.services,
    required this.subtotal,
  });

  final String carNumber;
  final String carCode;
  final VehicleType vehicleType;
  final List<InvoiceItem> services;
  final double subtotal;

  String get carDisplay => carCode.isEmpty ? carNumber : '$carNumber $carCode';

  factory InvoiceCar.fromMap(Map<String, dynamic> map) {
    final raw = map['services'];
    return InvoiceCar(
      carNumber: parseString(map['car_number']),
      carCode: parseString(map['car_code']),
      vehicleType: VehicleType.fromValue(map['vehicle_type']),
      services: [
        if (raw is List)
          for (final item in raw)
            if (item is Map) InvoiceItem.fromMap(Map<String, dynamic>.from(item)),
      ],
      subtotal: parseDouble(map['subtotal']),
    );
  }

  Map<String, dynamic> toMap() => {
    'car_number': carNumber,
    'car_code': carCode,
    'vehicle_type': vehicleType.value,
    'services': services.map((item) => item.toMap()).toList(),
    'subtotal': subtotal,
  };
}

/// الفاتورة — المسار: `branches/{branchId}/invoices/{id}`
class InvoiceModel {
  const InvoiceModel({
    required this.id,
    required this.invoiceNumber,
    required this.customerPhone,
    required this.carNumber,
    this.carCode = '',
    required this.vehicleType,
    required this.servicesList,
    this.cars = const [],
    this.orderId,
    required this.totalAmount,
    this.subtotal,
    this.taxRate = 0,
    this.taxAmount = 0,
    this.discountAmount = 0,
    this.discountLabel = '',
    this.orderNumber,
    required this.paymentMethod,
    required this.employeeName,
    this.employeeNameEn = '',
    this.employeeId = '',
    this.createdByName = '',
    this.createdById = '',
    required this.branchId,
    required this.createdAt,
    this.whatsappStatus = WhatsAppStatus.pending,
    this.whatsappError,
    this.whatsappSentAt,
  });

  final String id;

  /// رقم تسلسلي لكل فرع مثل: NTH-000123
  final String invoiceNumber;

  /// رقم العميل بالصيغة الدولية بدون + (مثال: 96891234567)
  final String customerPhone;

  final String carNumber;

  /// رمز اللوحة (حروف) مثل: أ ب
  final String carCode;

  final VehicleType vehicleType;
  final List<InvoiceItem> servicesList;

  /// سيارات الفاتورة (الفواتير القديمة: فارغة = سيارة واحدة).
  final List<InvoiceCar> cars;

  /// الطلب الذي صدرت عنه الفاتورة.
  final String? orderId;

  /// رقم أول سيارة (لاسم العميل في جهات الاتصال).
  String get primaryCarNumber => cars.isNotEmpty ? cars.first.carNumber : carNumber;
  final double totalAmount;

  /// المجموع قبل الضريبة (الفواتير القديمة: = الإجمالي).
  final double? subtotal;
  final double taxRate;
  final double taxAmount;

  /// قيمة الخصم بالريال، ووصفه (مثال: 10% أو 2.000 R.O).
  final double discountAmount;
  final String discountLabel;

  /// رقم الطلب الذي دُفعت عنه الفاتورة.
  final int? orderNumber;

  final PaymentMethod paymentMethod;
  final String employeeName;
  final String employeeNameEn;

  /// الموظف الذي فتح الطلب (قد يختلف عن الذي أتم الدفع).
  final String createdByName;
  final String createdById;

  /// الموظف الذي أتم الدفع = employeeName.
  String get paidByName => employeeName;

  /// اسم من فتح الطلب (الفواتير القديمة: نفس من أتم الدفع).
  String get openedByName => createdByName.isEmpty ? employeeName : createdByName;

  /// اسم الموظف بلغة الواجهة.
  String get employeeDisplayName =>
      tr(employeeName, employeeNameEn.trim().isEmpty ? employeeName : employeeNameEn);
  final String employeeId;
  final String branchId;
  final DateTime createdAt;

  final WhatsAppStatus whatsappStatus;
  final String? whatsappError;
  final DateTime? whatsappSentAt;

  String get branchName => Branch.displayName(branchId);

  /// رقم السيارة مع الرمز للعرض.
  String get carDisplay => carCode.isEmpty ? carNumber : '$carNumber $carCode';

  double get subtotalAmount =>
      subtotal ?? Formatters.roundMoney(totalAmount - taxAmount + discountAmount);

  String get servicesSummary => servicesList
      .map(
        (item) => item.quantity > 1 ? '${item.displayLabel} ×${item.quantity}' : item.displayLabel,
      )
      .join(tr('، ', ', '));

  /// ملخص الخدمات بالعربية دائماً (لرسالة الواتساب).
  String get servicesSummaryAr => servicesList
      .map((item) => item.quantity > 1 ? '${item.labelAr} ×${item.quantity}' : item.labelAr)
      .join('، ');

  String get pdfFileName => 'Invoice_$invoiceNumber.pdf';

  static String formatInvoiceNumber(Branch branch, int sequence) =>
      '${branch.invoicePrefix}-${sequence.toString().padLeft(6, '0')}';

  factory InvoiceModel.fromMap(String id, Map<String, dynamic> map) {
    final rawServices = map['services_list'];
    final services = <InvoiceItem>[];
    if (rawServices is List) {
      for (final item in rawServices) {
        if (item is Map) services.add(InvoiceItem.fromMap(Map<String, dynamic>.from(item)));
      }
    }
    return InvoiceModel(
      id: id,
      invoiceNumber: parseString(map['invoice_number'], id),
      customerPhone: parseString(map['customer_phone']),
      carNumber: parseString(map['car_number']),
      carCode: parseString(map['car_code']),
      vehicleType: VehicleType.fromValue(map['vehicle_type']),
      servicesList: services,
      cars: [
        if (map['cars'] is List)
          for (final car in map['cars'] as List)
            if (car is Map) InvoiceCar.fromMap(Map<String, dynamic>.from(car)),
      ],
      orderId: map['order_id'] == null ? null : parseString(map['order_id']),
      totalAmount: parseDouble(map['total_amount']),
      subtotal: map['subtotal'] == null ? null : parseDouble(map['subtotal']),
      taxRate: parseDouble(map['tax_rate']),
      taxAmount: parseDouble(map['tax_amount']),
      discountAmount: parseDouble(map['discount_amount']),
      discountLabel: parseString(map['discount_label']),
      orderNumber: map['order_number'] == null ? null : parseInt(map['order_number']),
      paymentMethod: PaymentMethod.fromValue(map['payment_method']),
      employeeName: parseString(map['employee_name']),
      employeeNameEn: parseString(map['employee_name_en']),
      createdByName: parseString(map['created_by_name']),
      createdById: parseString(map['created_by_id']),
      employeeId: parseString(map['employee_id']),
      branchId: parseString(map['branch_id']),
      // created_at يُكتب بتوقيت الخادم؛ created_at_local احتياطي لحين اكتمال المزامنة.
      createdAt:
          parseDateTime(map['created_at']) ??
          parseDateTime(map['created_at_local']) ??
          DateTime.now(),
      whatsappStatus: WhatsAppStatus.fromValue(map['whatsapp_status']),
      whatsappError: map['whatsapp_error'] == null ? null : parseString(map['whatsapp_error']),
      whatsappSentAt: parseDateTime(map['whatsapp_sent_at']),
    );
  }

  factory InvoiceModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      InvoiceModel.fromMap(doc.id, doc.data() ?? const <String, dynamic>{});

  Map<String, dynamic> toMap() => {
    'invoice_number': invoiceNumber,
    'customer_phone': customerPhone,
    'car_number': carNumber,
    'car_code': carCode,
    'vehicle_type': vehicleType.value,
    'services_list': servicesList.map((item) => item.toMap()).toList(),
    if (cars.isNotEmpty) 'cars': cars.map((car) => car.toMap()).toList(),
    if (orderId != null) 'order_id': orderId,
    'total_amount': totalAmount,
    'subtotal': subtotalAmount,
    'tax_rate': taxRate,
    'tax_amount': taxAmount,
    'discount_amount': discountAmount,
    'discount_label': discountLabel,
    if (orderNumber != null) 'order_number': orderNumber,
    'payment_method': paymentMethod.value,
    'employee_name': employeeName,
    'employee_name_en': employeeNameEn,
    'created_by_name': createdByName,
    'created_by_id': createdById,
    'paid_by_name': employeeName,
    'paid_by_id': employeeId,
    'employee_id': employeeId,
    'branch_id': branchId,
    'created_at': Timestamp.fromDate(createdAt),
    'whatsapp_status': whatsappStatus.value,
    'whatsapp_error': whatsappError,
  };

  InvoiceModel copyWith({
    WhatsAppStatus? whatsappStatus,
    String? whatsappError,
    DateTime? whatsappSentAt,
  }) {
    return InvoiceModel(
      id: id,
      invoiceNumber: invoiceNumber,
      customerPhone: customerPhone,
      carNumber: carNumber,
      carCode: carCode,
      vehicleType: vehicleType,
      servicesList: servicesList,
      cars: cars,
      orderId: orderId,
      totalAmount: totalAmount,
      subtotal: subtotal,
      taxRate: taxRate,
      taxAmount: taxAmount,
      discountAmount: discountAmount,
      discountLabel: discountLabel,
      orderNumber: orderNumber,
      paymentMethod: paymentMethod,
      employeeName: employeeName,
      employeeNameEn: employeeNameEn,
      createdByName: createdByName,
      createdById: createdById,
      employeeId: employeeId,
      branchId: branchId,
      createdAt: createdAt,
      whatsappStatus: whatsappStatus ?? this.whatsappStatus,
      whatsappError: whatsappError ?? this.whatsappError,
      whatsappSentAt: whatsappSentAt ?? this.whatsappSentAt,
    );
  }
}
