import 'package:cloud_firestore/cloud_firestore.dart';

import 'model_utils.dart';

/// تقييم عميل من صفحة الويب — المجموعة: `ratings/{orderId أو معرّف تلقائي}`
class RatingModel {
  const RatingModel({
    required this.id,
    required this.branchId,
    required this.stars,
    this.orderId = '',
    this.phone = '',
    this.carNumbers = '',
    this.employeeName = '',
    this.tags = const [],
    this.comment = '',
    this.createdAt,
  });

  final String id;
  final String branchId;
  final int stars;
  final String orderId;
  final String phone;
  final String carNumbers;
  final String employeeName;
  final List<String> tags;
  final String comment;
  final DateTime? createdAt;

  bool get hasComment => comment.trim().isNotEmpty;

  factory RatingModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    final rawTags = map['tags'];
    return RatingModel(
      id: doc.id,
      branchId: parseString(map['branch_id']),
      stars: parseInt(map['stars']).clamp(1, 5),
      orderId: parseString(map['order_id']),
      phone: parseString(map['phone']),
      carNumbers: parseString(map['car_numbers']),
      employeeName: parseString(map['employee_name']),
      tags: [
        if (rawTags is List)
          for (final t in rawTags) t.toString(),
      ],
      comment: parseString(map['comment']),
      createdAt: parseDateTime(map['created_at']),
    );
  }
}
