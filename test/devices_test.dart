import 'package:carwash_pos/core/app_settings.dart';
import 'package:carwash_pos/core/app_theme.dart';
import 'package:carwash_pos/models/staff_phone_model.dart';
import 'package:carwash_pos/models/user_model.dart';
import 'package:carwash_pos/screens/admin/devices_screen.dart';
import 'package:carwash_pos/screens/pin_login_screen.dart';
import 'package:carwash_pos/services/loyalty_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeDevices extends LoyaltyService {
  final logins = <bool>[];
  final actions = <String>[];
  String firstError = 'register_device';

  @override
  Future<UserModel> loginWithPin(String pin, {bool registerDevice = false}) async {
    logins.add(registerDevice);
    if (registerDevice) throw const LoyaltyException('stop', 'وصل التسجيل');
    throw LoyaltyException(firstError, 'يوجد جهاز آخر مسجل بهذا الرمز. راجع الإدارة.', const {
      'user_name': 'خالد',
    });
  }

  DevicesOverview _view({bool blocked = false, bool owned = true}) => DevicesOverview.fromMap({
    'phones': [
      {
        'id': 'me',
        'model': 'Google Pixel 8',
        'os': 'Android 15',
        'blocked': false,
        'current': true,
        'last_login_at': '2026-12-16T09:00:00Z',
        'last_user_name': 'المدير',
        'last_role': 'admin',
        'owners': <Object>[],
      },
      {
        'id': 'p1',
        'model': 'Samsung SM-A155F',
        'os': 'Android 14',
        'blocked': blocked,
        'current': false,
        'last_login_at': '2026-12-16T08:00:00Z',
        'last_user_name': 'خالد',
        'last_role': 'employee',
        'owners': [
          if (owned)
            {'user_id': 'u1', 'user_name': 'خالد', 'registered_at': '2026-12-16T07:00:00Z'},
        ],
      },
    ],
    'denied': [
      {
        'phone_id': 'p2',
        'model': 'Xiaomi Redmi',
        'os': 'Android 13',
        'count': 3,
        'at': '2026-12-16T08:30:00Z',
        'user_id': 'u1',
        'user_name': 'خالد',
        'blocked': false,
      },
    ],
  });

  @override
  Future<DevicesOverview> getDevices() async => _view();

  @override
  Future<DevicesOverview> releaseDevice(String userId) async {
    actions.add('release $userId');
    return _view(owned: false);
  }

  @override
  Future<DevicesOverview> setDeviceBlocked(String phoneId, {required bool blocked}) async {
    actions.add('block $phoneId $blocked');
    return _view(blocked: blocked);
  }
}

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.current(),
  builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
  home: child,
);

void main() {
  late FakeDevices service;

  setUp(() {
    LoyaltyService.instance = service = FakeDevices();
    AppSettings.instance.debugSet(language: AppLanguage.arabic, branchId: 'north');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.example.carwash/device'),
      (_) async => {'id': 'abcdef0123456789', 'model': 'Samsung SM-A155F', 'os': 'Android 14'},
    );
  });

  Future<void> enterPin(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const PinLoginScreen()));
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('1'));
      await tester.pump();
    }
    // مؤشر التحميل يدور خلف المربع، فلا نستخدم pumpAndSettle
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('first login shows the phone, and declining registers nothing', (tester) async {
    await enterPin(tester);
    expect(find.text('تسجيل هذا الجهاز'), findsOneWidget);
    expect(find.text('Samsung SM-A155F'), findsOneWidget);
    expect(find.text('Android 14'), findsOneWidget);
    expect(find.text('خالد'), findsOneWidget);
    await tester.tap(find.text('رفض'));
    await tester.pumpAndSettle();
    expect(service.logins, [false]);
    expect(find.text('لم يُسجَّل الجهاز ولم يتم الدخول.'), findsOneWidget);
  });

  testWidgets('approving sends the registration', (tester) async {
    await enterPin(tester);
    await tester.tap(find.text('موافق'));
    await tester.pumpAndSettle();
    expect(service.logins, [false, true]);
  });

  testWidgets('another phone sees the refusal only, without the dialog', (tester) async {
    service.firstError = 'device_taken';
    await enterPin(tester);
    expect(find.text('تسجيل هذا الجهاز'), findsNothing);
    expect(find.text('يوجد جهاز آخر مسجل بهذا الرمز. راجع الإدارة.'), findsOneWidget);
    expect(service.logins, [false]);
  });

  testWidgets('admin page: release and block need confirmation, own phone has no block', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const DevicesScreen()));
    await tester.pumpAndSettle();
    expect(find.text('محاولات مرفوضة'), findsOneWidget);
    expect(find.byKey(const ValueKey('block_me')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('block_p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(service.actions, isEmpty);

    await tester.tap(find.byKey(const ValueKey('block_p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حظر'));
    await tester.pumpAndSettle();
    expect(service.actions, ['block p1 true']);
    expect(find.text('محظور'), findsOneWidget);
    expect(find.text('إلغاء الحظر'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('release_u1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إزالة التسجيل'));
    await tester.pumpAndSettle();
    expect(service.actions.last, 'release u1');
    expect(find.byKey(const ValueKey('release_u1')), findsNothing);
  });
}
