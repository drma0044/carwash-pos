import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_settings.dart';
import 'model_utils.dart';

/// نوع العنصر المحذوف.
enum TrashType {
  service('service', 'خدمة', 'Service', 'الخدمات', 'Services'),
  invoice('invoice', 'فاتورة', 'Invoice', 'الفواتير', 'Invoices'),
  user('user', 'مستخدم', 'User', 'المستخدمون', 'Users'),
  order('order', 'طلب', 'Order', 'الطلبات', 'Orders');

  const TrashType(this.value, this.labelAr, this.labelEn, this.pluralAr, this.pluralEn);

  final String value;
  final String labelAr;
  final String labelEn;
  final String pluralAr;
  final String pluralEn;

  String get label => tr(labelAr, labelEn);
  String get pluralLabel => tr(pluralAr, pluralEn);

  static TrashType fromValue(Object? value) {
    for (final type in values) {
      if (type.value == value) return type;
    }
    return service;
  }
}

/// عنصر في سلة المحذوفات — المجموعة: `trash/{id}`
///
/// يحفظ نسخة كاملة من المستند الأصلي ومساره، لاستعادته كما كان.
class TrashItem {
  const TrashItem({
    required this.id,
    required this.type,
    required this.path,
    required this.data,
    required this.title,
    this.subtitle = '',
    this.deletedBy = '',
    this.deletedAt,
    this.reassignToId,
    this.reassignToName,
  });

  /// للموظف المحذوف: الأدمن المؤكَّد الذي تُنقل إليه طلباته عند الحذف النهائي.
  final String? reassignToId;
  final String? reassignToName;

  final String id;
  final TrashType type;

  /// المسار الأصلي مثل: services/abc أو branches/north/invoices/xyz
  final String path;

  /// بيانات المستند الأصلي كما كانت لحظة الحذف.
  final Map<String, dynamic> data;

  final String title;
  final String subtitle;
  final String deletedBy;
  final DateTime? deletedAt;

  factory TrashItem.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    final data = map['data'];
    return TrashItem(
      id: doc.id,
      type: TrashType.fromValue(map['type']),
      path: parseString(map['path']),
      data: data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
      title: parseString(map['title']),
      subtitle: parseString(map['subtitle']),
      deletedBy: parseString(map['deleted_by']),
      deletedAt: parseDateTime(map['deleted_at']),
      reassignToId: map['reassign_to_id'] == null ? null : parseString(map['reassign_to_id']),
      reassignToName: map['reassign_to_name'] == null ? null : parseString(map['reassign_to_name']),
    );
  }
}
