import 'dart:async';
import 'dart:convert';

import 'package:carwash_pos/core/app_constants.dart';
import 'package:carwash_pos/core/app_settings.dart';
import 'package:carwash_pos/core/app_theme.dart';
import 'package:carwash_pos/core/business_config.dart';
import 'package:carwash_pos/models/app_enums.dart';
import 'package:carwash_pos/models/user_model.dart';
import 'package:carwash_pos/models/vip_customer_model.dart';
import 'package:carwash_pos/screens/admin/vip_customers_tab.dart';
import 'package:carwash_pos/services/door_poster_pdf.dart';
import 'package:carwash_pos/services/loyalty_service.dart';
import 'package:carwash_pos/services/server_refresh.dart';
import 'package:carwash_pos/widgets/dynamic_qr_dialog.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';

class FakeLoyaltyService extends LoyaltyService {
  final results = StreamController<VipEvent?>.broadcast();
  VipEvent? latest = const VipEvent(id: 'old', type: VipEventType.star, stars: 1);
  int created = 0;
  Object? error;

  @override
  Future<DynamicQr> createQr(String branchId) async {
    if (error != null) throw error!;
    created++;
    return DynamicQr(url: 'https://vip.test/s#$created', seconds: 30, deviceId: 'd1');
  }

  @override
  Future<VipEvent?> latestScan(String deviceId) async => latest;

  int refreshed = 0;
  Object? refreshError;
  final live = StreamController<VipCustomerModel?>.broadcast();

  @override
  Future<void> refreshCustomers() async {
    refreshed++;
    if (refreshError != null) throw refreshError!;
  }

  @override
  Stream<VipCustomerModel?> streamCustomer(String id) => live.stream;

  @override
  Stream<VipEvent?> streamScanResult(String deviceId) => results.stream;

  final deleted = <String>[];

  @override
  Future<void> deleteCard(VipCustomerModel customer) async => deleted.add(customer.id);

  @override
  Stream<List<VipEvent>> streamHistory(String customerId) => Stream.value(const []);

  @override
  Stream<List<VipCustomerModel>> streamCustomers() => Stream.value(const [
    VipCustomerModel(
      id: '96890000001_north',
      phone: '96890000001',
      name: 'سعيد',
      branchId: 'north',
      walletAdded: true,
      stars: 5,
      hasFreeWash: true,
    ),
    VipCustomerModel(
      id: '971501234567_south',
      phone: '971501234567',
      name: 'Ahmed',
      branchId: 'south',
      stars: 2,
    ),
  ]);
}

final _south = Branch.tryParse('south')!;

const _user = UserModel(
  id: 'u1',
  name: 'موظف',
  pin: '',
  role: UserRole.employee,
  branch: 'north',
);

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.current(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: child),
  ),
);

