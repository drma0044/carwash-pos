import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_constants.dart';
import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../models/staff_phone_model.dart';
import '../models/user_model.dart';
import '../models/vip_customer_model.dart';
import 'firestore_service.dart';
import 'phone_identity.dart';
import 'server_refresh.dart';

/// خطأ من خادم الولاء مع رمزه (مثل `device_taken`) وبياناته الإضافية.
class LoyaltyException extends AppException {
  const LoyaltyException(this.code, super.message, [this.data = const {}]);

  final String code;
  final Map<String, dynamic> data;
}

/// باركود متغير جديد من الخادم.
class DynamicQr {
  const DynamicQr({required this.url, required this.seconds, required this.deviceId});

  final String url;
  final int seconds;
  final String deviceId;
}

/// الاتصال بخادم الولاء (Cloudflare Worker) وقراءة بيانات الولاء من Firestore.
///
/// الدخول بالـ PIN يتم في الخادم، فيعيد جلسة Firebase تحمل دور الموظف.
/// لا يوجد أي مفتاح سري في التطبيق.
class LoyaltyService {
  LoyaltyService({http.Client? client}) : _client = client ?? http.Client();

  static LoyaltyService _instance = LoyaltyService();

  static LoyaltyService get instance => _instance;

  @visibleForTesting
  static set instance(LoyaltyService value) => _instance = value;

  final http.Client _client;

  static const _deviceIdKey = 'loyalty_device_id';
  static const _deviceSecretKey = 'loyalty_device_secret';

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  // ---------------------------------------------------------------------------
  // الاتصال
  // ---------------------------------------------------------------------------

