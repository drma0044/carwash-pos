// Generated from business.json by tools/configure.mjs. Do not edit.

class BusinessConfig {
  BusinessConfig._();

  static const String nameAr = 'مغسلة النموذج';
  static const String nameEn = 'Demo Car Wash';
  static const String activityAr = 'تلميع و تغيير زيوت السيارات';
  static const String activityEn = 'Car Polishing & Oil Change';
  static const String phone = '90000001';
  static const String registrationNumber = '0000000';
  static const String loyaltyServer = 'https://vip.your-subdomain.workers.dev';
  static const String ratingPage = 'https://your-project.web.app';

  static const List<BranchConfig> branches = [
    BranchConfig(
      id: 'north',
      nameAr: 'فرع الشمال',
      nameEn: 'North Branch',
      shortAr: 'الشمال',
      shortEn: 'North',
      invoicePrefix: 'NTH',
      activityAr: 'تنظيف و تلميع السيارات',
      activityEn: 'Car Cleaning & Polishing',
    ),
    BranchConfig(
      id: 'south',
      nameAr: 'فرع الجنوب',
      nameEn: 'South Branch',
      shortAr: 'الجنوب',
      shortEn: 'South',
      invoicePrefix: 'STH',
      activityAr: 'تلميع و تغيير زيوت السيارات',
      activityEn: 'Car Polishing & Oil Change',
    ),
  ];
}

class BranchConfig {
  const BranchConfig({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.shortAr,
    required this.shortEn,
    required this.invoicePrefix,
    required this.activityAr,
    required this.activityEn,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final String shortAr;
  final String shortEn;
  final String invoicePrefix;
  final String activityAr;
  final String activityEn;
}
