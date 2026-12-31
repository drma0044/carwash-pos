import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/app_enums.dart';
import '../../models/invoice_model.dart';
import '../../models/order_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/invoice_actions.dart';
import '../../widgets/invoice_card.dart';
import 'order_form_screen.dart';

/// تبويب (الطلبات المكتملة): الطلبات التي أُغلقت وسُلّمت اليوم.
/// الموظف يرى فقط الطلبات التي استلم هو دفعتها، والمدير يرى الكل مع فلتر (تم الدفع بواسطة).
class CompletedOrdersTab extends StatefulWidget {
  const CompletedOrdersTab({super.key, required this.branchId, this.employeeId});

  final String branchId;

  /// null = المدير (كل الطلبات).
  final String? employeeId;

  @override
  State<CompletedOrdersTab> createState() => _CompletedOrdersTabState();
}

class _CompletedOrdersTabState extends State<CompletedOrdersTab>
    with AutomaticKeepAliveClientMixin {
  late Stream<List<OrderModel>> _stream;
  Timer? _midnightTimer;

  /// فلتر المدير: الموظف الذي استلم الدفع (null = الكل).
  String? _paidByFilter;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _subscribe();
    _scheduleMidnightRefresh();
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    super.dispose();
  }

  void _subscribe() {
    _stream = FirestoreService.instance.streamCompletedOrdersToday(widget.branchId);
  }

  void _scheduleMidnightRefresh() {
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(nextMidnight.difference(now) + const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(_subscribe);
      _scheduleMidnightRefresh();
    });
  }

  bool _paidBy(OrderModel order, String id) => order.cars.any((c) => c.paidById == id);

  Future<void> _openInvoices(OrderModel order) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _OrderInvoicesSheet(order: order),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return StreamBuilder<List<OrderModel>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ErrorState(
            message: describeError(snapshot.error!),
            onRetry: () => setState(_subscribe),
          );
        }
        if (!snapshot.hasData) {
          return LoadingView(message: tr('جاري تحميل الطلبات...', 'Loading orders...'));
        }

        final all = snapshot.data!;
        final mine = widget.employeeId == null
            ? all
            : all.where((o) => _paidBy(o, widget.employeeId!)).toList();
        // قائمة موظفي الدفع (لفلتر المدير)
        final cashiers = <String, String>{
          for (final order in all)
            for (final car in order.cars)
              if (car.isPaid && car.paidById.isNotEmpty) car.paidById: car.paidByName,
        };
        final orders = _paidByFilter == null
            ? mine
            : mine.where((o) => _paidBy(o, _paidByFilter!)).toList();

        double sumBy(PaymentMethod? method) => orders.fold<double>(
          0,
          (sum, order) =>
              sum +
              order.cars
                  .where((c) => c.isPaid && (method == null || c.paymentMethod == method))
                  .fold<double>(0, (s, c) => s + c.paidAmount),
        );

        return PullToRefresh(
          onRefresh: () => FirestoreService.instance.refreshCompletedOrders(widget.branchId),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHeader(
                          title: widget.employeeId == null
                              ? tr('الطلبات المكتملة اليوم', 'Completed today')
                              : tr('طلباتي المكتملة اليوم', 'My completed orders today'),
                          icon: Icons.task_alt,
                          trailing: LtrText(
                            Formatters.date(DateTime.now()),
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                        if (widget.employeeId == null && cashiers.length > 1) ...[
                          DropdownButtonFormField<String?>(
                            initialValue: _paidByFilter,
                            decoration: InputDecoration(
                              labelText: tr('تم الدفع بواسطة', 'Paid by'),
                              prefixIcon: const Icon(Icons.filter_alt_outlined),
                              isDense: true,
                            ),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(tr('جميع الموظفين', 'All employees')),
                              ),
                              for (final entry in cashiers.entries)
                                DropdownMenuItem<String?>(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: (value) => setState(() => _paidByFilter = value),
                          ),
                          const SizedBox(height: 12),
                        ],
                        StatGrid(
                          children: [
                            StatCard(
                              label: tr('عدد الطلبات', 'Orders'),
                              value: '${orders.length}',
                              icon: Icons.receipt_long,
                              color: AppColors.info,
                            ),
                            StatCard(
                              label: tr('الإجمالي', 'Total'),
                              value: Formatters.money(sumBy(null)),
                              icon: Icons.account_balance_wallet,
                            ),
                            StatCard(
                              label: tr('كاش', 'Cash'),
                              value: Formatters.money(sumBy(PaymentMethod.cash)),
                              icon: Icons.payments,
                              color: AppColors.emerald,
                            ),
                            StatCard(
                              label: tr('فيزا', 'Visa'),
                              value: Formatters.money(sumBy(PaymentMethod.visa)),
                              icon: Icons.credit_card,
                              color: AppColors.info,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (orders.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.task_alt,
                    message: tr(
                      'لا توجد طلبات مكتملة اليوم بعد. يُغلق الطلب من (الطلبات النشطة) بعد الدفع والتسليم.',
                      'No completed orders today yet. Orders are closed from "Active orders" after payment and handover.',
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  sliver: SliverList.separated(
                    itemCount: orders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => MaxWidth(
                      child: _CompletedOrderCard(
                        order: orders[index],
                        onTap: () => _openInvoices(orders[index]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CompletedOrderCard extends StatelessWidget {
  const _CompletedOrderCard({required this.order, required this.onTap});

  final OrderModel order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final closed = order.closedAt;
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.emeraldDeep,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: LtrText(
                      order.displayNumber,
                      style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: LtrText(
                      PhoneUtils.display(order.customerPhone),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (closed != null)
                    LtrText(
                      Formatters.time(closed),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (final car in order.cars)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        vehicleIconFor(car.vehicleType),
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(car.label)),
                      if (car.paymentMethod != null) PaymentPill(car.paymentMethod!),
                      const SizedBox(width: 8),
                      LtrText(
                        Formatters.money(car.paidAmount),
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  IconText(
                    icon: Icons.person_outline,
                    text: tr('فتحه: ${order.createdByName}', 'Opened: ${order.createdByName}'),
                  ),
                  IconText(
                    icon: Icons.point_of_sale,
                    text: tr('الدفع: ${order.paidByNames}', 'Paid by: ${order.paidByNames}'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    tr(
                      '${order.invoiceIds.length} فاتورة',
                      '${order.invoiceIds.length} invoice(s)',
                    ),
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                  const Spacer(),
                  LtrText(
                    Formatters.money(order.paidAmount),
                    style: TextStyle(
                      color: AppColors.gold,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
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

/// فواتير الطلب (فاتورة لكل دفعة) — الضغط على الفاتورة يفتح تفاصيلها وإعادة الإرسال.
class _OrderInvoicesSheet extends StatelessWidget {
  const _OrderInvoicesSheet({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      minChildSize: 0.3,
      builder: (context, controller) => FutureBuilder<List<InvoiceModel>>(
        future: FirestoreService.instance.fetchInvoicesByIds(order.branchId, order.invoiceIds),
        builder: (context, snapshot) {
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              SectionHeader(
                title: tr(
                  'فواتير الطلب ${order.displayNumber}',
                  'Invoices of order ${order.displayNumber}',
                ),
                icon: Icons.receipt_long,
              ),
              if (snapshot.hasError)
                ErrorState(message: describeError(snapshot.error!))
              else if (!snapshot.hasData)
                const Padding(padding: EdgeInsets.all(24), child: LoadingView())
              else if (snapshot.data!.isEmpty)
                EmptyState(
                  icon: Icons.receipt_long_outlined,
                  message: tr('لا توجد فواتير لهذا الطلب', 'No invoices for this order'),
                )
              else
                for (final invoice in snapshot.data!) ...[
                  InvoiceCard(
                    invoice: invoice,
                    onTap: () => showInvoiceDetailsSheet(context, invoice),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          );
        },
      ),
    );
  }
}
