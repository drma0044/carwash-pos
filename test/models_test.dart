import 'package:carwash_pos/core/app_constants.dart';
import 'package:carwash_pos/core/app_settings.dart';
import 'package:carwash_pos/core/business_config.dart';
import 'package:carwash_pos/models/app_enums.dart';
import 'package:carwash_pos/models/customer_model.dart';
import 'package:carwash_pos/models/invoice_model.dart';
import 'package:carwash_pos/models/order_model.dart';
import 'package:carwash_pos/core/formatters.dart';
import 'package:carwash_pos/models/service_model.dart';
import 'package:carwash_pos/models/user_model.dart';
import 'package:carwash_pos/services/firestore_service.dart';
import 'package:carwash_pos/services/thank_you_message.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// الاختبارات مبنية على الفرعين التجريبيين في business.json
final north = Branch.tryParse('north')!;
final south = Branch.tryParse('south')!;

void main() {
  setUp(() => AppSettings.instance.debugSet(language: AppLanguage.arabic));

  test('seed data contains the 8 approved services with correct prices', () {
    final seed = FirestoreService.seedServices;
    expect(seed, hasLength(8));
    expect(seed.first, ('غسيل خارجي', 'Exterior wash', 1.0, 1.5));
    expect(seed[5], ('نانو سيراميك', 'Nano ceramic', 60.0, 70.0));
    expect(seed.last, ('تلميع المحرك', 'Engine polish', 3.0, 4.0));
  });

  test('UserModel round trip and admin branch default', () {
    const user = UserModel(
      id: 'u1',
      name: 'أحمد',
      pin: '0420',
      role: UserRole.employee,
      branch: 'south',
    );
    final copy = UserModel.fromMap('u1', user.toMap());
    expect(copy.name, 'أحمد');
    expect(copy.pin, '0420');
    expect(copy.role, UserRole.employee);
    expect(copy.branch, 'south');
    expect(copy.isActive, isTrue);

    final admin = UserModel.fromMap('a', {'name': 'x', 'pin': 1234, 'role': 'admin'});
    expect(admin.pin, '1234'); // رقم مخزن كـ int يُقرأ كنص
    expect(admin.branch, Branch.allBranchesId);
    expect(admin.branchName, 'جميع الفروع');
  });

  test('ServiceModel has one branch and an optional price per car size', () {
    const service = ServiceModel(
      id: 's',
      branchId: 'north',
      nameAr: 'تلميع خارجي',
      nameEn: 'Exterior polish',
      saloonPrice: 17,
      pickupPrice: null,
    );
    final copy = ServiceModel.fromMap('s', service.toMap());
    expect(copy.branchId, 'north');
    expect(copy.priceFor(VehicleType.saloon), 17);
    expect(copy.availableFor(VehicleType.pickup4x4), isFalse);
    expect(copy.name, 'تلميع خارجي');
    AppSettings.instance.debugSet(language: AppLanguage.english);
    expect(copy.name, 'Exterior polish');
    // بدون اسم إنجليزي يُعرض الاسم العربي
    expect(copy.copyWith(nameEn: '').name, 'تلميع خارجي');
    AppSettings.instance.debugSet(language: AppLanguage.arabic);
    expect(copy.copyWith(pickupPrice: () => 22).priceFor(VehicleType.pickup4x4), 22);
  });

  test('services without a branch are flagged for migration', () {
    expect(
      ServiceModel.needsMigration({'name': 'x', 'vehicle_type': 'saloon', 'price': 1}),
      isTrue,
    );
    expect(ServiceModel.needsMigration({'name': 'x', 'branch_id': 'south'}), isFalse);
    expect(FirestoreService.englishNameFor('غسيل خارجي+داخلي'), 'Exterior + interior wash');
    expect(FirestoreService.englishNameFor('شيء آخر'), '');
  });

  test('invoice items keep the Arabic name for the PDF and show English in the UI', () {
    final item = InvoiceItem.fromMap({
      'service_id': 'a',
      'name': 'نانو سيراميك',
      'name_en': 'Nano ceramic',
      'price': 60,
    });
    expect(item.displayName, 'نانو سيراميك');
    AppSettings.instance.debugSet(language: AppLanguage.english);
    expect(item.displayName, 'Nano ceramic');
    AppSettings.instance.debugSet(language: AppLanguage.arabic);
    expect(InvoiceItem.fromMap({'name': 'x', 'price': 1}).toMap().containsKey('name_en'), isFalse);
  });

  test('labels follow the selected language', () {
    AppSettings.instance.debugSet(language: AppLanguage.english);
    expect(north.name, north.nameEn);
    expect(VehicleType.pickup4x4.label, 'Large car (4x4 / SUV)');
    expect(VehicleType.saloon.shortLabel, 'Small car');
    expect(PaymentMethod.cash.label, 'Cash');
    AppSettings.instance.debugSet(language: AppLanguage.arabic);
    expect(north.name, north.nameAr);
    expect(PaymentMethod.cash.label, 'كاش');
    // أسماء الـ PDF ثابتة بالعربية مهما كانت لغة الواجهة
    AppSettings.instance.debugSet(language: AppLanguage.english);
    expect(Branch.arabicName('south'), south.nameAr);
    expect(VehicleType.saloon.labelAr, 'سيارة صالون');
    AppSettings.instance.debugSet(language: AppLanguage.arabic);
  });

  test('InvoiceModel numbering, mapping and display helpers', () {
    expect(InvoiceModel.formatInvoiceNumber(north, 7), '${north.invoicePrefix}-000007');
    expect(InvoiceModel.formatInvoiceNumber(south, 123456), '${south.invoicePrefix}-123456');

    final created = DateTime(2026, 11, 9, 10, 15);
    final invoice = InvoiceModel(
      id: 'i1',
      invoiceNumber: 'NTH-000001',
      customerPhone: '96891234567',
      carNumber: '12345',
      carCode: 'أ ب',
      vehicleType: VehicleType.pickup4x4,
      servicesList: const [
        InvoiceItem(serviceId: 'service_1', name: 'غسيل خارجي', price: 1.5),
        InvoiceItem(serviceId: 'service_8', name: 'تلميع المحرك', price: 4),
      ],
      totalAmount: 5.5,
      paymentMethod: PaymentMethod.visa,
      employeeName: 'سالم',
      employeeId: 'e1',
      branchId: 'north',
      createdAt: created,
    );

    final map = invoice.toMap();
    expect(map['vehicle_type'], 'pickup_4x4');
    expect(map['payment_method'], 'visa');
    expect(map['created_at'], isA<Timestamp>());

    final copy = InvoiceModel.fromMap('i1', map);
    expect(copy.servicesList, hasLength(2));
    expect(copy.totalAmount, 5.5);
    expect(copy.createdAt, created);
    expect(copy.carDisplay, '12345 أ ب');
    expect(copy.servicesSummary, 'غسيل خارجي، تلميع المحرك');
    expect(copy.branchName, north.nameAr);
    expect(copy.pdfFileName, 'Invoice_NTH-000001.pdf');
    expect(copy.whatsappStatus, WhatsAppStatus.pending);
  });

  test('CustomerModel parsing', () {
    final customer = CustomerModel.fromMap('96891234567', {
      'car_number': '555',
      'car_code': 'AB',
      'visits': 3,
      'total_spent': 40.5,
      'vehicle_type': 'saloon',
      'last_visit': Timestamp.fromDate(DateTime(2026, 11, 1)),
    });
    expect(customer.phone, '96891234567');
    expect(customer.visits, 3);
    expect(customer.carDisplay, '555 AB');
    expect(customer.lastVehicleType, VehicleType.saloon);
    expect(customer.lastVisit, DateTime(2026, 11, 1));
  });

  test('order totals: quantity × price, tax rate on subtotal', () {
    const items = [
      InvoiceItem(serviceId: 'a', name: 'غسيل خارجي', price: 1.5, quantity: 2),
      InvoiceItem(serviceId: 'b', name: 'تلميع المحرك', price: 4),
    ];
    final noTax = OrderTotals.of(items, 0);
    expect(noTax.subtotal, 7.0);
    expect(noTax.taxAmount, 0);
    expect(noTax.total, 7.0);

    final vat = OrderTotals.of(items, 5);
    expect(vat.taxAmount, 0.35);
    expect(vat.total, 7.35);
    expect(Formatters.percent(5), '5%');
    expect(Formatters.percent(2.5), '2.5%');
  });

  test('order and invoice items round trip with quantity; old items default to 1', () {
    const order = OrderModel(
      id: 'o1',
      orderNumber: 12,
      branchId: 'north',
      customerPhone: '96891234567',
      cars: [
        CarItem(
          id: 'c1',
          carNumber: '1234',
          vehicleType: VehicleType.pickup4x4,
          services: [InvoiceItem(serviceId: 'a', name: 'نانو سيراميك', price: 70, quantity: 3)],
        ),
      ],
      employeeName: 'Ali',
      taxRate: 5,
    );
    expect(order.displayNumber, '#0012');
    final map = order.toEditableMap();
    expect(map['total_amount'], 220.5);
    final copy = OrderModel.fromMap('o1', {...map, 'order_number': 12, 'status': 'open'});
    expect(copy.items.single.quantity, 3);
    expect(copy.items.single.vehicleType, VehicleType.pickup4x4);
    expect(copy.status, OrderStatus.pending);
    expect(OrderStatus.fromValue('open'), OrderStatus.pending);
    expect(OrderStatus.fromValue('paid'), OrderStatus.completed);
    expect(InvoiceItem.fromMap({'name': 'x', 'price': 2}).quantity, 1);
  });

  test('multi-car order: per-car subtotal, payment state and notification round trip', () {
    final order = OrderModel(
      id: 'o2',
      orderNumber: 3,
      branchId: 'south',
      customerPhone: '96890000000',
      employeeName: 'سالم',
      cars: [
        const CarItem(
          id: 'a',
          carNumber: '12345',
          carCode: 'أ',
          vehicleType: VehicleType.saloon,
          services: [InvoiceItem(serviceId: 's', name: 'غسيل', price: 1, quantity: 2)],
        ),
        CarItem(
          id: 'b',
          carNumber: '9988',
          vehicleType: VehicleType.pickup4x4,
          services: const [InvoiceItem(serviceId: 's', name: 'غسيل', price: 1.5)],
          isPaid: true,
          paymentMethod: PaymentMethod.visa,
          paidByName: 'علي',
          paidAmount: 1.5,
          isNotified: true,
          notifiedAt: DateTime(2026, 11, 11, 10, 30),
        ),
      ],
      paidAmount: 1.5,
    );
    expect(order.cars.first.subtotal, 2);
    expect(order.totals.total, 3.5);
    expect(order.paymentState, OrderPaymentState.partial);
    expect(order.remainingAmount, 2);
    expect(order.unpaidCars.single.id, 'a');
    expect(order.allNotified, isFalse);

    final copy = OrderModel.fromMap('o2', order.toEditableMap()..['paid_amount'] = 1.5);
    expect(copy.cars, hasLength(2));
    expect(copy.cars.last.isPaid, isTrue);
    expect(copy.cars.last.paymentMethod, PaymentMethod.visa);
    expect(copy.cars.last.notifiedAt, DateTime(2026, 11, 11, 10, 30));
    // الحقول القديمة تُكتب للتوافق
    expect(order.toEditableMap()['car_number'], '12345');
    expect((order.toEditableMap()['items'] as List), hasLength(2));
  });

  test('legacy single-car orders are read as one car', () {
    final legacy = OrderModel.fromMap('x', {
      'customer_phone': '96890000000',
      'car_number': '555',
      'vehicle_type': 'saloon',
      'status': 'pending',
      'items': [
        {'service_id': 's', 'name': 'غسيل', 'price': 1, 'quantity': 1},
      ],
    });
    expect(legacy.cars, hasLength(1));
    expect(legacy.carNumber, '555');
    expect(legacy.cars.first.isPaid, isFalse);
    expect(legacy.totals.total, 1);
  });

  test('customer cars: legacy single car and search by any car', () {
    final legacy = CustomerModel.fromMap('96891234567', {
      'phone': '96891234567',
      'car_number': '1111',
      'vehicle_type': 'saloon',
    });
    expect(legacy.cars.single.carNumber, '1111');
    final multi = CustomerModel.fromMap('96891234567', {
      'phone': '96891234567',
      'cars': [
        {'car_number': '1111', 'car_code': 'أ', 'vehicle_type': 'saloon'},
        {'car_number': '9988', 'car_code': 'ب', 'vehicle_type': 'pickup_4x4'},
      ],
    });
    expect(multi.cars, hasLength(2));
    expect(multi.matches('9988'), isTrue);
    expect(multi.matches('9123'), isTrue);
    expect(multi.matches('7777'), isFalse);
  });

  test('discount is applied before tax and never exceeds the subtotal', () {
    const items = [InvoiceItem(serviceId: 'a', name: 'x', price: 10, quantity: 2)];
    final pct = OrderTotals.of(items, 5, const Discount(DiscountType.percent, 10));
    expect(pct.subtotal, 20);
    expect(pct.discountAmount, 2);
    expect(pct.taxAmount, 0.9); // 5% من 18
    expect(pct.total, 18.9);

    final fixed = OrderTotals.of(items, 0, const Discount(DiscountType.amount, 50));
    expect(fixed.discountAmount, 20);
    expect(fixed.total, 0);
    expect(Discount.none.isNone, isTrue);
  });

  test('cart keeps small and large car lines of the same service separate', () {
    const small = InvoiceItem(
      serviceId: 's1',
      name: 'غسيل خارجي',
      nameEn: 'Exterior wash',
      price: 1,
      vehicleType: VehicleType.saloon,
    );
    const large = InvoiceItem(
      serviceId: 's1',
      name: 'غسيل خارجي',
      nameEn: 'Exterior wash',
      price: 1.5,
      vehicleType: VehicleType.pickup4x4,
    );
    expect(small.key, isNot(large.key));
    expect(small.labelAr, 'صالون - غسيل خارجي');
    AppSettings.instance.debugSet(language: AppLanguage.english);
    expect(large.displayLabel, 'Large car - Exterior wash');
    AppSettings.instance.debugSet(language: AppLanguage.arabic);
    final copy = InvoiceItem.fromMap(large.toMap());
    expect(copy.vehicleType, VehicleType.pickup4x4);
  });

  test('branches come from business.json, in the same order', () {
    expect(Branch.values.map((b) => b.id), BusinessConfig.branches.map((b) => b.id));
    expect(Branch.only, isNull);
    expect(Branch.tryParse('unknown'), isNull);
  });

  test('business activity name follows the branch', () {
    expect(BusinessInfo.activityArFor('south'), south.activityAr);
    expect(BusinessInfo.activityArFor(null), BusinessConfig.activityAr);
    expect(BusinessInfo.activityArFor('north'), north.activityAr);
  });

  test('invoice keeps who opened the order and who paid', () {
    final invoice = InvoiceModel.fromMap('i', {
      'invoice_number': 'NTH-000001',
      'employee_name': 'علي',
      'created_by_name': 'سالم',
      'total_amount': 1,
    });
    expect(invoice.openedByName, 'سالم');
    expect(invoice.paidByName, 'علي');
    // الفواتير القديمة بدون created_by: من فتح = من دفع
    expect(InvoiceModel.fromMap('x', {'employee_name': 'علي'}).openedByName, 'علي');
    expect(WhatsAppStatus.fromValue('skipped'), WhatsAppStatus.skipped);
  });

  test('customers have their own collection id: branch + phone', () {
    expect(FirestoreService.customerId('north', '96891234567'), 'north_96891234567');
  });

  test('thank-you message has branch name, cars and rating link with order data', () {
    final message = thankYouMessage(
      branchId: 'south',
      orderId: 'ord1',
      phone: '96890000000',
      carNumbers: ['5555', '6666 ب'],
      employeeName: 'أحمد',
    );
    expect(message, contains(south.activityAr));
    expect(message, contains('5555، 6666 ب'));
    final link = Uri.parse(message.split('\n').last);
    expect(link.host, Uri.parse(BusinessConfig.ratingPage).host);
    expect(link.queryParameters['b'], 'south');
    expect(link.queryParameters['o'], 'ord1');
    expect(link.queryParameters['p'], '96890000000');
    expect(link.queryParameters['e'], 'أحمد');
  });
}
