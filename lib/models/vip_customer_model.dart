import 'package:cloud_firestore/cloud_firestore.dart';

import 'model_utils.dart';

/// عميل مميز (بطاقة ولاء) — المجموعة: `vip_customers/{phone}_{branch}`.
/// بطاقة ونجوم مستقلة لكل فرع.
/// الكتابة من خادم الولاء فقط؛ التطبيق يقرأ.
class VipCustomerModel {
  const VipCustomerModel({
    required this.id,
    required this.phone,
    required this.name,
    required this.branchId,
    this.walletAdded = false,
    this.stars = 0,
    this.hasFreeWash = false,
    this.totalStars = 0,
    this.freeWashesUsed = 0,
    this.shareUrl = '',
    this.syncPending = false,
    this.lastScanAt,
    this.createdAt,
  });

  static const int goal = 5;

  final String id;
  final String phone;
  final String name;
  final String branchId;

  /// البطاقة موجودة في محفظة العميل (حسب آخر فحص من الخادم).
  final bool walletAdded;
  final int stars;
  final bool hasFreeWash;
  final int totalStars;
  final int freeWashesUsed;

  /// رابط البطاقة الأصلي (Apple Wallet / Google Wallet).
  final String shareUrl;

  /// النجوم محفوظة لكن البطاقة في المحفظة لم تتحدث بعد.
  final bool syncPending;
  final DateTime? lastScanAt;
  final DateTime? createdAt;

  factory VipCustomerModel.fromMap(String id, Map<String, dynamic> map) => VipCustomerModel(
    id: id,
    phone: parseString(map['phone'], id),
    name: parseString(map['name']),
    branchId: parseString(map['branch_id']),
    walletAdded: parseBool(map['wallet_added']),
    stars: parseInt(map['stars_count']).clamp(0, goal),
    hasFreeWash: parseBool(map['has_free_wash']),
    totalStars: parseInt(map['total_stars']),
    freeWashesUsed: parseInt(map['free_washes_used']),
    shareUrl: parseString(map['share_url']),
    syncPending: parseBool(map['pass_sync_pending']),
    lastScanAt: parseDateTime(map['last_scan_at']),
    createdAt: parseDateTime(map['created_at']),
  );

  factory VipCustomerModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      VipCustomerModel.fromMap(doc.id, doc.data() ?? const {});

  bool matches(String query) {
    final text = query.trim().toLowerCase();
    if (text.isEmpty) return true;
    final digits = text.replaceAll(RegExp(r'\D'), '');
    return name.toLowerCase().contains(text) || (digits.isNotEmpty && phone.contains(digits));
  }
}

/// نوع حركة المسح.
enum VipEventType {
  star,
  completed,
  redeemed;

  static VipEventType fromValue(Object? value) =>
      values.firstWhere((t) => t.name == value, orElse: () => star);
}

/// حركة في سجل العميل، أو نتيجة آخر مسح على شاشة الكاشير (`qr_results/{deviceId}`).
class VipEvent {
  const VipEvent({
    required this.id,
    required this.type,
    required this.stars,
    this.hasFreeWash = false,
    this.name = '',
    this.phone = '',
    this.branchId = '',
    this.staffName = '',
    this.createdAt,
  });

  final String id;
  final VipEventType type;
  final int stars;
  final bool hasFreeWash;
  final String name;
  final String phone;
  final String branchId;
  final String staffName;
  final DateTime? createdAt;

  factory VipEvent.fromMap(String id, Map<String, dynamic> map) => VipEvent(
    id: parseString(map['event_id'], id),
    type: VipEventType.fromValue(map['type']),
    stars: parseInt(map['stars']),
    hasFreeWash: parseBool(map['has_free_wash']),
    name: parseString(map['name']),
    phone: parseString(map['phone']),
    branchId: parseString(map['branch_id']),
    staffName: parseString(map['staff_name']),
    createdAt: parseDateTime(map['created_at']),
  );
}

/// إشعار للأدمن والموظفين — `staff_notifications/{id}`.
class StaffNotification {
  const StaffNotification({
    required this.id,
    required this.title,
    required this.body,
    this.phone = '',
    this.createdAt,
  });

  final String id;
  final String title;
  final String body;
  final String phone;
  final DateTime? createdAt;

  factory StaffNotification.fromMap(String id, Map<String, dynamic> map) => StaffNotification(
    id: id,
    title: parseString(map['title']),
    body: parseString(map['body']),
    phone: parseString(map['phone']),
    createdAt: parseDateTime(map['created_at']),
  );
}

/// موقع فرع ونص إشعار القرب.
class LoyaltyLocation {
  const LoyaltyLocation({required this.latitude, required this.longitude, required this.text});

  final double latitude;
  final double longitude;
  final String text;
}

/// إعدادات الولاء. مفتاح الـ API يُكتب فقط، والخادم يعيد آخر 4 خانات منه.
class LoyaltySettings {
  const LoyaltySettings({
    required this.cooldownMinutes,
    required this.locations,
    this.apiKeyLast4 = '',
  });

  final int cooldownMinutes;
  final Map<String, LoyaltyLocation> locations;
  final String apiKeyLast4;

  factory LoyaltySettings.fromMap(Map<String, dynamic> map) => LoyaltySettings(
    cooldownMinutes: parseInt(map['cooldown_minutes'], 60),
    apiKeyLast4: parseString(map['api_key_last4']),
    locations: {
      for (final entry in (map['locations'] as Map? ?? const {}).entries)
        entry.key.toString(): LoyaltyLocation(
          latitude: parseDouble((entry.value as Map)['latitude']),
          longitude: parseDouble((entry.value as Map)['longitude']),
          text: parseString((entry.value as Map)['text']),
        ),
    },
  );

  Map<String, dynamic> toMap() => {
    'cooldown_minutes': cooldownMinutes,
    'locations': {
      for (final entry in locations.entries)
        entry.key: {
          'latitude': entry.value.latitude,
          'longitude': entry.value.longitude,
          'text': entry.value.text,
        },
    },
  };
}
