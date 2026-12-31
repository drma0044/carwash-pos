import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_settings.dart';
import '../core/formatters.dart';
import 'app_enums.dart';
import 'invoice_model.dart';
import 'model_utils.dart';

/// حالة الطلب: نشط (قيد التنفيذ) أو مكتمل (مدفوع).
enum OrderStatus {
  pending('pending', 'نشط', 'Active'),
  completed('completed', 'مكتمل', 'Completed');

  const OrderStatus(this.value, this.labelAr, this.labelEn);

  final String value;
  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);

  /// القيم المخزنة للطلبات النشطة (مع القيمة القديمة 'open' للتوافق).
  static const pendingValues = ['pending', 'open'];

  static OrderStatus fromValue(Object? value) =>
      value == completed.value || value == 'paid' ? completed : pending;
}

/// نوع الخصم.
enum DiscountType {
  percent('percent'),
  amount('amount');

  const DiscountType(this.value);

  final String value;

  String get label => this == percent ? '%' : tr('ر.ع', 'R.O');

  static DiscountType fromValue(Object? value) => value == amount.value ? amount : percent;
}

/// الخصم: نسبة مئوية من المجموع أو مبلغ ثابت بالريال.
class Discount {
  const Discount(this.type, this.value);

  static const none = Discount(DiscountType.percent, 0);

  final DiscountType type;
  final double value;

  bool get isNone => value <= 0;

  /// قيمة الخصم الفعلية (لا تتجاوز المجموع).
  double amountFor(double subtotal) {
    if (value <= 0 || subtotal <= 0) return 0;
    final raw = type == DiscountType.percent ? subtotal * value.clamp(0, 100) / 100 : value;
    return Formatters.roundMoney(raw > subtotal ? subtotal : raw);
  }

  /// مثال: 10% أو 2.000 R.O
  String get display =>
      type == DiscountType.percent ? Formatters.percent(value) : Formatters.money(value);

  factory Discount.fromMap(Map<String, dynamic> map) =>
      Discount(DiscountType.fromValue(map['discount_type']), parseDouble(map['discount_value']));

  Map<String, dynamic> toMap() => {'discount_type': type.value, 'discount_value': value};

  @override
  bool operator ==(Object other) => other is Discount && other.type == type && other.value == value;

  @override
  int get hashCode => Object.hash(type, value);
}

/// حساب المبالغ: المجموع ← الخصم ← الضريبة (على المبلغ بعد الخصم) ← الإجمالي.
class OrderTotals {
  const OrderTotals({
    required this.subtotal,
    required this.discount,
    required this.discountAmount,
    required this.taxRate,
    required this.taxAmount,
  });

  factory OrderTotals.of(
    List<InvoiceItem> items,
    double taxRate, [
    Discount discount = Discount.none,
  ]) {
    final subtotal = Formatters.roundMoney(
      items.fold<double>(0, (running, item) => running + item.lineTotal),
    );
    final discountAmount = discount.amountFor(subtotal);
    final rate = taxRate < 0 ? 0.0 : taxRate;
    return OrderTotals(
      subtotal: subtotal,
      discount: discount,
      discountAmount: discountAmount,
      taxRate: rate,
      taxAmount: Formatters.roundMoney((subtotal - discountAmount) * rate / 100),
    );
  }

  /// مجموع الخدمات قبل الخصم والضريبة.
  final double subtotal;
  final Discount discount;
  final double discountAmount;

  /// نسبة الضريبة المئوية (مثال: 5 = 5%).
  final double taxRate;
  final double taxAmount;

  double get afterDiscount => Formatters.roundMoney(subtotal - discountAmount);

  double get total => Formatters.roundMoney(afterDiscount + taxAmount);
}

/// سيارة داخل الطلب: رقمها وفئتها وخدماتها، مع حالة الإشعار والدفع الخاصة بها.
/// (عنصر في قائمة `car_items` داخل وثيقة الطلب)
class CarItem {
  const CarItem({
    required this.id,
    required this.carNumber,
    this.carCode = '',
    required this.vehicleType,
    this.services = const [],
    this.isNotified = false,
    this.notifiedAt,
    this.isPaid = false,
    this.paymentMethod,
    this.paidById = '',
    this.paidByName = '',
    this.paidAt,
    this.paidAmount = 0,
    this.invoiceId,
    this.invoiceNumber,
  });