  /// ترجمة رسائل الخادم (العربية) لواجهة الإنجليزية.
  static const _english = <String, String>{
    'invalid_pin': 'Wrong PIN.',
    'register_device': 'Register this device to continue.',
    'device_taken': 'Another device is registered with this PIN. Contact the administration.',
    'device_blocked': 'This device is blocked by the administration.',
    'own_device': 'You cannot block the device you are using.',
    'bad_device': 'Device not found.',
    'update_app': 'This version is old. Install the latest version of the app.',
    'inactive': 'This account is deactivated. Contact the administration.',
    'too_many': 'Too many attempts. Try again in 15 minutes.',
    'unauthorized': 'Session expired. Please log in again.',
    'admin_only': 'Admins only.',
    'bad_branch': 'Choose this device\'s branch in Settings.',
    'bad_settings': 'Check the cooldown, coordinates and notification texts.',
    'bad_api_key': 'Invalid WalletWallet API key format.',
    'not_registered': 'No card for this number.',
    'wallet_unavailable': 'The wallet service is not responding. Nothing was deleted. Try again.',
  };

  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authorized = true,
  }) async {
    final request = http.Request(method, Uri.parse('${LoyaltyConfig.baseUrl}/api/staff/$path'));
    if (authorized) {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      request.headers['authorization'] = 'Bearer $token';
    }
    if (body != null) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 20)),
      );
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw LoyaltyException(
        'network',
        tr(
          'لا يوجد اتصال بالإنترنت. تحقق من الاتصال وأعد المحاولة.',
          'No internet connection. Check the connection and try again.',
        ),
      );
    }
    return parseResponse(response);
  }

  @visibleForTesting
  static Map<String, dynamic> parseResponse(http.Response response) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      data = const {};
    }
    if (response.statusCode >= 200 && response.statusCode < 300 && data.isNotEmpty) return data;
    final code = (data['error'] ?? 'server').toString();
    throw LoyaltyException(
      code,
      tr(
        (data['message'] ?? 'تعذر الاتصال بخادم الولاء. حاول مرة أخرى.').toString(),
        _english[code] ?? 'The loyalty server is not responding. Please try again.',
      ),
      data,
    );
  }

  // ---------------------------------------------------------------------------
  // الدخول
  // ---------------------------------------------------------------------------

  /// يتحقق من الـ PIN في الخادم ويبدأ جلسة Firebase بدور المستخدم.
  ///
  /// أول دخول للعامل يرمي `register_device`، وبعد موافقته يُعاد الطلب مع [registerDevice].
  Future<UserModel> loginWithPin(String pin, {bool registerDevice = false}) async {
    final phone = await PhoneIdentity.load();
    final prefs = await SharedPreferences.getInstance();
    final data = await _call(
      'POST',
      'login',
      authorized: false,
      body: {
        'pin': pin,
        'device_id': prefs.getString(_deviceIdKey),
        'device_secret': prefs.getString(_deviceSecretKey),
        'hardware_id': phone.id,
        'device_model': phone.model,
        'device_os': phone.os,
        if (registerDevice) 'register_device': true,
      },
    );
    if (data['device_secret'] != null) {
      await prefs.setString(_deviceIdKey, data['device_id'] as String);
      await prefs.setString(_deviceSecretKey, data['device_secret'] as String);
    }
    await FirebaseAuth.instance.signInWithCustomToken(data['token'] as String);
    final user = await FirestoreService.instance.getUser(data['user_id'] as String);
    if (user == null) {
      throw AppException(tr('تم حذف هذا الحساب.', 'This account was deleted.'));
    }
    return user;
  }

  /// يصدر `true` عندما تنهي الإدارة جلسة هذا الجهاز (حظر أو إزالة تسجيل أو هاتف آخر).
  Stream<bool> streamSessionEnded() async* {
    final id = (await SharedPreferences.getInstance()).getString(_deviceIdKey);
    if (id == null) return;
    // غياب المستند في الذاكرة المؤقتة قد يعني ضعف الاتصال فقط، فلا نعتمد إلا على رد الخادم
    yield* _db
        .collection('staff_devices')
        .doc(id)
        .snapshots()
        .map((doc) => !doc.exists && !doc.metadata.isFromCache);
  }

  // ---------------------------------------------------------------------------
  // إدارة الأجهزة (للأدمن)
  // ---------------------------------------------------------------------------

  Future<DevicesOverview> getDevices() async =>
      DevicesOverview.fromMap(await _call('GET', 'devices'));

  Future<DevicesOverview> releaseDevice(String userId) async =>
      DevicesOverview.fromMap(await _call('POST', 'device-release', body: {'user_id': userId}));

  Future<DevicesOverview> setDeviceBlocked(String phoneId, {required bool blocked}) async =>
      DevicesOverview.fromMap(
        await _call('POST', 'device-block', body: {'phone_id': phoneId, 'blocked': blocked}),
      );

  // ---------------------------------------------------------------------------
  // الباركود والإعدادات
  // ---------------------------------------------------------------------------

  Future<DynamicQr> createQr(String branchId) async {
    final data = await _call('POST', 'qr', body: {'branch_id': branchId});
    return DynamicQr(
      url: data['url'] as String,
      seconds: (data['seconds'] as num).toInt(),
      deviceId: data['device_id'] as String,
    );
  }

  Future<void> savePushToken(String? token) =>
      _call('POST', 'push-token', body: {'fcm_token': token});

  /// رابط استرجاع لمرة واحدة (24 ساعة) يفتح البطاقة نفسها على هاتف العميل الجديد.
  Future<String> createRecoveryLink(String phone) async =>
      (await _call('POST', 'recovery-link', body: {'phone': phone}))['url'] as String;

  /// حذف نهائي لبطاقة العميل في فرع واحد (للأدمن فقط).
  Future<void> deleteCard(VipCustomerModel customer) =>
      _call('POST', 'delete-card', body: {'phone': customer.phone, 'branch': customer.branchId});

  Future<LoyaltySettings> getSettings() async =>
      LoyaltySettings.fromMap(await _call('GET', 'settings'));

  Future<LoyaltySettings> saveSettings(LoyaltySettings settings, {String apiKey = ''}) async =>
      LoyaltySettings.fromMap(
        await _call(
          'POST',
          'settings',
          body: {...settings.toMap(), if (apiKey.trim().isNotEmpty) 'api_key': apiKey.trim()},
        ),
      );

  // ---------------------------------------------------------------------------
  // القراءة من Firestore
  // ---------------------------------------------------------------------------

  Query<Map<String, dynamic>> get _customers =>
      _db.collection('vip_customers').orderBy('created_at', descending: true).limit(1000);

  Query<Map<String, dynamic>> get _notifications =>
      _db.collection('staff_notifications').orderBy('created_at', descending: true).limit(50);

  DocumentReference<Map<String, dynamic>> _customer(String id) =>
      _db.collection('vip_customers').doc(id);

  Query<Map<String, dynamic>> _history(String customerId) =>
      _customer(customerId).collection('history').orderBy('created_at', descending: true).limit(30);

  Stream<List<VipCustomerModel>> streamCustomers() =>
      _customers.snapshots().map((s) => s.docs.map(VipCustomerModel.fromFirestore).toList());

  /// بطاقة واحدة مباشرة، حتى تظهر النجمة الجديدة في تفاصيل العميل المفتوحة. null = حُذفت.
  Stream<VipCustomerModel?> streamCustomer(String id) => _customer(
    id,
  ).snapshots().map((doc) => doc.exists ? VipCustomerModel.fromFirestore(doc) : null);

  Stream<List<VipEvent>> streamHistory(String customerId) => _history(
    customerId,
  ).snapshots().map((s) => [for (final doc in s.docs) VipEvent.fromMap(doc.id, doc.data())]);

  Future<void> refreshCustomers() => ServerRefresh.run([_customers]);
  Future<void> refreshCustomer(String id) => ServerRefresh.run([_customer(id), _history(id)]);
  Future<void> refreshNotifications() => ServerRefresh.run([_notifications]);

  /// آخر مسح محفوظ في الخادم لباركود هذا الجهاز.
  Future<VipEvent?> latestScan(String deviceId) async {
    final doc = await _db
        .collection('qr_results')
        .doc(deviceId)
        .get(const GetOptions(source: Source.server));
    final data = doc.data();
    return data == null ? null : VipEvent.fromMap(doc.id, data);
  }

  /// نتيجة آخر مسح للباركود المعروض على هذا الجهاز.
  Stream<VipEvent?> streamScanResult(String deviceId) =>
      _db.collection('qr_results').doc(deviceId).snapshots().map((doc) {
        final data = doc.data();
        return data == null ? null : VipEvent.fromMap(doc.id, data);
      });

  Stream<List<StaffNotification>> streamNotifications() => _notifications.snapshots().map(
    (s) => [for (final doc in s.docs) StaffNotification.fromMap(doc.id, doc.data())],
  );
}