void main() {
  late FakeLoyaltyService service;

  setUp(() {
    service = FakeLoyaltyService();
    LoyaltyService.instance = service;
    AppSettings.instance.debugSet(language: AppLanguage.arabic, branchId: 'north');
  });

  testWidgets('scan results: old ignored, star shown, free wash waits for the cashier', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const DynamicQrDialog(user: _user)));
    await tester.pump();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(service.created, 1);

    VipEvent event(String id, VipEventType type, int stars) =>
        VipEvent(id: id, type: type, stars: stars, name: 'سعيد', phone: '96890000001');

    service.results.add(event('old', VipEventType.redeemed, 0));
    await tester.pump();
    await tester.pump();
    expect(find.byType(QrImageView), findsOneWidget);

    service.results.add(event('e1', VipEventType.star, 3));
    await tester.pump();
    await tester.pump();
    expect(find.text('تمت إضافة نجمة'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(service.created, 2);

    service.results.add(event('e2', VipEventType.redeemed, 0));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('غسلة مجانية: لا تأخذ مبلغاً'), findsOneWidget);
    await tester.ensureVisible(find.text('تم'));
    await tester.pump();
    await tester.tap(find.text('تم'));
    await tester.pump();
    expect(service.created, 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a server error offers a retry', (tester) async {
    service.error = const LoyaltyException('network', 'لا يوجد اتصال');
    await tester.pumpWidget(_app(const DynamicQrDialog(user: _user)));
    await tester.pump();
    expect(find.text('لا يوجد اتصال'), findsOneWidget);
    service.error = null;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VIP tab lists, searches and filters customers', (tester) async {
    await tester.pumpWidget(_app(const VipCustomersTab()));
    await tester.pump();
    expect(find.text('سعيد'), findsOneWidget);
    expect(find.text('2 / 5'), findsOneWidget);
    expect(find.text('في المحفظة'), findsOneWidget);
    expect(find.text('لم تُضف بعد'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    final southChip = find.widgetWithText(FilterChip, _south.nameAr);
    await tester.tap(southChip);
    await tester.pump();
    expect(find.text('سعيد'), findsNothing);
    expect(find.text('Ahmed'), findsOneWidget);
    await tester.tap(southChip);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '٩٠٠٠');
    await tester.pump();
    expect(find.text('Ahmed'), findsNothing);
    expect(find.text('سعيد'), findsOneWidget);
  });

  testWidgets('pull to refresh asks the server, and a failure keeps the list', (tester) async {
    await tester.pumpWidget(_app(const VipCustomersTab()));
    await tester.pump();
    Future<void> pull() async {
      await tester.fling(find.text('سعيد'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
    }

    await pull();
    expect(service.refreshed, 1);
    service.refreshError = const LoyaltyException('network', 'لا يوجد اتصال');
    await pull();
    expect(service.refreshed, 2);
    expect(find.text('لا يوجد اتصال'), findsOneWidget);
    expect(find.text('سعيد'), findsOneWidget);
  });

  testWidgets('a new star shows while the customer details are open', (tester) async {
    await tester.pumpWidget(_app(const VipCustomersTab()));
    await tester.pump();
    await tester.tap(find.text('Ahmed'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 5'), findsNothing);
    service.live.add(
      const VipCustomerModel(
        id: '971501234567_south',
        phone: '971501234567',
        name: 'Ahmed',
        branchId: 'south',
        stars: 3,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 / 5'), findsOneWidget);
  });

  testWidgets('a scan missed on a weak connection appears with the next code', (tester) async {
    await tester.pumpWidget(_app(const DynamicQrDialog(user: _user)));
    await tester.pump();
    service.latest = const VipEvent(
      id: 'missed',
      type: VipEventType.star,
      stars: 2,
      name: 'سعيد',
      phone: '96890000001',
    );
    final pull = find.byType(SingleChildScrollView);
    await tester.drag(pull, const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('تمت إضافة نجمة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('a stuck connection is reopened once, other errors are reported', () async {
    var fetches = 0, reconnects = 0;
    Future<void> run(Future<Object?> Function() fetch) => ServerRefresh.attempt(
      fetch: () {
        fetches++;
        return fetch();
      },
      reconnect: () async => reconnects++,
      patience: const Duration(milliseconds: 20),
    );
    await run(() async => null);
    expect((fetches, reconnects), (1, 0));
    await run(() => reconnects == 0 ? Completer<void>().future : Future.value());
    expect((fetches, reconnects), (3, 1));
    await expectLater(run(() => Completer<void>().future), throwsA(isA<TimeoutException>()));
    expect(reconnects, 2);
    await expectLater(
      run(() async => throw FirebaseException(plugin: 'x', code: 'permission-denied')),
      throwsA(isA<FirebaseException>()),
    );
    expect(reconnects, 2);
  });

  testWidgets('deleting a card needs confirmation', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const VipCustomersTab()));
    await tester.pump();
    await tester.tap(find.text('Ahmed'));
    await tester.pumpAndSettle();
    expect(find.text('${BusinessConfig.nameAr} - ${_south.nameAr}'), findsOneWidget);
    expect(find.text(_south.activityAr), findsOneWidget);
    final delete = find.byKey(const ValueKey('vip_delete_card'));
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(service.deleted, isEmpty);
    await tester.tap(find.text('حذف نهائي'));
    await tester.pumpAndSettle();
    expect(service.deleted, ['971501234567_south']);
    expect(delete, findsNothing);
  });

  test('server errors become localized messages', () {
    http.Response reply(int status, Object body) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    expect(LoyaltyService.parseResponse(reply(200, {'ok': true})), {'ok': true});
    final error = {'error': 'invalid_pin', 'message': 'رمز الدخول غير صحيح.'};
    expect(
      () => LoyaltyService.parseResponse(reply(401, error)),
      throwsA(
        isA<LoyaltyException>()
            .having((e) => e.code, 'code', 'invalid_pin')
            .having((e) => e.message, 'message', 'رمز الدخول غير صحيح.'),
      ),
    );
    expect(
      () => LoyaltyService.parseResponse(http.Response('<html>', 502)),
      throwsA(isA<LoyaltyException>().having((e) => e.code, 'code', 'server')),
    );
  });

  testWidgets('the QR dialog follows the app theme, and the code stays on white', (tester) async {
    for (final (mode, color) in [
      (ThemeMode.light, const Color(0xFFFFFFFF)),
      (ThemeMode.dark, const Color(0xFF1B2029)),
    ]) {
      AppSettings.instance.debugSet(themeMode: mode);
      await tester.pumpWidget(_app(const DynamicQrDialog(user: _user)));
      await tester.pump();
      expect(tester.widget<Dialog>(find.byType(Dialog)).backgroundColor, color);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('door poster PDF is generated', (tester) async {
    await tester.runAsync(() async {
      final bytes = await DoorPosterPdf.generate(_south);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });
}