  /// معرّف ثابت للسيارة داخل الطلب (للدفع والإشعار الجزئي).
  final String id;
  final String carNumber;
  final String carCode;
  final VehicleType vehicleType;
  final List<InvoiceItem> services;

  final bool isNotified;
  final DateTime? notifiedAt;

  final bool isPaid;
  final PaymentMethod? paymentMethod;
  final String paidById;
  final String paidByName;
  final DateTime? paidAt;

  /// المبلغ المدفوع فعلياً لهذه السيارة (بعد الخصم والضريبة).
  final double paidAmount;
  final String? invoiceId;
  final String? invoiceNumber;

  String get carDisplay => carCode.isEmpty ? carNumber : '$carNumber $carCode';

  /// مثال: 12345 أ - صالون
  String get label => '${carDisplay.isEmpty ? '-' : carDisplay} - ${vehicleType.shortLabel}';

  double get subtotal =>
      Formatters.roundMoney(services.fold<double>(0, (running, item) => running + item.lineTotal));

  int get serviceCount => services.fold(0, (running, item) => running + item.quantity);

  /// الخدمات مع فئة السيارة لكل بند (للتوافق مع البنود القديمة).
  List<InvoiceItem> get pricedServices => [
    for (final item in services)
      item.vehicleType == null
          ? InvoiceItem(
              serviceId: item.serviceId,
              name: item.name,
              nameEn: item.nameEn,
              price: item.price,
              quantity: item.quantity,
              vehicleType: vehicleType,
            )
          : item,
  ];

  static String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  factory CarItem.create({
    String carNumber = '',
    String carCode = '',
    VehicleType vehicleType = VehicleType.saloon,
  }) => CarItem(id: _newId(), carNumber: carNumber, carCode: carCode, vehicleType: vehicleType);

  factory CarItem.fromMap(Map<String, dynamic> map, {int index = 0}) {
    final rawServices = map['services'];
    final method = map['payment_method'];
    return CarItem(
      id: parseString(map['id'], 'car_$index'),
      carNumber: parseString(map['car_number']),
      carCode: parseString(map['car_code']),
      vehicleType: VehicleType.fromValue(map['vehicle_type']),
      services: [
        if (rawServices is List)
          for (final item in rawServices)
            if (item is Map) InvoiceItem.fromMap(Map<String, dynamic>.from(item)),
      ],
      isNotified: parseBool(map['is_notified']),
      notifiedAt: parseDateTime(map['notified_at']),
      isPaid: parseBool(map['is_paid']),
      paymentMethod: method == null ? null : PaymentMethod.fromValue(method),
      paidById: parseString(map['paid_by_id']),
      paidByName: parseString(map['paid_by_name']),
      paidAt: parseDateTime(map['paid_at']),
      paidAmount: parseDouble(map['paid_amount']),
      invoiceId: map['invoice_id'] == null ? null : parseString(map['invoice_id']),
      invoiceNumber: map['invoice_number'] == null ? null : parseString(map['invoice_number']),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'car_number': carNumber.trim(),
    'car_code': carCode.trim(),
    'vehicle_type': vehicleType.value,
    'services': pricedServices.map((item) => item.toMap()).toList(),
    'subtotal': subtotal,
    'is_notified': isNotified,
    'notified_at': notifiedAt?.toIso8601String(),
    'is_paid': isPaid,
    'payment_method': paymentMethod?.value,
    'paid_by_id': paidById,
    'paid_by_name': paidByName,
    'paid_at': paidAt?.toIso8601String(),
    'paid_amount': paidAmount,
    'invoice_id': invoiceId,
    'invoice_number': invoiceNumber,
  };

  CarItem copyWith({
    String? carNumber,
    String? carCode,
    VehicleType? vehicleType,
    List<InvoiceItem>? services,
    bool? isNotified,
    DateTime? notifiedAt,
    bool? isPaid,
    PaymentMethod? paymentMethod,
    String? paidById,
    String? paidByName,
    DateTime? paidAt,
    double? paidAmount,
    String? invoiceId,
    String? invoiceNumber,
  }) {
    return CarItem(
      id: id,
      carNumber: carNumber ?? this.carNumber,
      carCode: carCode ?? this.carCode,
      vehicleType: vehicleType ?? this.vehicleType,
      services: services ?? this.services,
      isNotified: isNotified ?? this.isNotified,
      notifiedAt: notifiedAt ?? this.notifiedAt,
      isPaid: isPaid ?? this.isPaid,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paidById: paidById ?? this.paidById,
      paidByName: paidByName ?? this.paidByName,
      paidAt: paidAt ?? this.paidAt,
      paidAmount: paidAmount ?? this.paidAmount,
      invoiceId: invoiceId ?? this.invoiceId,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
    );
  }
}

/// حالة الدفع الإجمالية للطلب.
enum OrderPaymentState { unpaid, partial, paid }

/// طلب نشط — المسار: `branches/{branchId}/orders/{id}`
///
/// يضم سيارة أو أكثر لنفس رقم الهاتف. تُدفع السيارات كلها أو بعضها (كل دفعة = فاتورة)،
/// ويبقى الطلب نشطاً حتى يُغلق يدوياً بعد الدفع الكامل وتسليم السيارات.
class OrderModel {
  const OrderModel({
    required this.id,
    required this.orderNumber,
    required this.branchId,
    required this.customerPhone,
    required this.cars,
    required this.employeeName,
    this.employeeId = '',
    this.status = OrderStatus.pending,
    this.taxRate = 0,
    this.discount = Discount.none,
    this.paidAmount = 0,
    this.paidDiscount = 0,
    this.invoiceIds = const [],
    this.createdAt,
    this.closedAt,
    this.closedByName = '',
  });

