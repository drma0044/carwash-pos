import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_settings.dart';
import 'app_enums.dart';
import 'model_utils.dart';

/// خدمة خاصة بفرع واحد، متوفرة للسيارة الصغيرة و/أو الكبيرة بسعر لكل فئة.
/// المجموعة: `services/{id}`
///
/// ```
/// branch_id:     north | south
/// name:          الاسم العربي (يُطبع في الفاتورة)
/// name_en:       الاسم الإنجليزي (لواجهة الإنجليزية)
/// price_saloon:  سعر السيارة الصغيرة، أو null إذا لم تكن متوفرة لها
/// price_pickup:  سعر السيارة الكبيرة، أو null إذا لم تكن متوفرة لها
/// ```
class ServiceModel {
  const ServiceModel({
    required this.id,
    required this.branchId,
    required this.nameAr,
    this.nameEn = '',
    this.saloonPrice,
    this.pickupPrice,
    this.isActive = true,
    this.sortOrder = 0,
    this.createdAt,
  });

  final String id;
  final String branchId;

  /// الاسم العربي الثابت (يُحفظ في الفاتورة ويُطبع في الـ PDF).
  final String nameAr;
  final String nameEn;

  /// null = الخدمة غير متوفرة لهذه الفئة.
  final double? saloonPrice;
  final double? pickupPrice;

  /// الخدمات الموقوفة لا تظهر في واجهة الموظف.
  final bool isActive;

  final int sortOrder;
  final DateTime? createdAt;

  /// الاسم بلغة الواجهة (يرجع للعربي إذا لم يُدخل اسم إنجليزي).
  String get name => tr(nameAr, nameEn.trim().isEmpty ? nameAr : nameEn);

  double? priceFor(VehicleType type) => type == VehicleType.saloon ? saloonPrice : pickupPrice;

  bool availableFor(VehicleType type) => priceFor(type) != null;

  /// مستند بصيغة قديمة (قبل ربط الخدمات بالفروع) يحتاج ترحيلاً.
  static bool needsMigration(Map<String, dynamic> map) => map['branch_id'] == null;

  static double? _price(Object? value) => value == null ? null : parseDouble(value);

  factory ServiceModel.fromMap(String id, Map<String, dynamic> map) {
    return ServiceModel(
      id: id,
      branchId: parseString(map['branch_id']),
      nameAr: parseString(map['name']),
      nameEn: parseString(map['name_en']),
      saloonPrice: _price(map['price_saloon']),
      pickupPrice: _price(map['price_pickup']),
      isActive: parseBool(map['is_active'], true),
      sortOrder: parseInt(map['sort_order']),
      createdAt: parseDateTime(map['created_at']),
    );
  }

  factory ServiceModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      ServiceModel.fromMap(doc.id, doc.data() ?? const <String, dynamic>{});

  Map<String, dynamic> toMap() => {
    'id': id,
    'branch_id': branchId,
    'name': nameAr,
    'name_en': nameEn,
    'price_saloon': saloonPrice,
    'price_pickup': pickupPrice,
    'is_active': isActive,
    'sort_order': sortOrder,
  };

  ServiceModel copyWith({
    String? id,
    String? branchId,
    String? nameAr,
    String? nameEn,
    double? Function()? saloonPrice,
    double? Function()? pickupPrice,
    bool? isActive,
    int? sortOrder,
    DateTime? createdAt,
  }) {
    return ServiceModel(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      saloonPrice: saloonPrice != null ? saloonPrice() : this.saloonPrice,
      pickupPrice: pickupPrice != null ? pickupPrice() : this.pickupPrice,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// ترتيب الخدمات حسب sort_order ثم الاسم.
  static int compare(ServiceModel a, ServiceModel b) {
    final byOrder = a.sortOrder.compareTo(b.sortOrder);
    return byOrder != 0 ? byOrder : a.nameAr.compareTo(b.nameAr);
  }
}
