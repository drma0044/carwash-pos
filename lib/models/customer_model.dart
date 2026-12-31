import 'package:cloud_firestore/cloud_firestore.dart';

import 'app_enums.dart';
import 'model_utils.dart';

/// سيارة مسجلة في ملف العميل.
class CustomerCar {
  const CustomerCar({required this.carNumber, this.carCode = '', required this.vehicleType});

  final String carNumber;
  final String carCode;
  final VehicleType vehicleType;

  String get carDisplay => carCode.isEmpty ? carNumber : '$carNumber $carCode';

  /// مفتاح المقارنة (بدون مسافات) لمنع تكرار نفس السيارة.
  String get key => normalizeCarKey(carNumber, carCode);

  static String normalizeCarKey(String number, String code) =>
      '${number.replaceAll(' ', '')}|${code.replaceAll(' ', '')}'.toUpperCase();

  factory CustomerCar.fromMap(Map<String, dynamic> map) => CustomerCar(
    carNumber: parseString(map['car_number']),
    carCode: parseString(map['car_code']),
    vehicleType: VehicleType.fromValue(map['vehicle_type']),
  );

  Map<String, dynamic> toMap() => {
    'car_number': carNumber,
    'car_code': carCode,
    'vehicle_type': vehicleType.value,
  };
}

/// عميل الفرع — المسار: `branches/{branchId}/customers/{phone}`
/// معرّف المستند هو رقم الهاتف بالصيغة الدولية لمنع تكرار الأرقام.
class CustomerModel {
  const CustomerModel({
    required this.phone,
    required this.branchId,
    this.carNumber = '',
    this.carCode = '',
    this.lastVehicleType,
    this.visits = 0,
    this.totalSpent = 0,
    this.lastVisit,
    this.createdAt,
    this.lastInvoiceNumber,
    this.cars = const [],
  });

  /// كل سيارات العميل (الأحدث أولاً). العملاء القدامى: سيارة واحدة من car_number.
  final List<CustomerCar> cars;

  final String phone;
  final String branchId;
  final String carNumber;
  final String carCode;
  final VehicleType? lastVehicleType;
  final int visits;
  final double totalSpent;
  final DateTime? lastVisit;
  final DateTime? createdAt;
  final String? lastInvoiceNumber;

  String get carDisplay => carCode.isEmpty ? carNumber : '$carNumber $carCode';

  factory CustomerModel.fromMap(String phone, Map<String, dynamic> map) {
    return CustomerModel(
      phone: parseString(map['phone'], phone),
      branchId: parseString(map['branch_id']),
      carNumber: parseString(map['car_number']),
      carCode: parseString(map['car_code']),
      lastVehicleType: map['vehicle_type'] == null
          ? null
          : VehicleType.fromValue(map['vehicle_type']),
      visits: parseInt(map['visits']),
      totalSpent: parseDouble(map['total_spent']),
      lastVisit: parseDateTime(map['last_visit']),
      createdAt: parseDateTime(map['created_at']),
      lastInvoiceNumber: map['last_invoice_number'] == null
          ? null
          : parseString(map['last_invoice_number']),
      cars: carsFromMap(map),
    );
  }

  static List<CustomerCar> carsFromMap(Map<String, dynamic> map) {
    final raw = map['cars'];
    if (raw is List && raw.isNotEmpty) {
      return [
        for (final car in raw)
          if (car is Map) CustomerCar.fromMap(Map<String, dynamic>.from(car)),
      ];
    }
    final number = parseString(map['last_car_number'] ?? map['car_number']);
    if (number.isEmpty) return const [];
    return [
      CustomerCar(
        carNumber: number,
        carCode: parseString(map['car_code']),
        vehicleType: VehicleType.fromValue(map['vehicle_type']),
      ),
    ];
  }

  /// هل يطابق البحث رقم الهاتف أو أي سيارة للعميل؟
  bool matches(String query) {
    final q = query.trim().toLowerCase().replaceAll(' ', '');
    if (q.isEmpty) return true;
    final digits = q.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty && phone.contains(digits)) return true;
    return cars.any((car) => car.carDisplay.toLowerCase().replaceAll(' ', '').contains(q));
  }

  factory CustomerModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      // معرّف المستند: {branchId}_{phone}
      CustomerModel.fromMap(doc.id.split('_').last, doc.data() ?? const <String, dynamic>{});

  Map<String, dynamic> toMap() => {
    'phone': phone,
    'branch_id': branchId,
    'car_number': carNumber,
    'car_code': carCode,
    if (lastVehicleType != null) 'vehicle_type': lastVehicleType!.value,
    'visits': visits,
    'total_spent': totalSpent,
    if (lastVisit != null) 'last_visit': Timestamp.fromDate(lastVisit!),
    if (lastInvoiceNumber != null) 'last_invoice_number': lastInvoiceNumber,
  };
}
