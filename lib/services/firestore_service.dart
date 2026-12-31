import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/app_constants.dart';
import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../models/app_enums.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/order_model.dart';
import '../models/rating_model.dart';
import '../models/service_model.dart';
import '../models/trash_item.dart';
import '../models/user_model.dart';
import 'server_refresh.dart';

/// طبقة الوصول إلى Cloud Firestore.
///
/// هيكل البيانات:
/// ```
/// users/{userId}
/// services/{serviceId}
/// settings/app_meta
/// branches/{north|south}                      ← invoice_counter
/// branches/{branchId}/invoices/{invoiceId}
/// branches/{branchId}/customers/{phone}
/// branches/{branchId}/orders/{orderId}          ← الطلبات الحالية (غير المدفوعة)
/// trash/{id}                                   ← سلة المحذوفات
/// ```
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore}) : _firestore = firestore;

  static FirestoreService _instance = FirestoreService();

  static FirestoreService get instance => _instance;

  /// لاستبدال الخدمة بنسخة وهمية أثناء الاختبارات.
  @visibleForTesting
  static set instance(FirestoreService value) => _instance = value;

  FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ??= FirebaseFirestore.instance;

  // ---------------------------------------------------------------------------
  // المراجع
  // ---------------------------------------------------------------------------

  CollectionReference<Map<String, dynamic>> get _users => _db.collection(FirestorePaths.users);

  CollectionReference<Map<String, dynamic>> get _services =>
      _db.collection(FirestorePaths.services);

  CollectionReference<Map<String, dynamic>> get _trash => _db.collection(FirestorePaths.trash);

  CollectionReference<Map<String, dynamic>> get _settings =>
      _db.collection(FirestorePaths.settings);

  DocumentReference<Map<String, dynamic>> branchRef(String branchId) =>
      _db.collection(FirestorePaths.branches).doc(branchId);

  CollectionReference<Map<String, dynamic>> invoicesRef(String branchId) =>
      branchRef(branchId).collection(FirestorePaths.invoices);

  /// قاعدة بيانات العملاء المستقلة: `customers/{branchId}_{phone}`
  CollectionReference<Map<String, dynamic>> get customersCollection =>
      _db.collection(FirestorePaths.customers);

  /// مستند عميل في فرع (معرّفه: الفرع + رقم الهاتف لمنع التكرار).
  /// قاعدة بيانات عملاء موحدة لكل الفروع والموظفين: `customers/{phone}`
  /// (الفروع التي زارها العميل في `branch_ids`).
  DocumentReference<Map<String, dynamic>> customerDoc(String branchId, String phone) =>
      customersCollection.doc(phone);

  /// المعرّف القديم (عميل لكل فرع) — للترحيل فقط.
  static String customerId(String branchId, String phone) => '${branchId}_$phone';

  /// المسار القديم (قبل نقل العملاء لقاعدة بيانات مستقلة) — للترحيل فقط.
  CollectionReference<Map<String, dynamic>> _legacyCustomersRef(String branchId) =>
      branchRef(branchId).collection(FirestorePaths.customers);

  CollectionReference<Map<String, dynamic>> ordersRef(String branchId) =>
      branchRef(branchId).collection(FirestorePaths.orders);

  // ---------------------------------------------------------------------------
  // التحديث اليدوي (السحب للأسفل): نفس استعلامات القوائم المعروضة
  // ---------------------------------------------------------------------------

  Query<Map<String, dynamic>> _branchServices(String branchId) =>
      _services.where('branch_id', isEqualTo: branchId);

  Query<Map<String, dynamic>> _openOrders(String branchId) =>
      ordersRef(branchId).where('status', whereIn: OrderStatus.pendingValues);

  Query<Map<String, dynamic>> _completedToday(String branchId) =>
      ordersRef(branchId).where('closed_day', isEqualTo: dayKey(DateTime.now()));

  Query<Map<String, dynamic>> _branchCustomers(String branchId) =>
      customersCollection.where('branch_ids', arrayContains: branchId);

  Future<void> refreshUsers() => ServerRefresh.run([_users]);
  Future<void> refreshServices(String branchId) => ServerRefresh.run([_branchServices(branchId)]);
  Future<void> refreshOpenOrders(String branchId) => ServerRefresh.run([_openOrders(branchId)]);
  Future<void> refreshCompletedOrders(String branchId) =>
      ServerRefresh.run([_completedToday(branchId)]);
  Future<void> refreshCustomers(String branchId) => ServerRefresh.run([_branchCustomers(branchId)]);
  Future<void> refreshRatings() => ServerRefresh.run([_db.collection('ratings')]);
  Future<void> refreshTrash() => ServerRefresh.run([_trash]);

  /// الضريبة والخصم الافتراضي، ومعهما سلة المحذوفات في إعدادات الأدمن.
  Future<void> refreshSettings({bool withTrash = false}) =>
      ServerRefresh.run([_appConfig, if (withTrash) _trash]);

  // ---------------------------------------------------------------------------
  // البيانات الأولية (Seed Data)
  // ---------------------------------------------------------------------------

  /// الخدمات الـ 8 المعتمدة: [الاسم العربي، الاسم الإنجليزي، سعر الصغيرة، سعر الكبيرة]
  static const List<(String, String, double, double)> seedServices = [
    ('غسيل خارجي', 'Exterior wash', 1.000, 1.500),
    ('غسيل خارجي+داخلي', 'Exterior + interior wash', 1.500, 2.000),
    ('تلميع خارجي', 'Exterior polish', 17.000, 22.000),
    ('تلميع داخلي', 'Interior polish', 20.000, 25.000),
    ('تلميع خارجي+داخلي', 'Exterior + interior polish', 30.000, 35.000),
    ('نانو سيراميك', 'Nano ceramic', 60.000, 70.000),
    ('تلميع الليتات', 'Headlights polish', 4.000, 4.000),
    ('تلميع المحرك', 'Engine polish', 3.000, 4.000),
  ];

  /// الاسم الإنجليزي لخدمة من الخدمات الأساسية (للترحيل).
  static String englishNameFor(String arabicName) {
    final key = arabicName.replaceAll(' ', '');
    for (final (ar, en, _, _) in seedServices) {
      if (ar.replaceAll(' ', '') == key) return en;
    }
    return '';
  }

  /// يُستدعى بعد دخول الأدمن، ولا يكتب إلا ما ينقص:
  /// 1. الخدمات الـ 8 لكل فرع (مرة واحدة فقط — لا تُعاد إذا حذفها الأدمن لاحقاً).
  /// 2. (أول أدمن يُنشأ من `loyalty_worker/scripts/create-admin.mjs`).
  /// 3. مستندات الفرعين.
  ///
  /// تُقرأ البيانات من الخادم مباشرة (وليس من الذاكرة المؤقتة) حتى لا يُعاد
  /// إنشاء الخدمات بالخطأ عند التشغيل بدون إنترنت.
  Future<void> ensureSeedData() async {
    const server = GetOptions(source: Source.server);
    final metaRef = _settings.doc(FirestorePaths.appMetaDoc);
    final metaSnap = await metaRef.get(server);
    final meta = metaSnap.data() ?? const <String, dynamic>{};

    final batch = _db.batch();
    final metaUpdates = <String, dynamic>{};

    // 1) الخدمات: خدمات مستقلة لكل فرع، كل خدمة بسعر للصغيرة و/أو الكبيرة
    if (meta['services_seeded'] != true) {
      final existing = await _services.limit(1).get(server);
      if (existing.docs.isEmpty) {
        for (final branch in Branch.values) {
          for (var i = 0; i < seedServices.length; i++) {
            final (nameAr, nameEn, saloon, pickup) = seedServices[i];
            final ref = _services.doc('${branch.id}_service_${i + 1}');
            batch.set(ref, {
              ...ServiceModel(
                id: ref.id,
                branchId: branch.id,
                nameAr: nameAr,
                nameEn: nameEn,
                saloonPrice: saloon,
                pickupPrice: pickup,
                sortOrder: i + 1,
              ).toMap(),
              'created_at': FieldValue.serverTimestamp(),
            });
          }
        }
      }
      metaUpdates['services_seeded'] = true;
      metaUpdates['services_by_branch'] = true;
    } else if (meta['services_by_branch'] != true) {
      _migrateServicesToBranches(batch, await _services.get(server));
      metaUpdates['services_by_branch'] = true;
    }

    // 2) مستندات الفروع (دمج آمن لا يمس عداد الفواتير)
    // 3) نقل العملاء لقاعدة بيانات مستقلة (customers/{branch}_{phone})
    if (meta['customers_collection'] != true) {
      for (final branch in Branch.values) {
        final legacy = await _legacyCustomersRef(branch.id).get(server);
        for (final doc in legacy.docs) {
          final data = doc.data();
          final phone = (data['phone'] ?? doc.id).toString();
          batch.set(customerDoc(branch.id, phone), {
            ...data,
            'phone': phone,
            'branch_id': branch.id,
          }, SetOptions(merge: true));
        }
      }
      metaUpdates['customers_collection'] = true;
    }

    // 4) توحيد العملاء لكل الفروع: دمج {branch}_{phone} في مستند واحد {phone}
    if (meta['customers_global'] != true) {
      await _mergeCustomersGlobally(server);
      metaUpdates['customers_global'] = true;
    }

    if (meta['branches_seeded'] != true) {
      for (final branch in Branch.values) {
        batch.set(branchRef(branch.id), {
          'id': branch.id,
          'name': branch.name,
          'invoice_prefix': branch.invoicePrefix,
        }, SetOptions(merge: true));
      }
      metaUpdates['branches_seeded'] = true;
    }

    if (metaUpdates.isEmpty) return;
    batch.set(metaRef, {
      ...metaUpdates,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await batch.commit();
  }

  /// يدمج مستندات العميل المكررة لكل فرع في مستند واحد برقم الهاتف:
  /// السيارات بدون تكرار، الزيارات والإنفاق مجموعين، وآخر زيارة الأحدث.
  Future<void> _mergeCustomersGlobally(GetOptions server) async {
    final all = await customersCollection.get(server);
    final groups = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (final doc in all.docs) {
      if (!doc.id.contains('_')) continue; // مُوحد مسبقاً
      final phone = (doc.data()['phone'] ?? doc.id.split('_').last).toString();
      groups.putIfAbsent(phone, () => []).add(doc);
    }
    if (groups.isEmpty) return;
    var batch = _db.batch();
    var ops = 0;
    Future<void> flush() async {
      if (ops == 0) return;
      await batch.commit();
      batch = _db.batch();
      ops = 0;
    }

    for (final entry in groups.entries) {
      final docs = entry.value;
      final keys = <String>{};
      final cars = <CustomerCar>[];
      var visits = 0;
      var spent = 0.0;
      DateTime? lastVisit;
      DateTime? createdAt;
      final branches = <String>{};
      Map<String, dynamic> latest = docs.first.data();
      for (final doc in docs) {
        final data = doc.data();
        final model = CustomerModel.fromMap(entry.key, data);
        for (final car in model.cars) {
          if (keys.add(car.key)) cars.add(car);
        }
        visits += model.visits;
        spent += model.totalSpent;
        if (model.branchId.isNotEmpty) branches.add(model.branchId);
        if (model.lastVisit != null && (lastVisit == null || model.lastVisit!.isAfter(lastVisit))) {
          lastVisit = model.lastVisit;
          latest = data;
        }
        if (model.createdAt != null &&
            (createdAt == null || model.createdAt!.isBefore(createdAt))) {
          createdAt = model.createdAt;
        }
      }
      batch.set(customersCollection.doc(entry.key), {
        ...latest,
        'phone': entry.key,
        'branch_ids': branches.toList(),
        'cars': cars.map((c) => c.toMap()).toList(),
        'car_numbers': cars.map((c) => c.carNumber.replaceAll(' ', '')).toSet().toList(),
        'visits': visits,
        'total_spent': Formatters.roundMoney(spent),
        if (lastVisit != null) 'last_visit': Timestamp.fromDate(lastVisit),
        if (createdAt != null) 'created_at': Timestamp.fromDate(createdAt),
      }, SetOptions(merge: true));
      ops++;
      for (final doc in docs) {
        batch.delete(doc.reference);
        ops++;
      }
      if (ops > 400) await flush();
    }
    await flush();
  }

  /// ترحيل الخدمات القديمة (بدون فرع) إلى الصيغة الجديدة:
  /// - تُدمج خدمة الصالون وخدمة البيكب ذات الاسم نفسه في خدمة واحدة بسعرين.
  /// - تُنسخ الخدمات لكل فرع، ثم تُحذف المستندات القديمة.
  void _migrateServicesToBranches(WriteBatch batch, QuerySnapshot<Map<String, dynamic>> snapshot) {
    final merged = <String, Map<String, dynamic>>{};
    for (final doc in snapshot.docs) {
      final data = doc.data();
      if (!ServiceModel.needsMigration(data)) continue;
      final name = parseLegacyName(data['name']);
      final entry = merged.putIfAbsent(
        name.replaceAll(' ', ''),
        () => {
          'name': name,
          'sort_order': (data['sort_order'] as num?)?.toInt() ?? 0,
          'is_active': false,
        },
      );
      if (data['is_active'] != false) entry['is_active'] = true;
      final type = data['vehicle_type'];
      if (type == VehicleType.saloon.value) {
        entry['price_saloon'] = data['price'];
      } else if (type == VehicleType.pickup4x4.value) {
        entry['price_pickup'] = data['price'];
      } else {
        // أقدم صيغة: سعران في مستند واحد
        entry['price_saloon'] ??= data['price_saloon'];
        entry['price_pickup'] ??= data['price_pickup'];
      }
      batch.delete(doc.reference);
    }

    var index = 0;
    for (final entry in merged.values) {
      index++;
      for (final branch in Branch.values) {
        final ref = _services.doc('${branch.id}_service_m$index');
        batch.set(ref, {
          'id': ref.id,
          'branch_id': branch.id,
          'name': entry['name'],
          'name_en': englishNameFor(entry['name'] as String),
          'price_saloon': entry['price_saloon'],
          'price_pickup': entry['price_pickup'],
          'is_active': entry['is_active'],
          'sort_order': entry['sort_order'],
          'created_at': FieldValue.serverTimestamp(),
        });
      }
    }
  }

  static String parseLegacyName(Object? value) => (value ?? '').toString().trim();

  // ---------------------------------------------------------------------------
  // المستخدمون ورموز الدخول
  // ---------------------------------------------------------------------------

  /// قيم الاستعلام عن الرمز: كنص (الصيغة المعتمدة) وكرقم احتياطاً
  /// إذا أُضيف المستخدم يدوياً من لوحة Firebase.
  List<Object> _pinQueryValues(String pin) {
    final asInt = int.tryParse(pin);
    return [pin, if (asInt != null && asInt.toString() == pin) asInt];
  }

  Stream<List<UserModel>> streamUsers() {
    return _users.snapshots().map((snapshot) {
      final users = snapshot.docs.map(UserModel.fromFirestore).toList();
      users.sort((a, b) {
        if (a.isAdmin != b.isAdmin) return a.isAdmin ? -1 : 1;
        return a.name.compareTo(b.name);
      });
      return users;
    });
  }

  /// مستند المستخدم الخام (مع metadata) لمراقبة الجلسة.
  Stream<DocumentSnapshot<Map<String, dynamic>>> userDocumentStream(String userId) =>
      _users.doc(userId).snapshots();

  Future<bool> isPinTaken(String pin, {String? excludeUserId}) async {
    final snapshot = await _users.where('pin', whereIn: _pinQueryValues(pin)).get();
    return snapshot.docs.any((doc) => doc.id != excludeUserId);
  }

  void _validateUser(UserModel user) {
    if (user.name.trim().isEmpty) {
      throw AppException(tr('أدخل اسم المستخدم', 'Enter the user name'));
    }
    if (!RegExp(r'^\d{4}$').hasMatch(user.pin)) {
      throw AppException(tr('رمز الدخول يجب أن يتكون من 4 أرقام', 'PIN must be 4 digits'));
    }
    if (!user.isAdmin && Branch.tryParse(user.branch) == null) {
      throw AppException(tr('حدد الفرع التابع له الموظف', 'Select the employee\'s branch'));
    }
  }

  Future<void> addUser(UserModel draft) async {
    final user = draft.isAdmin ? draft.copyWith(branch: Branch.allBranchesId) : draft;
    _validateUser(user);
    if (await isPinTaken(user.pin)) {
      throw AppException(
        tr(
          'رمز الدخول مستخدم مسبقاً لمستخدم آخر. اختر رمزاً مختلفاً.',
          'This PIN is already used by another user. Choose a different one.',
        ),
      );
    }
    final ref = _users.doc();
    await ref.set({
      ...user.copyWith(id: ref.id).toMap(),
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateUser(UserModel draft) async {
    final user = draft.isAdmin ? draft.copyWith(branch: Branch.allBranchesId) : draft;
    _validateUser(user);
    if (await isPinTaken(user.pin, excludeUserId: user.id)) {
      throw AppException(
        tr(
          'رمز الدخول مستخدم مسبقاً لمستخدم آخر. اختر رمزاً مختلفاً.',
          'This PIN is already used by another user. Choose a different one.',
        ),
      );
    }
    await _ensureActiveAdminRemains(changedUser: user);
    await _users.doc(user.id).set({
      ...user.toMap(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// الأدمن النشطون (لاختيار من تُنقل إليه طلبات الموظف المحذوف).
  Future<List<UserModel>> fetchActiveAdmins() async {
    final snapshot = await _users.where('role', isEqualTo: UserRole.admin.value).get();
    final admins = snapshot.docs.map(UserModel.fromFirestore).where((u) => u.isActive).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return admins;
  }

  Future<UserModel?> getUser(String id) async {
    final doc = await _users.doc(id).get();
    return doc.exists ? UserModel.fromFirestore(doc) : null;
  }

  /// نقل المستخدم إلى سلة المحذوفات، مع حفظ الأدمن الذي ستُنقل إليه طلباته
  /// عند الحذف النهائي ([reassignTo] — اختير وتأكد برمزه).
  Future<void> deleteUser(
    UserModel user, {
    required String deletedBy,
    UserModel? reassignTo,
  }) async {
    // حسابات الأدمن محمية: لا تُحذف من التطبيق (تُحذف من لوحة Firebase فقط)
    if (user.isAdmin) {
      throw AppException(
        tr(
          'حساب الأدمن محمي ولا يمكن حذفه من التطبيق. احذفه من لوحة Firebase.',
          'Admin accounts are protected and cannot be deleted from the app. Contact the developer.',
        ),
      );
    }
    await _ensureActiveAdminRemains(removedUserId: user.id);
    await _moveToTrash(
      _users.doc(user.id),
      type: TrashType.user,
      title: user.name,
      deletedBy: deletedBy,
      fields: {
        if (reassignTo != null) ...{
          'reassign_to_id': reassignTo.id,
          'reassign_to_name': reassignTo.name,
        },
      },
    );
  }

  /// يمنع حذف/إيقاف/تخفيض آخر أدمن نشط حتى لا يُقفل النظام.
  Future<void> _ensureActiveAdminRemains({String? removedUserId, UserModel? changedUser}) async {
    final snapshot = await _users.where('role', isEqualTo: UserRole.admin.value).get();
    final remaining = snapshot.docs
        .map(UserModel.fromFirestore)
        .where((user) => user.isActive)
        .toList();
    if (removedUserId != null) remaining.removeWhere((user) => user.id == removedUserId);
    if (changedUser != null) {
      remaining.removeWhere((user) => user.id == changedUser.id);
      if (changedUser.isAdmin && changedUser.isActive) remaining.add(changedUser);
    }
    if (remaining.isEmpty) {
      throw AppException(
        tr(
          'لا يمكن تنفيذ العملية: يجب أن يبقى أدمن واحد نشط على الأقل.',
          'Not allowed: at least one active admin must remain.',
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // الخدمات والأسعار
  // ---------------------------------------------------------------------------

  /// خدمات فرع واحد مرتبة حسب sort_order.
  Stream<List<ServiceModel>> streamServices({required String branchId, bool activeOnly = false}) {
    return _branchServices(branchId).snapshots().map((snapshot) {
      final services = snapshot.docs.map(ServiceModel.fromFirestore).toList()
        ..sort(ServiceModel.compare);
      return services.where((service) => !activeOnly || service.isActive).toList();
    });
  }

  void _validateService(ServiceModel service) {
    if (service.nameAr.trim().isEmpty) {
      throw AppException(tr('أدخل اسم الخدمة بالعربي', 'Enter the Arabic service name'));
    }
    if (Branch.tryParse(service.branchId) == null) {
      throw AppException(tr('حدد الفرع', 'Select the branch'));
    }
    if (service.saloonPrice == null && service.pickupPrice == null) {
      throw AppException(
        tr('حدد فئة سيارة واحدة على الأقل مع سعرها', 'Choose at least one car size with its price'),
      );
    }
    for (final price in [service.saloonPrice, service.pickupPrice]) {
      if (price != null && price < 0) {
        throw AppException(tr('السعر يجب أن يكون صفراً أو أكثر', 'Price must be zero or more'));
      }
    }
  }

  /// إضافة خدمة إلى فرع أو أكثر (تُنشأ نسخة مستقلة لكل فرع).
  Future<void> addService(ServiceModel draft, {required List<String> branchIds}) async {
    if (branchIds.isEmpty) throw AppException(tr('حدد الفرع', 'Select the branch'));
    for (final branchId in branchIds) {
      _validateService(draft.copyWith(branchId: branchId));
    }
    final batch = _db.batch();
    for (final branchId in branchIds) {
      final existing = await _services.where('branch_id', isEqualTo: branchId).get();
      final maxOrder = existing.docs.fold<int>(
        0,
        (current, doc) => math.max(current, ServiceModel.fromFirestore(doc).sortOrder),
      );
      final ref = _services.doc();
      batch.set(ref, {
        ...draft.copyWith(id: ref.id, branchId: branchId, sortOrder: maxOrder + 1).toMap(),
        'created_at': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> updateService(ServiceModel service) async {
    _validateService(service);
    await _services.doc(service.id).set({
      ...service.toMap(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// نقل الخدمة إلى سلة المحذوفات.
  Future<void> deleteService(ServiceModel service, {required String deletedBy}) => _moveToTrash(
    _services.doc(service.id),
    type: TrashType.service,
    title: service.nameAr,
    deletedBy: deletedBy,
  );

  // ---------------------------------------------------------------------------
  // الفواتير
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // الضريبة
  // ---------------------------------------------------------------------------

  DocumentReference<Map<String, dynamic>> get _appConfig =>
      _settings.doc(FirestorePaths.appConfigDoc);

  /// نسبة الضريبة المئوية الحالية (الافتراضي 0).
  Stream<double> streamTaxRate() =>
      _appConfig.snapshots().map((doc) => parseTaxRate(doc.data()?['tax_rate']));

  Future<double> getTaxRate() async => parseTaxRate((await _appConfig.get()).data()?['tax_rate']);

  Future<void> saveTaxRate(double rate) {
    if (rate < 0 || rate > 100) {
      throw AppException(tr('النسبة يجب أن تكون بين 0 و 100', 'Rate must be between 0 and 100'));
    }
    return _appConfig.set({
      'tax_rate': rate,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// الخصم الافتراضي للطلبات الجديدة (الافتراضي: بدون خصم).
  Stream<Discount> streamDefaultDiscount() =>
      _appConfig.snapshots().map((doc) => _discountFrom(doc.data()));

  Future<Discount> getDefaultDiscount() async => _discountFrom((await _appConfig.get()).data());

  static Discount _discountFrom(Map<String, dynamic>? data) {
    if (data == null) return Discount.none;
    return Discount(
      DiscountType.fromValue(data['default_discount_type']),
      parseTaxRate(data['default_discount_value']),
    );
  }

  Future<void> saveDefaultDiscount(Discount discount) {
    _validateDiscount(discount);
    return _appConfig.set({
      'default_discount_type': discount.type.value,
      'default_discount_value': discount.value,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static void _validateDiscount(Discount discount) {
    if (discount.value < 0) {
      throw AppException(tr('الخصم لا يمكن أن يكون سالباً', 'Discount cannot be negative'));
    }
    if (discount.type == DiscountType.percent && discount.value > 100) {
      throw AppException(tr('نسبة الخصم يجب ألا تتجاوز 100%', 'Discount cannot exceed 100%'));
    }
  }

  static double parseTaxRate(Object? value) {
    final rate = value is num ? value.toDouble() : double.tryParse('${value ?? ''}') ?? 0;
    return rate.isNaN || rate < 0 ? 0 : rate;
  }

  // ---------------------------------------------------------------------------
  // الطلبات الحالية (غير المدفوعة)
  // ---------------------------------------------------------------------------

  /// الطلبات النشطة (قيد التنفيذ) لفرع — قائمة مشتركة لكل موظفي الفرع والمدير (الأحدث أولاً).
  Stream<List<OrderModel>> streamOpenOrders(String branchId) {
    return _openOrders(branchId).snapshots().map((snapshot) {
      final orders = snapshot.docs.map(OrderModel.fromFirestore).toList();
      orders.sort((a, b) => b.orderNumber.compareTo(a.orderNumber));
      return orders;
    });
  }

  void _validateOrder(OrderModel order) {
    if (Branch.tryParse(order.branchId) == null) {
      throw AppException(tr('فرع غير معروف', 'Unknown branch'));
    }
    if (order.customerPhone.isEmpty) {
      throw AppException(tr('رقم الهاتف غير صالح', 'Invalid phone number'));
    }
    if (order.cars.isEmpty) {
      throw AppException(tr('أضف سيارة واحدة على الأقل', 'Add at least one car'));
    }
    for (var i = 0; i < order.cars.length; i++) {
      final car = order.cars[i];
      if (car.carNumber.trim().isEmpty) {
        throw AppException(tr('أدخل رقم السيارة ${i + 1}', 'Enter the number of car ${i + 1}'));
      }
      if (car.services.isEmpty) {
        throw AppException(
          tr(
            'اختر خدمة واحدة على الأقل للسيارة ${car.carDisplay}',
            'Select at least one service for car ${car.carDisplay}',
          ),
        );
      }
    }
    _validateDiscount(order.discount);
  }

  /// حفظ طلب جديد (برقم طلب تسلسلي للفرع) أو تحديث طلب نشط.
  /// السيارات المدفوعة لا تُعدّل: تبقى كما هي في قاعدة البيانات.
  Future<OrderModel> saveOrder(OrderModel draft, {required UserModel employee}) async {
    _validateOrder(draft);
    final customerRef = customerDoc(draft.branchId, draft.customerPhone);

    if (draft.id.isNotEmpty) {
      final ref = ordersRef(draft.branchId).doc(draft.id);
      return _db.runTransaction<OrderModel>((transaction) async {
        final snap = await transaction.get(ref);
        final customerSnap = await transaction.get(customerRef);
        if (!snap.exists || OrderModel.fromFirestore(snap).status != OrderStatus.pending) {
          throw AppException(
            tr(
              'هذا الطلب أُغلق أو أُلغي من جهاز آخر',
              'This order was closed or cancelled elsewhere',
            ),
          );
        }
        final current = OrderModel.fromFirestore(snap);
        final paidById = {
          for (final car in current.cars)
            if (car.isPaid) car.id: car,
        };
        // السيارات المدفوعة تبقى كما هي، والمحذوفة من النموذج تبقى إذا كانت مدفوعة
        final cars = [
          for (final car in draft.cars) paidById[car.id] ?? car,
          for (final car in current.cars)
            if (car.isPaid && draft.cars.every((c) => c.id != car.id)) car,
        ];
        final order = draft.copyWith(
          cars: cars,
          paidAmount: current.paidAmount,
          paidDiscount: current.paidDiscount,
          invoiceIds: current.invoiceIds,
        );
        transaction.update(ref, {
          ...order.toEditableMap(),
          'updated_at': FieldValue.serverTimestamp(),
        });
        _upsertCustomerCars(transaction, order, customerSnap);
        return order;
      });
    }

    final branchDoc = branchRef(draft.branchId);
    final ref = ordersRef(draft.branchId).doc();
    return _db.runTransaction<OrderModel>((transaction) async {
      final branchSnap = await transaction.get(branchDoc);
      final customerSnap = await transaction.get(customerRef);
      final number = ((branchSnap.data()?['order_counter'] as num?)?.toInt() ?? 0) + 1;
      final saved = draft.copyWith(
        id: ref.id,
        orderNumber: number,
        employeeName: employee.name,
        employeeId: employee.id,
      );
      transaction.set(branchDoc, {'order_counter': number}, SetOptions(merge: true));
      transaction.set(ref, {
        ...saved.toEditableMap(),
        'order_number': number,
        'status': OrderStatus.pending.value,
        'paid_amount': 0,
        'paid_discount': 0,
        'invoice_ids': <String>[],
        'employee_name': employee.name,
        'employee_id': employee.id,
        'created_by_id': employee.id,
        'created_by_name': employee.name,
        'created_at': FieldValue.serverTimestamp(),
        'created_at_local': Timestamp.fromDate(DateTime.now()),
      });
      _upsertCustomerCars(transaction, saved, customerSnap);
      return saved;
    });
  }

  /// حفظ العميل مع حفظ الطلب: تُضاف سيارات الطلب الجديدة لملفه دون مسح سياراته القديمة.
  /// (الزيارات والإنفاق تُحتسب عند الدفع)
  void _upsertCustomerCars(
    Transaction transaction,
    OrderModel order,
    DocumentSnapshot<Map<String, dynamic>> customerSnap,
  ) {
    final existing = customerSnap.exists
        ? CustomerModel.carsFromMap(customerSnap.data()!)
        : const <CustomerCar>[];
    final orderCars = [
      for (final car in order.cars)
        CustomerCar(
          carNumber: car.carNumber.trim(),
          carCode: car.carCode.trim(),
          vehicleType: car.vehicleType,
        ),
    ];
    // سيارات الطلب أولاً (الأحدث)، ثم القديمة غير المكررة
    final keys = <String>{};
    final cars = [
      for (final car in [...orderCars, ...existing])
        if (car.carNumber.isNotEmpty && keys.add(car.key)) car,
    ];
    final last = orderCars.first;
    transaction.set(customerDoc(order.branchId, order.customerPhone), {
      'phone': order.customerPhone,
      'branch_id': order.branchId,
      'branch_ids': FieldValue.arrayUnion([order.branchId]),
      'cars': cars.map((car) => car.toMap()).toList(),
      'car_numbers': cars.map((car) => car.carNumber.replaceAll(' ', '')).toSet().toList(),
      'last_car_number': last.carNumber,
      'car_number': last.carNumber,
      'car_code': last.carCode,
      'vehicle_type': last.vehicleType.value,
      'updated_at': FieldValue.serverTimestamp(),
      if (!customerSnap.exists) ...{
        'visits': 0,
        'total_spent': 0,
        'created_at': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
  }

  /// إلغاء طلب (يُنقل إلى سلة المحذوفات). لا يُلغى طلب فيه سيارة مدفوعة.
  Future<void> cancelOrder(OrderModel order, {required String deletedBy}) {
    if (order.cars.any((car) => car.isPaid)) {
      throw AppException(
        tr(
          'لا يمكن إلغاء طلب فيه سيارات مدفوعة. أكمل الدفع ثم أغلق الطلب.',
          'An order with paid cars cannot be cancelled. Finish payment and close it instead.',
        ),
      );
    }
    return _moveToTrash(
      ordersRef(order.branchId).doc(order.id),
      type: TrashType.order,
      title: order.displayNumber,
      deletedBy: deletedBy,
    );
  }

  /// تحديث إشعار الجاهزية لسيارات محددة (is_notified + notified_at).
  Future<OrderModel> markCarsNotified(OrderModel order, Set<String> carIds) {
    final ref = ordersRef(order.branchId).doc(order.id);
    return _db.runTransaction<OrderModel>((transaction) async {
      final snap = await transaction.get(ref);
      if (!snap.exists) {
        throw AppException(tr('الطلب غير موجود', 'Order not found'));
      }
      final current = OrderModel.fromFirestore(snap);
      final now = DateTime.now();
      final updated = current.copyWith(
        cars: [
          for (final car in current.cars)
            carIds.contains(car.id) ? car.copyWith(isNotified: true, notifiedAt: now) : car,
        ],
      );
      transaction.update(ref, {
        'car_items': updated.cars.map((car) => car.toMap()).toList(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      return updated;
    });
  }

  /// إغلاق وتسليم الطلب نهائياً (بعد الدفع الكامل) ← ينتقل إلى الطلبات المكتملة.
  Future<void> closeOrder(OrderModel order, {required UserModel user}) {
    final ref = ordersRef(order.branchId).doc(order.id);
    return _db.runTransaction<void>((transaction) async {
      final snap = await transaction.get(ref);
      if (!snap.exists) throw AppException(tr('الطلب غير موجود', 'Order not found'));
      final current = OrderModel.fromFirestore(snap);
      if (!current.allPaid) {
        throw AppException(
          tr(
            'لا يمكن إغلاق الطلب قبل دفع جميع السيارات',
            'The order cannot be closed before all cars are paid',
          ),
        );
      }
      final now = DateTime.now();
      transaction.update(ref, {
        'status': OrderStatus.completed.value,
        'closed_at': Timestamp.fromDate(now),
        'closed_day': dayKey(now),
        'closed_by_id': user.id,
        'closed_by_name': user.name,
      });
    });
  }

  /// مفتاح اليوم (لقائمة الطلبات المكتملة اليوم بدون فهارس مركبة). مثال: 2026-11-11
  static String dayKey(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  /// الطلبات المكتملة (المغلقة) اليوم في الفرع — الأحدث أولاً.
  Stream<List<OrderModel>> streamCompletedOrdersToday(String branchId) {
    return _completedToday(branchId).snapshots().map((snapshot) {
      final orders = snapshot.docs.map(OrderModel.fromFirestore).toList();
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      orders.sort((a, b) => (b.closedAt ?? epoch).compareTo(a.closedAt ?? epoch));
      return orders;
    });
  }

  /// فواتير طلب (بمعرفاتها).
  Future<List<InvoiceModel>> fetchInvoicesByIds(String branchId, List<String> ids) async {
    final docs = await Future.wait(ids.map((id) => invoicesRef(branchId).doc(id).get()));
    return [
      for (final doc in docs)
        if (doc.exists) InvoiceModel.fromFirestore(doc),
    ];
  }

  // ---------------------------------------------------------------------------
  // الفواتير
  // ---------------------------------------------------------------------------

  /// دفع سيارة أو أكثر من الطلب (دفع جزئي أو كلي) — في معاملة واحدة:
  /// - فاتورة جديدة برقم تسلسلي للسيارات المدفوعة فقط.
  /// - المبلغ = حصة السيارات المحددة من إجمالي الطلب (بعد الخصم والضريبة)،
  ///   والدفعة الأخيرة تأخذ المتبقي بالضبط حتى يتطابق المجموع.
  /// - تحديث السيارات (is_paid، طريقة الدفع، الموظف) — يبقى الطلب نشطاً حتى يُغلق.
  /// - تحديث العميل (زيارة واحدة لكل طلب + الإنفاق).
  Future<({InvoiceModel invoice, OrderModel order})> payCars({
    required OrderModel order,
    required Set<String> carIds,
    required PaymentMethod paymentMethod,
    required UserModel cashier,
    bool sendOnWhatsApp = false,
  }) async {
    final branch = Branch.tryParse(order.branchId);
    if (branch == null) throw AppException(tr('فرع غير معروف', 'Unknown branch'));
    if (carIds.isEmpty) {
      throw AppException(tr('اختر سيارة واحدة على الأقل للدفع', 'Select at least one car to pay'));
    }

    final branchDoc = branchRef(branch.id);
    final orderDoc = ordersRef(branch.id).doc(order.id);
    final invoiceDoc = invoicesRef(branch.id).doc();
    final customerRef = customerDoc(branch.id, order.customerPhone);
    final now = DateTime.now();

    return _db.runTransaction<({InvoiceModel invoice, OrderModel order})>((transaction) async {
      final branchSnap = await transaction.get(branchDoc);
      final orderSnap = await transaction.get(orderDoc);
      final customerSnap = await transaction.get(customerRef);

      if (!orderSnap.exists || OrderModel.fromFirestore(orderSnap).status != OrderStatus.pending) {
        throw AppException(
          tr('هذا الطلب أُغلق أو أُلغي مسبقاً', 'This order was already closed or cancelled'),
        );
      }
      final current = OrderModel.fromFirestore(orderSnap);
      final selected = current.cars.where((c) => carIds.contains(c.id) && !c.isPaid).toList();
      if (selected.isEmpty) {
        throw AppException(
          tr('السيارات المحددة مدفوعة مسبقاً', 'The selected cars are already paid'),
        );
      }

      final totals = current.totals;
      final selectedSubtotal = Formatters.roundMoney(
        selected.fold<double>(0, (running, car) => running + car.subtotal),
      );
      final paysRemaining = selected.length == current.unpaidCars.length;
      final double amount;
      final double discountShare;
      if (paysRemaining) {
        amount = Formatters.roundMoney(totals.total - current.paidAmount);
        discountShare = Formatters.roundMoney(totals.discountAmount - current.paidDiscount);
      } else {
        final share = totals.subtotal == 0 ? 0.0 : selectedSubtotal / totals.subtotal;
        amount = Formatters.roundMoney(totals.total * share);
        discountShare = Formatters.roundMoney(totals.discountAmount * share);
      }
      final taxShare = Formatters.roundMoney(amount - (selectedSubtotal - discountShare));

      final counter = ((branchSnap.data()?['invoice_counter'] as num?)?.toInt() ?? 0) + 1;
      final invoiceNumber = InvoiceModel.formatInvoiceNumber(branch, counter);
      final invoice = InvoiceModel(
        id: invoiceDoc.id,
        invoiceNumber: invoiceNumber,
        customerPhone: current.customerPhone,
        carNumber: selected.map((c) => c.carNumber.trim()).join(' + '),
        carCode: selected.length == 1 ? selected.first.carCode.trim() : '',
        vehicleType: selected.first.vehicleType,
        servicesList: [for (final car in selected) ...car.pricedServices],
        cars: [
          for (final car in selected)
            InvoiceCar(
              carNumber: car.carNumber.trim(),
              carCode: car.carCode.trim(),
              vehicleType: car.vehicleType,
              services: car.pricedServices,
              subtotal: car.subtotal,
            ),
        ],
        orderId: current.id,
        totalAmount: amount,
        subtotal: selectedSubtotal,
        taxRate: totals.taxRate,
        taxAmount: taxShare,
        discountAmount: discountShare,
        discountLabel: discountShare > 0 ? current.discount.display : '',
        orderNumber: current.orderNumber,
        paymentMethod: paymentMethod,
        employeeName: cashier.name,
        employeeNameEn: cashier.nameEn,
        employeeId: cashier.id,
        createdByName: current.createdByName,
        createdById: current.createdById,
        branchId: branch.id,
        createdAt: now,
        whatsappStatus: sendOnWhatsApp ? WhatsAppStatus.pending : WhatsAppStatus.skipped,
      );

      final updated = current.copyWith(
        cars: [
          for (final car in current.cars)
            carIds.contains(car.id) && !car.isPaid
                ? car.copyWith(
                    isPaid: true,
                    paymentMethod: paymentMethod,
                    paidById: cashier.id,
                    paidByName: cashier.name,
                    paidAt: now,
                    paidAmount: selectedSubtotal == 0
                        ? 0
                        : Formatters.roundMoney(amount * car.subtotal / selectedSubtotal),
                    invoiceId: invoice.id,
                    invoiceNumber: invoiceNumber,
                  )
                : car,
        ],
        paidAmount: Formatters.roundMoney(current.paidAmount + amount),
        paidDiscount: Formatters.roundMoney(current.paidDiscount + discountShare),
        invoiceIds: [...current.invoiceIds, invoice.id],
      );

      transaction.set(branchDoc, {
        'id': branch.id,
        'name': branch.nameAr,
        'invoice_prefix': branch.invoicePrefix,
        'invoice_counter': counter,
        'last_invoice_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      transaction.set(invoiceDoc, {
        ...invoice.toMap(),
        'created_at': FieldValue.serverTimestamp(),
        'created_at_local': Timestamp.fromDate(now),
        'whatsapp_attempts': 0,
      });

      transaction.update(orderDoc, {
        'car_items': updated.cars.map((car) => car.toMap()).toList(),
        'paid_amount': updated.paidAmount,
        'paid_discount': updated.paidDiscount,
        'invoice_ids': updated.invoiceIds,
        // كل من استلم دفعات هذا الطلب (لنقل طلبات الموظف المحذوف للأدمن)
        'paid_by_ids': FieldValue.arrayUnion([cashier.id]),
        // آخر من استلم دفعة (للتوافق)
        'paid_by_id': cashier.id,
        'paid_by_name': cashier.name,
        'paid_at': FieldValue.serverTimestamp(),
      });

      transaction.set(customerRef, {
        'phone': current.customerPhone,
        'branch_id': branch.id,
        'branch_ids': FieldValue.arrayUnion([branch.id]),
        // زيارة واحدة لكل طلب (عند أول دفعة)
        if (current.paidAmount == 0) 'visits': FieldValue.increment(1),
        'total_spent': FieldValue.increment(amount),
        'last_visit': FieldValue.serverTimestamp(),
        'last_invoice_number': invoiceNumber,
        if (!customerSnap.exists) 'created_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return (invoice: invoice, order: updated);
    });
  }

  Future<void> updateInvoiceWhatsAppStatus({
    required InvoiceModel invoice,
    required WhatsAppStatus status,
    String? error,
  }) {
    return invoicesRef(invoice.branchId).doc(invoice.id).update({
      'whatsapp_status': status.value,
      'whatsapp_error': error,
      'whatsapp_attempts': FieldValue.increment(1),
      if (status == WhatsAppStatus.sent) 'whatsapp_sent_at': FieldValue.serverTimestamp(),
    });
  }

  static DateTime startOfDay(DateTime value) => DateTime(value.year, value.month, value.day);

  /// فواتير اليوم لفرع واحد (الأحدث أولاً).
  /// [employeeId]: لعرض فواتير الموظف الحالي فقط.
  Stream<List<InvoiceModel>> streamTodayInvoices(String branchId, {String? employeeId}) {
    final start = startOfDay(DateTime.now());
    return invoicesRef(branchId)
        .where('created_at', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .orderBy('created_at', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(InvoiceModel.fromFirestore)
              .where((invoice) => employeeId == null || invoice.employeeId == employeeId)
              .toList(),
        );
  }

  /// فواتير فترة زمنية لفرع أو أكثر: [from, to)
  /// [refresh]: من الخادم مباشرة (السحب للأسفل).
  Future<List<InvoiceModel>> fetchInvoices({
    required List<String> branchIds,
    required DateTime from,
    required DateTime to,
    bool refresh = false,
  }) async {
    final queries = [
      for (final branchId in branchIds)
        invoicesRef(branchId)
            .where('created_at', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
            .where('created_at', isLessThan: Timestamp.fromDate(to))
            .orderBy('created_at', descending: true),
    ];
    if (refresh) await ServerRefresh.run(queries);
    final options = GetOptions(source: refresh ? Source.cache : Source.serverAndCache);
    final snapshots = await Future.wait(queries.map((query) => query.get(options)));
    final invoices = snapshots
        .expand((snapshot) => snapshot.docs.map(InvoiceModel.fromFirestore))
        .toList();
    invoices.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return invoices;
  }

  /// نقل الفاتورة إلى سلة المحذوفات مع خصمها من إحصائيات العميل (الزيارات والإنفاق).
  Future<void> deleteInvoice(InvoiceModel invoice, {required String deletedBy}) async {
    final customerRef = customerDoc(invoice.branchId, invoice.customerPhone);
    final customer = await customerRef.get();
    await _moveToTrash(
      invoicesRef(invoice.branchId).doc(invoice.id),
      type: TrashType.invoice,
      title: invoice.invoiceNumber,
      deletedBy: deletedBy,
      extra: (batch) {
        if (!customer.exists) return;
        batch.update(customerRef, {
          'visits': FieldValue.increment(-1),
          'total_spent': FieldValue.increment(-invoice.totalAmount),
        });
      },
    );
  }

  // ---------------------------------------------------------------------------
  // سلة المحذوفات
  // ---------------------------------------------------------------------------

  /// ينسخ المستند كاملاً إلى `trash` ثم يحذفه من مكانه — في عملية واحدة.
  Future<void> _moveToTrash(
    DocumentReference<Map<String, dynamic>> ref, {
    required TrashType type,
    required String title,
    required String deletedBy,
    void Function(WriteBatch batch)? extra,
    Map<String, dynamic> fields = const {},
  }) async {
    final snapshot = await ref.get();
    final data = snapshot.data();
    if (data == null) {
      throw AppException(
        tr('العنصر غير موجود أو حُذف مسبقاً', 'Item not found or already deleted'),
      );
    }
    final batch = _db.batch();
    batch.set(_trash.doc(), {
      'type': type.value,
      'path': ref.path,
      'data': data,
      'title': title,
      'deleted_by': deletedBy,
      'deleted_at': FieldValue.serverTimestamp(),
      ...fields,
    });
    batch.delete(ref);
    extra?.call(batch);
    await batch.commit();
  }

  /// محتويات السلة (الأحدث حذفاً أولاً).
  Stream<List<TrashItem>> streamTrash() {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return _trash.snapshots().map((snapshot) {
      final items = snapshot.docs.map(TrashItem.fromFirestore).toList();
      items.sort((a, b) => (b.deletedAt ?? DateTime.now()).compareTo(a.deletedAt ?? epoch));
      return items;
    });
  }

  /// إرجاع العنصر إلى مكانه الأصلي بنفس بياناته.
  Future<void> restoreFromTrash(TrashItem item) async {
    final target = _db.doc(item.path);
    if ((await target.get()).exists) {
      throw AppException(
        tr('يوجد عنصر بنفس المعرف في مكانه الأصلي', 'An item with the same ID already exists'),
      );
    }

    final batch = _db.batch();
    switch (item.type) {
      case TrashType.user:
        final pin = parseLegacyName(item.data['pin']);
        if (await isPinTaken(pin, excludeUserId: target.id)) {
          throw AppException(
            tr(
              'لا يمكن الاستعادة: رمز الدخول $pin أصبح مستخدماً لمستخدم آخر. غيّر رمز المستخدم الآخر أولاً.',
              'Cannot restore: PIN $pin is now used by another user. Change that user\'s PIN first.',
            ),
          );
        }
      case TrashType.invoice:
        final invoice = InvoiceModel.fromMap(target.id, item.data);
        final customerRef = customerDoc(invoice.branchId, invoice.customerPhone);
        if ((await customerRef.get()).exists) {
          batch.update(customerRef, {
            'visits': FieldValue.increment(1),
            'total_spent': FieldValue.increment(invoice.totalAmount),
          });
        }
      case TrashType.service:
      case TrashType.order:
        break;
    }
    batch.set(target, item.data);
    batch.delete(_trash.doc(item.id));
    await batch.commit();
  }

  /// حذف نهائي لا يمكن التراجع عنه.
  /// حذف موظف نهائياً: تُنسب كل طلباته وفواتيره السابقة إلى الأدمن [admin].
  Future<void> deleteForever(TrashItem item, {required UserModel admin}) async {
    if (item.type == TrashType.user) {
      await reassignEmployeeWork(item.path.split('/').last, admin);
    }
    await _trash.doc(item.id).delete();
  }

  /// نقل طلبات وفواتير موظف (فتحها أو استلم دفعها) إلى حساب الأدمن.
  Future<int> reassignEmployeeWork(String employeeId, UserModel admin) async {
    if (employeeId.isEmpty || employeeId == admin.id) return 0;
    final updates = <DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>{};
    void add(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data) =>
        (updates[ref] ??= {}).addAll(data);

    for (final branch in Branch.values) {
      // الفواتير: من أتم الدفع ومن فتح الطلب
      final paid = await invoicesRef(branch.id).where('employee_id', isEqualTo: employeeId).get();
      for (final doc in paid.docs) {
        add(doc.reference, {
          'employee_id': admin.id,
          'employee_name': admin.name,
          'employee_name_en': admin.nameEn,
          'paid_by_id': admin.id,
          'paid_by_name': admin.name,
        });
      }
      final opened = await invoicesRef(
        branch.id,
      ).where('created_by_id', isEqualTo: employeeId).get();
      for (final doc in opened.docs) {
        add(doc.reference, {'created_by_id': admin.id, 'created_by_name': admin.name});
      }

      // الطلبات: من فتحها، ومن استلم دفعة أي سيارة فيها
      final orderDocs = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final query in [
        ordersRef(branch.id).where('created_by_id', isEqualTo: employeeId),
        ordersRef(branch.id).where('employee_id', isEqualTo: employeeId),
        ordersRef(branch.id).where('paid_by_ids', arrayContains: employeeId),
        ordersRef(branch.id).where('paid_by_id', isEqualTo: employeeId),
      ]) {
        for (final doc in (await query.get()).docs) {
          orderDocs[doc.id] = doc;
        }
      }
      for (final doc in orderDocs.values) {
        final data = doc.data() ?? const <String, dynamic>{};
        final order = OrderModel.fromMap(doc.id, data);
        final change = <String, dynamic>{};
        if (order.createdById == employeeId) {
          change.addAll({
            'created_by_id': admin.id,
            'created_by_name': admin.name,
            'employee_id': admin.id,
            'employee_name': admin.name,
          });
        }
        if (data['paid_by_id'] == employeeId) {
          change.addAll({'paid_by_id': admin.id, 'paid_by_name': admin.name});
        }
        if (order.cars.any((c) => c.paidById == employeeId) && data['car_items'] is List) {
          change['car_items'] = [
            for (final car in order.cars)
              (car.paidById == employeeId
                      ? car.copyWith(paidById: admin.id, paidByName: admin.name)
                      : car)
                  .toMap(),
          ];
        }
        if (data['paid_by_ids'] is List && (data['paid_by_ids'] as List).contains(employeeId)) {
          change['paid_by_ids'] = [
            for (final id in data['paid_by_ids'] as List)
              if (id != employeeId) id,
            admin.id,
          ];
        }
        if (change.isNotEmpty) add(doc.reference, change);
      }
    }

    final entries = updates.entries.toList();
    for (var i = 0; i < entries.length; i += 400) {
      final batch = _db.batch();
      for (final entry in entries.skip(i).take(400)) {
        batch.update(entry.key, entry.value);
      }
      await batch.commit();
    }
    return entries.length;
  }

  /// إفراغ السلة بالكامل. [admins]: لكل موظف في السلة (معرّف عنصر السلة) الأدمن
  /// المؤكَّد الذي تُنسب إليه طلباته.
  Future<void> emptyTrash({required Map<String, UserModel> admins}) async {
    final all = await _trash.get();
    for (final doc in all.docs) {
      final item = TrashItem.fromFirestore(doc);
      if (item.type != TrashType.user) continue;
      final admin = admins[item.id];
      if (admin == null) {
        throw AppException(
          tr('يجب تأكيد الأدمن لكل موظف محذوف', 'Confirm the admin for every deleted employee'),
        );
      }
      await reassignEmployeeWork(item.path.split('/').last, admin);
    }
    for (var i = 0; i < all.docs.length; i += 400) {
      final batch = _db.batch();
      for (final doc in all.docs.skip(i).take(400)) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  // ---------------------------------------------------------------------------
  // العملاء
  // ---------------------------------------------------------------------------

  Future<CustomerModel?> getCustomer(String branchId, String phone) async {
    final doc = await customerDoc(branchId, phone).get();
    return doc.exists ? CustomerModel.fromFirestore(doc) : null;
  }

  /// اقتراح العملاء أثناء كتابة أول أرقام الهاتف (من قاعدة العملاء الموحدة لكل الفروع).
  Future<List<CustomerModel>> searchCustomersByPhone(String branchId, String phonePrefix) async {
    if (phonePrefix.isEmpty) return const [];
    final snapshot = await customersCollection
        .orderBy(FieldPath.documentId)
        .startAt([phonePrefix])
        .endAt(['$phonePrefix\uf8ff'])
        .limit(6)
        .get();
    return snapshot.docs.map(CustomerModel.fromFirestore).toList();
  }

  /// البحث عن عميل برقم سيارة يملكها (مطابقة كاملة للرقم) — في كل الفروع.
  Future<List<CustomerModel>> searchCustomersByCar(String branchId, String carNumber) async {
    final number = carNumber.replaceAll(' ', '');
    if (number.isEmpty) return const [];
    final snapshot = await customersCollection
        .where('car_numbers', arrayContains: number)
        .limit(10)
        .get();
    return snapshot.docs.map(CustomerModel.fromFirestore).toList();
  }

  /// عملاء الفرع مرتبين حسب آخر زيارة.
  Stream<List<CustomerModel>> streamCustomers(String branchId) {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return _branchCustomers(branchId).snapshots().map((snapshot) {
      final customers = snapshot.docs.map(CustomerModel.fromFirestore).toList();
      customers.sort((a, b) => (b.lastVisit ?? epoch).compareTo(a.lastVisit ?? epoch));
      return customers;
    });
  }

  // ---------------------------------------------------------------------------
  // تقييمات العملاء (من صفحة الويب)
  // ---------------------------------------------------------------------------

  /// كل التقييمات (الأحدث أولاً).
  Stream<List<RatingModel>> streamRatings() {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return _db.collection('ratings').snapshots().map((snapshot) {
      final ratings = snapshot.docs.map(RatingModel.fromFirestore).toList();
      ratings.sort((a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch));
      return ratings;
    });
  }

  Future<void> deleteRating(String id) => _db.collection('ratings').doc(id).delete();
}
