import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/user_model.dart';
import '../models/vip_customer_model.dart';
import '../services/loyalty_service.dart';
import '../services/push_service.dart';
import 'common_widgets.dart';
import 'dynamic_qr_dialog.dart';
import 'pull_to_refresh.dart';

/// يُغلّف الشاشة الأولى بعد الدخول (الأدمن أو الموظف):
/// يعرض الباركود المتغير تلقائياً، ويسجل الجهاز للإشعارات، ويعرض الجديد منها فوراً.
class LoyaltySession extends StatefulWidget {
  const LoyaltySession({super.key, required this.user, required this.child});

  final UserModel user;
  final Widget child;

  @override
  State<LoyaltySession> createState() => _LoyaltySessionState();
}

class _LoyaltySessionState extends State<LoyaltySession> {
  StreamSubscription<List<StaffNotification>>? _subscription;
  final Set<String> _seen = {};

  @override
  void initState() {
    super.initState();
    _subscription = LoyaltyService.instance.streamNotifications().listen(
      _onNotifications,
      onError: (Object e) => debugPrint('Notifications: $e'),
    );
    PushService.register();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showDynamicQrDialog(context, widget.user);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _onNotifications(List<StaffNotification> items) {
    // ينبثق ما وصل خلال آخر 10 دقائق فقط، والأقدم يبقى في السجل
    final recent = DateTime.now().subtract(const Duration(minutes: 10));
    final fresh = items
        .where((n) => !_seen.contains(n.id) && (n.createdAt?.isAfter(recent) ?? false))
        .toList();
    _seen.addAll(items.map((n) => n.id));
    for (final item in fresh.reversed) {
      _popup(item);
    }
  }

  void _popup(StaffNotification item) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.local_car_wash_rounded, color: AppColors.gold, size: 44),
        title: Text(item.title, textAlign: TextAlign.center),
        content: Text(item.body, textAlign: TextAlign.center),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('حسناً', 'OK')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// سجل الإشعارات.
Future<void> showStaffNotifications(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => const _NotificationsSheet(),
);

class _NotificationsSheet extends StatefulWidget {
  const _NotificationsSheet();

  @override
  State<_NotificationsSheet> createState() => _NotificationsSheetState();
}

class _NotificationsSheetState extends State<_NotificationsSheet> {
  final _stream = LoyaltyService.instance.streamNotifications();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: SectionHeader(
              title: tr('سجل الإشعارات', 'Notifications'),
              icon: Icons.notifications_none_rounded,
            ),
          ),
          Expanded(
            child: StreamBuilder<List<StaffNotification>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) return ErrorState(message: describeError(snapshot.error!));
                if (!snapshot.hasData) return const LoadingView();
                final items = snapshot.data!;
                if (items.isEmpty) {
                  return PullToRefresh(
                    onRefresh: LoyaltyService.instance.refreshNotifications,
                    child: ListView(
                      padding: const EdgeInsets.only(top: 60),
                      children: [
                        EmptyState(
                          icon: Icons.notifications_none_rounded,
                          message: tr(
                            'يظهر هنا كل عميل يكمل 5 نجوم.',
                            'Customers who complete 5 stars appear here.',
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return PullToRefresh(
                  onRefresh: LoyaltyService.instance.refreshNotifications,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (_, i) => ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      title: Text(
                        items[i].body,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      subtitle: items[i].createdAt == null
                          ? null
                          : Text(Formatters.dateTime(items[i].createdAt!)),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
