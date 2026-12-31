import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_constants.dart';
import '../core/app_settings.dart';
import 'app_enums.dart';
import 'model_utils.dart';

/// مستخدم النظام (أدمن أو موظف) — المجموعة: `users/{id}`
class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    this.nameEn = '',
    required this.pin,
    required this.role,
    required this.branch,
    this.isActive = true,
    this.createdAt,
  });

  final String id;

  /// الاسم بالعربي (يُطبع في الفاتورة).
  final String name;

  /// الاسم بالإنجليزي (لواجهة الإنجليزية).
  final String nameEn;

  /// الاسم بلغة الواجهة (يرجع للعربي إذا لم يُدخل اسم إنجليزي).
  String get displayName => tr(name, nameEn.trim().isEmpty ? name : nameEn);

  /// رمز الدخول المكون من 4 أرقام (فريد لكل مستخدم).
  final String pin;

  final UserRole role;

  /// `north` أو `south` للموظف، و `all` للأدمن.
  final String branch;

  final bool isActive;
  final DateTime? createdAt;

  bool get isAdmin => role == UserRole.admin;

  String get branchName => Branch.displayName(branch);

  factory UserModel.fromMap(String id, Map<String, dynamic> map) {
    final role = UserRole.fromValue(map['role']);
    final rawBranch = parseString(map['branch']);
    return UserModel(
      id: id,
      name: parseString(map['name']),
      nameEn: parseString(map['name_en']),
      pin: parseString(map['pin']),
      role: role,
      branch: rawBranch.isEmpty
          ? (role == UserRole.admin ? Branch.allBranchesId : Branch.values.first.id)
          : rawBranch,
      isActive: parseBool(map['is_active'], true),
      createdAt: parseDateTime(map['created_at']),
    );
  }

  factory UserModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      UserModel.fromMap(doc.id, doc.data() ?? const <String, dynamic>{});

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'name_en': nameEn,
    'pin': pin,
    'role': role.value,
    'branch': branch,
    'is_active': isActive,
  };

  UserModel copyWith({
    String? id,
    String? name,
    String? nameEn,
    String? pin,
    UserRole? role,
    String? branch,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      pin: pin ?? this.pin,
      role: role ?? this.role,
      branch: branch ?? this.branch,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  String toString() => 'UserModel($id, $name, ${role.value}, $branch, active: $isActive)';
}