  final String id;

  /// رقم تسلسلي لكل فرع (يظهر للموظف مثل: #0012)
  final int orderNumber;
  final String branchId;
  final String customerPhone;

  /// سيارات الطلب (واحدة أو أكثر).
  final List<CarItem> cars;

  /// الموظف الذي فتح الطلب (created_by).
  final String employeeName;
  final String employeeId;

  String get createdByName => employeeName;
  String get createdById => employeeId;

  final OrderStatus status;
  final double taxRate;
  final Discount discount;

  /// إجمالي ما دُفع حتى الآن، وما خُصم منه (لتوزيع الخصم على الدفعات).
  final double paidAmount;
  final double paidDiscount;

  /// فواتير الطلب (فاتورة لكل دفعة).
  final List<String> invoiceIds;

  final DateTime? createdAt;
  final DateTime? closedAt;
  final String closedByName;

  String get displayNumber => '#${orderNumber.toString().padLeft(4, '0')}';

  CarItem? get _first => cars.isEmpty ? null : cars.first;

  /// أول سيارة (للتوافق مع الشاشات والحقول القديمة).
  String get carNumber => _first?.carNumber ?? '';
  String get carCode => _first?.carCode ?? '';
  VehicleType get vehicleType => _first?.vehicleType ?? VehicleType.saloon;

  /// أرقام كل السيارات. مثال: 12345 أ، 9988 ب
  String get carDisplay =>
      cars.map((c) => c.carDisplay).where((c) => c.isNotEmpty).join(tr('، ', ', '));

  /// كل الخدمات (من كل السيارات).
  List<InvoiceItem> get items => [for (final car in cars) ...car.pricedServices];

  OrderTotals get totals => OrderTotals.of(items, taxRate, discount);

  int get itemCount => items.fold(0, (running, item) => running + item.quantity);

  String get itemsSummary => items
      .map(
        (item) => item.quantity > 1 ? '${item.displayLabel} ×${item.quantity}' : item.displayLabel,
      )
      .join(tr('، ', ', '));

  List<CarItem> get unpaidCars => cars.where((c) => !c.isPaid).toList();

  bool get allPaid => cars.isNotEmpty && cars.every((c) => c.isPaid);
  bool get allNotified => cars.isNotEmpty && cars.every((c) => c.isNotified);

  OrderPaymentState get paymentState => allPaid
      ? OrderPaymentState.paid
      : cars.any((c) => c.isPaid)
      ? OrderPaymentState.partial
      : OrderPaymentState.unpaid;

  double get remainingAmount =>
      allPaid ? 0 : Formatters.roundMoney((totals.total - paidAmount).clamp(0, double.infinity));

  /// أسماء من استلموا الدفعات.
  String get paidByNames =>
      cars.where((c) => c.isPaid).map((c) => c.paidByName).toSet().join(tr('، ', ', '));

