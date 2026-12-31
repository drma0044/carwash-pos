/// الثوابت العامة لنظام Carwash POS:
/// بيانات المؤسسة، الفروع، مسارات Firestore، والقيم الافتراضية.
library;

import 'app_settings.dart';
import 'business_config.dart';

/// بيانات المؤسسة كما تظهر في الواجهات وفي ترويسة فاتورة الـ PDF.
/// القيم من `business.json` عبر `node tools/configure.mjs`.
class BusinessInfo {
  BusinessInfo._();

  static const String nameAr = BusinessConfig.nameAr;
  static const String nameEn = BusinessConfig.nameEn;

  /// الاسم بلغة الواجهة.
  static String get name => tr(nameAr, nameEn);

  static const String activityAr = BusinessConfig.activityAr;
  static const String activityEn = BusinessConfig.activityEn;

  /// نشاط المغسلة حسب فرع الجهاز الحالي (بلغة الواجهة).
  static String get activity =>
      Branch.tryParse(AppSettings.instance.branchId)?.activity ?? tr(activityAr, activityEn);

  /// النشاط بالعربية حسب الفرع (للفاتورة والواتساب والإكسل).
  static String activityArFor(String? branchId) =>
      Branch.tryParse(branchId)?.activityAr ?? activityAr;

  static const String commercialRegistrationLabel = 'س . ت';
  static const String commercialRegistration = BusinessConfig.registrationNumber;

  /// رقم التواصل الموحد في كل الفواتير.
  static const String contactPhone = BusinessConfig.phone;

  static const String logoAsset = 'assets/images/logo.png';
  static const String currencySymbol = 'R.O';
}

/// فروع المغسلة. كل فرع له بيانات منفصلة داخل `branches/{branchId}`.
class Branch {
  const Branch._(
    this.id,
    this.nameAr,
    this.nameEn,
    this.shortAr,
    this.shortEn,
    this.invoicePrefix,
    this.activityAr,
    this.activityEn,
  );

  final String id;

  /// الاسم العربي الثابت مثل: فرع الشمال (يُستخدم في فاتورة الـ PDF)
  final String nameAr;
  final String nameEn;
  final String shortAr;
  final String shortEn;

  /// بادئة رقم الفاتورة مثل: NTH-000001
  final String invoicePrefix;

  /// المسمى التجاري لنشاط الفرع.
  final String activityAr;
  final String activityEn;

  String get activity => tr(activityAr, activityEn);

  /// الاسم بلغة الواجهة الحالية.
  String get name => tr(nameAr, nameEn);
  String get shortName => tr(shortAr, shortEn);

  static const Branch north = Branch._(
    'north',
    BusinessConfig.northNameAr,
    BusinessConfig.northNameEn,
    BusinessConfig.northShortAr,
    BusinessConfig.northShortEn,
    BusinessConfig.northInvoicePrefix,
    BusinessConfig.northActivityAr,
    BusinessConfig.northActivityEn,
  );
  static const Branch south = Branch._(
    'south',
    BusinessConfig.southNameAr,
    BusinessConfig.southNameEn,
    BusinessConfig.southShortAr,
    BusinessConfig.southShortEn,
    BusinessConfig.southInvoicePrefix,
    BusinessConfig.southActivityAr,
    BusinessConfig.southActivityEn,
  );

  static const List<Branch> values = [north, south];

  /// قيمة الفرع الخاصة بالأدمن (صلاحية على جميع الفروع).
  static const String allBranchesId = 'all';

  static Branch? tryParse(String? id) {
    for (final branch in values) {
      if (branch.id == id) return branch;
    }
    return null;
  }

  static String displayName(String? id) {
    if (id == allBranchesId) return tr('جميع الفروع', 'All branches');
    return tryParse(id)?.name ?? (id == null || id.isEmpty ? '-' : id);
  }

  /// الاسم العربي الثابت (لفاتورة الـ PDF).
  static String arabicName(String? id) => tryParse(id)?.nameAr ?? (id ?? '-');
}

/// أسماء المجموعات والمستندات في Cloud Firestore.
class FirestorePaths {
  FirestorePaths._();

  static const String users = 'users';
  static const String services = 'services';
  static const String branches = 'branches';
  static const String invoices = 'invoices';
  static const String customers = 'customers';
  static const String orders = 'orders';
  static const String settings = 'settings';

  /// سلة المحذوفات (للاستعادة عند الحذف بالخطأ)
  static const String trash = 'trash';

  /// settings/app_meta (علامات التهيئة الأولى Seed)
  static const String appMetaDoc = 'app_meta';

  /// settings/app_config (نسبة الضريبة)
  static const String appConfigDoc = 'app_config';
}

/// روابط خادم الولاء (لا تحتوي على أي مفتاح سري).
class LoyaltyConfig {
  LoyaltyConfig._();

  /// خادم الولاء وصفحات العميل (Cloudflare Worker).
  static const String baseUrl = BusinessConfig.loyaltyServer;

  /// رابط باركود الباب المطبوع: ثابت على Firebase Hosting ويحوّل إلى صفحة التسجيل.
  static const String doorUrl = '${BusinessConfig.ratingPage}/vip';

  /// رابط ملصق الفرع: صفحة التسجيل وفرعها مختار مسبقاً.
  static String doorUrlFor(Branch branch) => '$doorUrl?branch=${branch.id}';
}

/// القيم الافتراضية وإعدادات السلوك العامة.
class AppDefaults {
  AppDefaults._();

  static const int pinLength = 4;

  /// الفاصل الزمني الآمن بين رسائل الحملة الإعلانية.
  static const Duration campaignDelay = Duration(seconds: 3);

  /// حماية شاشة الدخول من التخمين.
  static const int maxLoginAttempts = 5;
  static const Duration loginLockDuration = Duration(seconds: 30);
}
