import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/app_enums.dart';
import '../../models/order_model.dart';
import '../../models/user_model.dart';
import '../../core/app_constants.dart';
import '../../services/firestore_service.dart';
import '../../services/whatsapp_sender.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/thank_you_prompt.dart';
import 'order_form_screen.dart';
import 'payment_screen.dart';

/// تبويب (الطلبات النشطة): طلبات الفرع غير المغلقة (غير مدفوعة / مدفوعة جزئياً / بانتظار التسليم).
class OpenOrdersTab extends StatefulWidget {
  const OpenOrdersTab({super.key, required this.user, required this.branchId});

  final UserModel user;
  final String branchId;

  @override
  State<OpenOrdersTab> createState() => _OpenOrdersTabState();
}

class _OpenOrdersTabState extends State<OpenOrdersTab> with AutomaticKeepAliveClientMixin {
  late Stream<List<OrderModel>> _stream;

  /// تحديث (منذ كم دقيقة) كل دقيقة.
  Timer? _ticker;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _stream = FirestoreService.instance.streamOpenOrders(widget.branchId);
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _newOrder() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderFormScreen(user: widget.user, branchId: widget.branchId),
      ),
    );
  }

  void _edit(OrderModel order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderFormScreen(user: widget.user, branchId: widget.branchId, order: order),
      ),
    );
  }

  void _pay(OrderModel order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaymentScreen(user: widget.user, order: order),
      ),
    );
  }

  /// زر الجرس 🔔: سيارة واحدة ← تأكيد (مع تذكير إذا أُرسل سابقاً)،
  /// عدة سيارات ← نافذة لاختيار السيارات الجاهزة.
  Future<void> _notifyReady(OrderModel order) async {
    final Set<String> carIds;
    if (order.cars.length == 1) {
      final car = order.cars.first;
      if (car.isNotified) {
        final again = await confirmDialog(
          context,
          title: tr('تم الإشعار مسبقاً', 'Already notified'),
          message: tr(
            'ملاحظة: تم إرسال إشعار الجاهزية لهذه السيارة مسبقاً في الساعة '
                '${_time(car.notifiedAt)}، هل تريد الإرسال مرة أخرى؟',
            'Note: the ready notice for this car was already sent at '
                '${_time(car.notifiedAt)}. Send it again?',
          ),
          confirmText: tr('إرسال مرة أخرى', 'Send again'),
        );
        if (!again || !mounted) return;
      }
      carIds = {car.id};
    } else {
      final picked = await showDialog<Set<String>>(
        context: context,
        builder: (_) => _NotifyCarsDialog(order: order),
      );
      if (picked == null || picked.isEmpty || !mounted) return;
      carIds = picked;
    }

    final cars = order.cars.where((c) => carIds.contains(c.id)).toList();
    try {
      await FirestoreService.instance.markCarsNotified(order, carIds);
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
      return;
    }
    final result = await WhatsAppSender.instance.openChat(
      phone: order.customerPhone,
      text: readyMessage(order.branchId, cars),
    );
    if (!result.success && mounted) {
      showAppSnack(context, result.error ?? '', type: SnackType.error);
    }
  }

  static String _time(DateTime? value) =>
      value == null ? '-' : '${Formatters.time12(value)} ${Formatters.amPm(value)}';

  /// رسالة الجاهزية برقم السيارة (أو السيارات) المحددة بالضبط.
  static String readyMessage(String branchId, List<CarItem> cars) {
    final numbers = cars.map((c) => c.carDisplay).join(' و ');
    final noun = cars.length > 1 ? 'لسياراتكم أرقام' : 'لسيارتكم رقم';
    return 'مرحباً بك في ${BusinessInfo.nameEn} - ${BusinessInfo.activityArFor(branchId)} 🚗✨\n'
        'تم الانتهاء من الخدمات المقدمة $noun ($numbers)، '
        'الرجاء الحضور لاستلامها. شكراً لكم!';
  }

  /// إغلاق وتسليم الطلب نهائياً (بعد الدفع الكامل).
  Future<void> _close(OrderModel order) async {
    final pending = order.cars.where((c) => !c.isNotified).length;
    final confirmed = await confirmDialog(
      context,
      title: tr('إغلاق وتسليم الطلب', 'Close & hand over order'),
      message: pending == 0
          ? tr(
              'تم دفع وإشعار جميع السيارات. إغلاق الطلب ${order.displayNumber} ونقله إلى المكتملة؟',
              'All cars are paid and notified. Close order ${order.displayNumber} and move it to completed?',
            )
          : tr(
              'تنبيه: يوجد $pending سيارة لم يُرسل لها إشعار الجاهزية. هل تأكدت من تسليمها وتريد إغلاق الطلب؟',
              'Warning: $pending car(s) were not notified. Have they been handed over? Close the order?',
            ),
      confirmText: tr('إغلاق الطلب ✔️', 'Close order ✔️'),
    );
    if (!confirmed) return;
    try {
      await FirestoreService.instance.closeOrder(order, user: widget.user);
      if (mounted) {
        showAppSnack(
          context,
          tr('أُغلق الطلب وانتقل إلى المكتملة', 'Order closed and moved to completed'),
          type: SnackType.success,
        );
        // رسالة الشكر الختامية ورابط التقييم
        await offerThankYouMessage(context, order);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  Future<void> _cancel(OrderModel order) async {
    final confirmed = await confirmDialog(
      context,
      title: tr('إلغاء الطلب', 'Cancel order'),
      message: tr(
        'هل تريد إلغاء الطلب ${order.displayNumber} (${order.carDisplay})؟\n\n'
            'سيُنقل إلى سلة المحذوفات ويمكن للأدمن استعادته.',
        'Cancel order ${order.displayNumber} (${order.carDisplay})?\n\n'
            'It will be moved to the recycle bin and the admin can restore it.',
      ),
      confirmText: tr('إلغاء الطلب', 'Cancel order'),
      cancelText: tr('رجوع', 'Back'),
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await FirestoreService.instance.cancelOrder(order, deletedBy: widget.user.name);
      if (mounted) {
        showAppSnack(context, tr('تم إلغاء الطلب', 'Order cancelled'), type: SnackType.success);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new_order_button'),
        heroTag: 'new_order',
        onPressed: _newOrder,
        icon: const Icon(Icons.add),
        label: Text(tr('خدمة جديدة', 'New service')),
      ),
      body: StreamBuilder<List<OrderModel>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ErrorState(
              message: describeError(snapshot.error!),
              onRetry: () => setState(
                () => _stream = FirestoreService.instance.streamOpenOrders(widget.branchId),
              ),
            );
          }
          if (!snapshot.hasData) {
            return LoadingView(message: tr('جاري تحميل الطلبات...', 'Loading orders...'));
          }
          final orders = snapshot.data!;
          final unpaid = orders.fold<double>(0, (sum, order) => sum + order.remainingAmount);

          return PullToRefresh(
            onRefresh: () => FirestoreService.instance.refreshOpenOrders(widget.branchId),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                MaxWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StatGrid(
                        children: [
                          StatCard(
                            label: tr('طلبات نشطة', 'Active orders'),
                            value: '${orders.length}',
                            icon: Icons.pending_actions,
                            color: AppColors.warning,
                          ),
                          StatCard(
                            label: tr('المبلغ المتبقي', 'Amount remaining'),
                            value: Formatters.money(unpaid),
                            icon: Icons.account_balance_wallet,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (orders.isEmpty)
                        EmptyState(
                          icon: Icons.local_car_wash_outlined,
                          message: tr(
                            'لا توجد طلبات نشطة. اضغط (خدمة جديدة) لاستقبال سيارة.',
                            'No active orders. Tap "New service" to receive a car.',
                          ),
                        ),
                      for (final order in orders) ...[
                        _OrderCard(
                          order: order,
                          onTap: () => _edit(order),
                          onPay: () => _pay(order),
                          onCancel: () => _cancel(order),
                          onReady: () => _notifyReady(order),
                          onClose: () => _close(order),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onTap,
    required this.onPay,
    required this.onCancel,
    required this.onReady,
    required this.onClose,
  });

  final OrderModel order;
  final VoidCallback onTap;
  final VoidCallback onPay;
  final VoidCallback onCancel;

  /// إشعار العميل بجاهزية السيارة عبر واتساب.
  final VoidCallback onReady;

  /// إغلاق وتسليم الطلب نهائياً.
  final VoidCallback onClose;

  String _elapsed() {
    final created = order.createdAt;
    if (created == null) return '';
    final minutes = DateTime.now().difference(created).inMinutes;
    if (minutes < 1) return tr('الآن', 'just now');
    if (minutes < 60) return tr('منذ $minutes د', '$minutes min ago');
    final hours = minutes ~/ 60;
    return tr('منذ $hours س ${minutes % 60} د', '${hours}h ${minutes % 60}m ago');
  }

  @override
  Widget build(BuildContext context) {
    final state = order.paymentState;
    final hasPaidCars = order.cars.any((c) => c.isPaid);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.goldDeep,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: LtrText(
                      order.displayNumber,
                      style: TextStyle(
                        color: AppColors.gold,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: LtrText(
                      PhoneUtils.display(order.customerPhone),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(_elapsed(), style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                  PopupMenuButton<String>(
                    tooltip: tr('خيارات', 'Options'),
                    icon: Icon(Icons.more_vert, color: AppColors.textSecondary),
                    onSelected: (value) => value == 'cancel' ? onCancel() : onTap(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: Icon(Icons.edit_outlined, color: AppColors.gold),
                          title: Text(tr('تعديل الطلب', 'Edit order')),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (!hasPaidCars)
                        PopupMenuItem(
                          value: 'cancel',
                          child: ListTile(
                            leading: Icon(Icons.cancel_outlined, color: AppColors.danger),
                            title: Text(tr('إلغاء الطلب', 'Cancel order')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // سيارات الطلب: الدفع والإشعار لكل سيارة
              for (final car in order.cars)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        car.vehicleType == VehicleType.saloon
                            ? Icons.directions_car_filled
                            : Icons.local_shipping,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          car.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      _MiniStatus(
                        ok: car.isPaid,
                        okText: tr('مدفوع', 'Paid'),
                        noText: tr('غير مدفوع', 'Unpaid'),
                      ),
                      const SizedBox(width: 6),
                      _MiniStatus(
                        ok: car.isNotified,
                        okText: '🔔✅',
                        noText: tr('لم يُشعر', 'Not notified'),
                      ),
                    ],
                  ),
                ),
              if (order.createdByName.isNotEmpty) ...[
                const SizedBox(height: 4),
                IconText(
                  icon: Icons.person_outline,
                  text: tr('فتحه: ${order.createdByName}', 'Opened by: ${order.createdByName}'),
                ),
              ],
              if (state == OrderPaymentState.partial) ...[
                const SizedBox(height: 8),
                _StateBanner(
                  color: AppColors.warning,
                  icon: Icons.timelapse,
                  text: tr(
                    'مدفوع جزئياً — مدفوع ${Formatters.money(order.paidAmount)} • المتبقي ${Formatters.money(order.remainingAmount)}',
                    'Partially paid — paid ${Formatters.money(order.paidAmount)} • remaining ${Formatters.money(order.remainingAmount)}',
                  ),
                ),
              ] else if (state == OrderPaymentState.paid) ...[
                const SizedBox(height: 8),
                _StateBanner(
                  color: AppColors.emerald,
                  icon: Icons.verified_outlined,
                  text: order.allNotified
                      ? tr('مدفوع بالكامل — جاهز للإغلاق', 'Fully paid — ready to close')
                      : tr(
                          'مدفوع بالكامل - بانتظار تسليم السيارات',
                          'Fully paid - awaiting car handover',
                        ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: LtrText(
                      state == OrderPaymentState.paid
                          ? Formatters.money(order.totals.total)
                          : Formatters.money(order.remainingAmount),
                      style: TextStyle(
                        color: AppColors.gold,
                        fontWeight: FontWeight.w800,
                        fontSize: 19,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    key: ValueKey('ready_${order.id}'),
                    tooltip: tr('إشعار جاهزية السيارة', 'Notify: car is ready'),
                    onPressed: onReady,
                    icon: Icon(
                      order.allNotified
                          ? Icons.notifications_active
                          : Icons.notifications_active_outlined,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (state == OrderPaymentState.paid)
                    FilledButton.icon(
                      key: ValueKey('close_${order.id}'),
                      onPressed: onClose,
                      style: FilledButton.styleFrom(backgroundColor: AppColors.emerald),
                      icon: const Icon(Icons.task_alt, size: 20),
                      label: Text(tr('إغلاق وتسليم ✔️', 'Close ✔️')),
                    )
                  else
                    FilledButton.icon(
                      onPressed: onPay,
                      icon: const Icon(Icons.payments_outlined, size: 20),
                      label: Text(tr('دفع', 'Pay')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStatus extends StatelessWidget {
  const _MiniStatus({required this.ok, required this.okText, required this.noText});

  final bool ok;
  final String okText;
  final String noText;

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.emerald : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        ok ? okText : noText,
        style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _StateBanner extends StatelessWidget {
  const _StateBanner({required this.color, required this.icon, required this.text});

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// نافذة اختيار السيارات الجاهزة لإرسال إشعار الجاهزية (مع تذكير بما أُرسل سابقاً).
class _NotifyCarsDialog extends StatefulWidget {
  const _NotifyCarsDialog({required this.order});

  final OrderModel order;

  @override
  State<_NotifyCarsDialog> createState() => _NotifyCarsDialogState();
}

class _NotifyCarsDialogState extends State<_NotifyCarsDialog> {
  late final Set<String> _selected = {
    for (final car in widget.order.cars)
      if (!car.isNotified) car.id,
  };

  @override
  Widget build(BuildContext context) {
    final cars = widget.order.cars;
    final all = cars.every((c) => _selected.contains(c.id));
    return AlertDialog(
      icon: Icon(Icons.notifications_active, color: AppColors.gold, size: 36),
      title: Text(tr('إشعار جاهزية السيارات', 'Notify ready cars')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CheckboxListTile(
                value: all,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  tr('تحديد الكل', 'Select all'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onChanged: (_) => setState(() {
                  all ? _selected.clear() : _selected.addAll(cars.map((c) => c.id));
                }),
              ),
              const Divider(height: 8),
              for (final car in cars)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckboxListTile(
                      value: _selected.contains(car.id),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        car.carDisplay,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(car.vehicleType.label),
                      onChanged: (value) => setState(
                        () => value == true ? _selected.add(car.id) : _selected.remove(car.id),
                      ),
                    ),
                    if (car.isNotified)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.emerald.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          tr(
                            'تم إرسال الإشعار للزبون مسبقاً ✅ (الساعة ${_OpenOrdersTabState._time(car.notifiedAt)})',
                            'Customer already notified ✅ (at ${_OpenOrdersTabState._time(car.notifiedAt)})',
                          ),
                          style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton.icon(
          onPressed: _selected.isEmpty ? null : () => Navigator.of(context).pop(_selected),
          icon: const Icon(Icons.send),
          label: Text(tr('إرسال إشعار واتساب', 'Send WhatsApp notice')),
        ),
      ],
    );
  }
}