  factory OrderModel.fromMap(String id, Map<String, dynamic> map) {
    final rawCars = map['car_items'];
    final cars = <CarItem>[];
    if (rawCars is List && rawCars.isNotEmpty) {
      for (var i = 0; i < rawCars.length; i++) {
        final car = rawCars[i];
        if (car is Map) cars.add(CarItem.fromMap(Map<String, dynamic>.from(car), index: i));
      }
    } else {
      // طلب قديم (سيارة واحدة): car_number + items
      final rawItems = map['items'];
      final legacyPaid = OrderStatus.fromValue(map['status']) == OrderStatus.completed;
      cars.add(
        CarItem(
          id: 'car_0',
          carNumber: parseString(map['car_number']),
          carCode: parseString(map['car_code']),
          vehicleType: VehicleType.fromValue(map['vehicle_type']),
          services: [
            if (rawItems is List)
              for (final item in rawItems)
                if (item is Map) InvoiceItem.fromMap(Map<String, dynamic>.from(item)),
          ],
          isPaid: legacyPaid,
          paidByName: parseString(map['paid_by_name']),
          paidById: parseString(map['paid_by_id']),
          invoiceNumber: map['invoice_number'] == null ? null : parseString(map['invoice_number']),
          invoiceId: map['invoice_id'] == null ? null : parseString(map['invoice_id']),
        ),
      );
    }
    final rawInvoices = map['invoice_ids'];
    return OrderModel(
      id: id,
      orderNumber: parseInt(map['order_number']),
      branchId: parseString(map['branch_id']),
      customerPhone: parseString(map['customer_phone']),
      cars: cars,
      employeeName: parseString(map['created_by_name'] ?? map['employee_name']),
      employeeId: parseString(map['created_by_id'] ?? map['employee_id']),
      status: OrderStatus.fromValue(map['status']),
      taxRate: parseDouble(map['tax_rate']),
      discount: Discount.fromMap(map),
      paidAmount: parseDouble(map['paid_amount']),
      paidDiscount: parseDouble(map['paid_discount']),
      invoiceIds: [
        if (rawInvoices is List)
          for (final id in rawInvoices) id.toString(),
        if (rawInvoices is! List && map['invoice_id'] != null) parseString(map['invoice_id']),
      ],
      createdAt: parseDateTime(map['created_at']) ?? parseDateTime(map['created_at_local']),
      closedAt: parseDateTime(map['closed_at']),
      closedByName: parseString(map['closed_by_name']),
    );
  }

  factory OrderModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      OrderModel.fromMap(doc.id, doc.data() ?? const <String, dynamic>{});

  /// الحقول القابلة للتعديل (بدون الرقم والحالة والتواريخ).
  /// تُكتب أيضاً الحقول القديمة (car_number، items) للتوافق والتقارير.
  Map<String, dynamic> toEditableMap() {
    final totals = this.totals;
    return {
      'branch_id': branchId,
      'customer_phone': customerPhone,
      'car_items': cars.map((car) => car.toMap()).toList(),
      'car_number': carNumber,
      'car_code': carCode,
      'vehicle_type': vehicleType.value,
      'items': items.map((item) => item.toMap()).toList(),
      'tax_rate': totals.taxRate,
      ...discount.toMap(),
      'discount_amount': totals.discountAmount,
      'subtotal': totals.subtotal,
      'tax_amount': totals.taxAmount,
      'total_amount': totals.total,
    };
  }

  OrderModel copyWith({
    String? id,
    int? orderNumber,
    List<CarItem>? cars,
    double? taxRate,
    Discount? discount,
    String? employeeName,
    String? employeeId,
    OrderStatus? status,
    double? paidAmount,
    double? paidDiscount,
    List<String>? invoiceIds,
  }) {
    return OrderModel(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      branchId: branchId,
      customerPhone: customerPhone,
      cars: cars ?? this.cars,
      employeeName: employeeName ?? this.employeeName,
      employeeId: employeeId ?? this.employeeId,
      status: status ?? this.status,
      taxRate: taxRate ?? this.taxRate,
      discount: discount ?? this.discount,
      paidAmount: paidAmount ?? this.paidAmount,
      paidDiscount: paidDiscount ?? this.paidDiscount,
      invoiceIds: invoiceIds ?? this.invoiceIds,
      createdAt: createdAt,
      closedAt: closedAt,
      closedByName: closedByName,
    );
  }
}
