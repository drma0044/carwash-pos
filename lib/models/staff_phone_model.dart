import 'app_enums.dart';
import 'model_utils.dart';

/// بيانات الهاتف الذي يعمل عليه التطبيق.
class PhoneInfo {
  const PhoneInfo({required this.id, required this.model, required this.os});

  /// معرّف أندرويد: يبقى نفسه بعد حذف التطبيق وتثبيته، ويتغير بإعادة ضبط المصنع.
  final String id;
  final String model;
  final String os;
}

/// عامل مسجل على هاتف.
class PhoneOwner {
  const PhoneOwner({required this.userId, required this.userName, this.registeredAt});

  final String userId;
  final String userName;
  final DateTime? registeredAt;
}

/// هاتف دخل منه موظف أو أدمن، أو حُظر.
class StaffPhone {
  const StaffPhone({
    required this.id,
    required this.model,
    required this.os,
    this.blocked = false,
    this.isCurrent = false,
    this.lastLoginAt,
    this.lastUserName = '',
    this.lastRole,
    this.owners = const [],
  });

  final String id;
  final String model;
  final String os;
  final bool blocked;

  /// الهاتف الذي يستخدمه الأدمن الآن.
  final bool isCurrent;
  final DateTime? lastLoginAt;
  final String lastUserName;
  final UserRole? lastRole;
  final List<PhoneOwner> owners;

  factory StaffPhone.fromMap(Map<String, dynamic> map) => StaffPhone(
    id: parseString(map['id']),
    model: parseString(map['model']),
    os: parseString(map['os']),
    blocked: map['blocked'] == true,
    isCurrent: map['current'] == true,
    lastLoginAt: _date(map['last_login_at']),
    lastUserName: parseString(map['last_user_name']),
    lastRole: map['last_role'] == null ? null : UserRole.fromValue(map['last_role']),
    owners: [
      for (final owner in _list(map['owners']))
        PhoneOwner(
          userId: parseString(owner['user_id']),
          userName: parseString(owner['user_name']),
          registeredAt: _date(owner['registered_at']),
        ),
    ],
  );
}

/// هاتف حاول الدخول برمز عامل مسجل على هاتف آخر.
class DeniedPhone {
  const DeniedPhone({
    required this.phoneId,
    required this.model,
    required this.os,
    required this.userName,
    this.count = 1,
    this.at,
    this.blocked = false,
  });

  final String phoneId;
  final String model;
  final String os;
  final String userName;
  final int count;
  final DateTime? at;
  final bool blocked;

  factory DeniedPhone.fromMap(Map<String, dynamic> map) => DeniedPhone(
    phoneId: parseString(map['phone_id']),
    model: parseString(map['model']),
    os: parseString(map['os']),
    userName: parseString(map['user_name']),
    count: (map['count'] as num?)?.toInt() ?? 1,
    at: _date(map['at']),
    blocked: map['blocked'] == true,
  );
}

/// كل ما تعرضه صفحة إدارة الأجهزة، الأحدث أولاً.
class DevicesOverview {
  const DevicesOverview({this.phones = const [], this.denied = const []});

  final List<StaffPhone> phones;
  final List<DeniedPhone> denied;

  factory DevicesOverview.fromMap(Map<String, dynamic> map) {
    int newest(DateTime? a, DateTime? b) => (b ?? DateTime(0)).compareTo(a ?? DateTime(0));
    return DevicesOverview(
      phones: [for (final item in _list(map['phones'])) StaffPhone.fromMap(item)]
        ..sort((a, b) => newest(a.lastLoginAt, b.lastLoginAt)),
      denied: [for (final item in _list(map['denied'])) DeniedPhone.fromMap(item)]
        ..sort((a, b) => newest(a.at, b.at)),
    );
  }
}

Iterable<Map<String, dynamic>> _list(Object? value) =>
    (value as List? ?? const []).cast<Map<String, dynamic>>();

DateTime? _date(Object? value) => value is String ? DateTime.tryParse(value)?.toLocal() : null;
