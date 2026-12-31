import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_settings.dart';

/// اسم العميل في جهات اتصال الهاتف: رقم السيارة هو اسم العميل.
String customerContactName(String carNumber, String phone) =>
    'Carwash - ${carNumber.trim().isEmpty ? phone : carNumber.trim()}';

/// نسخة واتساب المستخدمة على هذا الجهاز.
enum WhatsAppApp {
  business('com.whatsapp.w4b', 'واتساب الأعمال', 'WhatsApp Business'),
  personal('com.whatsapp', 'واتساب العادي', 'WhatsApp');

  const WhatsAppApp(this.packageName, this.labelAr, this.labelEn);

  final String packageName;
  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);

  static WhatsAppApp fromPackage(String? value) =>
      value == personal.packageName ? personal : business;
}

/// نتيجة فتح واتساب.
class WhatsAppSendResult {
  const WhatsAppSendResult._(this.success, this.error, this.packageName);

  const WhatsAppSendResult.success([String? packageName]) : this._(true, null, packageName);

  const WhatsAppSendResult.failure(String error) : this._(false, error, null);

  final bool success;
  final String? error;

  /// النسخة التي فُتحت فعلاً (قد تختلف عن المختارة إذا لم تكن مثبتة).
  final String? packageName;
}

/// الإرسال المجاني عبر تطبيق واتساب المثبت على الجهاز (بدون بوابات مدفوعة):
/// يفتح محادثة العميل مع الفاتورة مرفقة، ويضغط الموظف (إرسال).
class WhatsAppSender {
  WhatsAppSender({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.example.carwash/whatsapp_sender');

  static WhatsAppSender _instance = WhatsAppSender();

  static WhatsAppSender get instance => _instance;

  @visibleForTesting
  static set instance(WhatsAppSender value) => _instance = value;

  final MethodChannel _channel;

  /// النسخ المثبتة على الجهاز.
  Future<List<WhatsAppApp>> installedApps() async {
    try {
      final packages = await _channel.invokeListMethod<String>('installedPackages') ?? const [];
      return [
        for (final app in WhatsAppApp.values)
          if (packages.contains(app.packageName)) app,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// يطلب صلاحية جهات الاتصال (مرة واحدة) — لحفظ رقم العميل قبل فتح المحادثة.
  Future<bool> ensureContactsPermission() async {
    try {
      if (await _channel.invokeMethod<bool>('hasContactsPermission') == true) return true;
      return await _channel.invokeMethod<bool>('requestContactsPermission') == true;
    } catch (_) {
      return false;
    }
  }

  /// يحفظ الـ PDF في المجلد المؤقت ثم يفتح محادثة العميل وهو مرفق.
  Future<WhatsAppSendResult> sendPdf({
    required Uint8List pdfBytes,
    required String fileName,
    required String phone,
    required String contactName,
    required String caption,
  }) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(pdfBytes, flush: true);
      return sendFile(
        filePath: file.path,
        mimeType: 'application/pdf',
        phone: phone,
        contactName: contactName,
        caption: caption,
      );
    } catch (e) {
      return WhatsAppSendResult.failure(tr('تعذر فتح واتساب: $e', 'Could not open WhatsApp: $e'));
    }
  }

  /// يفتح محادثة الرقم مع ملف مرفق (PDF أو صورة). الأرقام الجديدة تُحفظ في جهات الاتصال
  /// وتُهيأ محادثتها أولاً ثم يُرفق الملف.
  Future<WhatsAppSendResult> sendFile({
    required String filePath,
    required String mimeType,
    required String phone,
    required String contactName,
    String caption = '',
  }) async {
    try {
      await ensureContactsPermission();
      final response = await _channel.invokeMapMethod<String, Object?>('sendFile', {
        'filePath': filePath,
        'mimeType': mimeType,
        'phone': phone,
        'contactName': contactName,
        'caption': caption,
        'preferredPackage': AppSettings.instance.whatsappPackage,
      });
      return WhatsAppSendResult.success(response?['package'] as String?);
    } on PlatformException catch (e) {
      return WhatsAppSendResult.failure(describePlatformError(e));
    } catch (e) {
      return WhatsAppSendResult.failure(tr('تعذر فتح واتساب: $e', 'Could not open WhatsApp: $e'));
    }
  }

  /// حفظ عدة أرقام في جهات الاتصال دفعة واحدة. يعيد عدد الأرقام الجديدة المحفوظة.
  Future<int> saveContacts(List<({String phone, String name})> contacts) async {
    if (!await ensureContactsPermission()) {
      throw PlatformException(
        code: 'NO_PERMISSION',
        message: tr('يجب السماح بالوصول لجهات الاتصال', 'Contacts permission is required'),
      );
    }
    return await _channel.invokeMethod<int>('saveContacts', {
          'contacts': [
            for (final c in contacts) {'phone': c.phone, 'name': c.name},
          ],
        }) ??
        0;
  }

  /// فتح تطبيق واتساب المختار.
  Future<WhatsAppSendResult> openWhatsApp() async {
    try {
      final response = await _channel.invokeMapMethod<String, Object?>('openWhatsApp', {
        'preferredPackage': AppSettings.instance.whatsappPackage,
      });
      return WhatsAppSendResult.success(response?['package'] as String?);
    } on PlatformException catch (e) {
      return WhatsAppSendResult.failure(describePlatformError(e));
    }
  }

  /// مشاركة ملف (مثل CSV) من المجلد المؤقت عبر FileProvider. يعيد false إذا تعذر.
  Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    required String title,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('shareFile', {
            'filePath': filePath,
            'mimeType': mimeType,
            'title': title,
          }) ==
          true;
    } catch (_) {
      return false;
    }
  }

  /// يفتح محادثة العميل مع نص جاهز (للإعلانات).
  Future<WhatsAppSendResult> openChat({required String phone, required String text}) async {
    try {
      final response = await _channel.invokeMapMethod<String, Object?>('openChat', {
        'phone': phone,
        'text': text,
        'preferredPackage': AppSettings.instance.whatsappPackage,
      });
      return WhatsAppSendResult.success(response?['package'] as String?);
    } on PlatformException catch (e) {
      return WhatsAppSendResult.failure(describePlatformError(e));
    } catch (e) {
      return WhatsAppSendResult.failure(tr('تعذر فتح واتساب: $e', 'Could not open WhatsApp: $e'));
    }
  }

  static String describePlatformError(PlatformException e) {
    if (e.code == 'WHATSAPP_NOT_INSTALLED') {
      return tr(
        'واتساب غير مثبت على هذا الجهاز. ثبّت واتساب أو واتساب الأعمال ثم أعد المحاولة.',
        'WhatsApp is not installed on this device. Install WhatsApp or WhatsApp Business and try again.',
      );
    }
    return tr(
      'تعذر فتح واتساب: ${e.message ?? e.code}',
      'Could not open WhatsApp: ${e.message ?? e.code}',
    );
  }
}
