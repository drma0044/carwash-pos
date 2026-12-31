import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/app_enums.dart';
import '../../models/invoice_model.dart';
import '../../models/user_model.dart';
import '../../services/csv_exporter.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/invoice_actions.dart';
import '../../widgets/invoice_card.dart';

enum ReportPeriod {
  today('اليوم', 'Today'),
  yesterday('أمس', 'Yesterday'),
  last7Days('آخر 7 أيام', 'Last 7 days'),
  thisMonth('هذا الشهر', 'This month'),
  lastMonth('الشهر الماضي', 'Last month'),
  custom('فترة مخصصة', 'Custom range');

  const ReportPeriod(this.labelAr, this.labelEn);

  final String labelAr;
  final String labelEn;

  String get label => tr(labelAr, labelEn);
}

const String _all = 'all';

/// القسم 3: التقارير وسجل الفواتير — فلترة حسب الفترة والفرع وطريقة الدفع والموظف.
class ReportsTab extends StatefulWidget {
  const ReportsTab({super.key, required this.currentUser});

  /// الأدمن الحالي (صلاحية حذف الفواتير).
  final UserModel currentUser;

  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  ReportPeriod _period = ReportPeriod.today;
  DateTimeRange? _customRange;
  String _branchId = _all;
  String _payment = _all;
  String _employeeId = _all;

  List<InvoiceModel> _invoices = const [];
  bool _loading = false;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// الفترة كنطاق [start, end)
  DateTimeRange _range() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(int offset) => DateTime(today.year, today.month, today.day + offset);
    switch (_period) {
      case ReportPeriod.today:
        return DateTimeRange(start: today, end: day(1));
      case ReportPeriod.yesterday:
        return DateTimeRange(start: day(-1), end: today);
      case ReportPeriod.last7Days:
        return DateTimeRange(start: day(-6), end: day(1));
      case ReportPeriod.thisMonth:
        return DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: DateTime(now.year, now.month + 1, 1),
        );
      case ReportPeriod.lastMonth:
        return DateTimeRange(
          start: DateTime(now.year, now.month - 1, 1),
          end: DateTime(now.year, now.month, 1),
        );
      case ReportPeriod.custom:
        final range = _customRange ?? DateTimeRange(start: today, end: today);
        final start = DateTime(range.start.year, range.start.month, range.start.day);
        final end = DateTime(range.end.year, range.end.month, range.end.day + 1);
        return DateTimeRange(start: start, end: end);
    }
  }

  String _rangeLabel() {
    final range = _range();
    final lastDay = range.end.subtract(const Duration(days: 1));
    final start = Formatters.date(range.start);
    final end = Formatters.date(lastDay);
    return start == end ? start : '$start ← $end';
  }

  Future<void> _load({bool refresh = false}) async {
    final requestId = ++_requestId;
    setState(() {
      _loading = !refresh;
      _error = null;
    });
    final range = _range();
    final branches = _branchId == _all ? Branch.values.map((b) => b.id).toList() : [_branchId];
    try {
      final invoices = await FirestoreService.instance.fetchInvoices(
        branchIds: branches,
        from: range.start,
        to: range.end,
        refresh: refresh,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _invoices = invoices;
        _loading = false;
        if (_employeeId != _all && !_invoices.any((i) => i.employeeId == _employeeId)) {
          _employeeId = _all;
        }
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      // السحب الفاشل يُبقي الفواتير المعروضة ويُظهر رسالة
      if (refresh) rethrow;
      setState(() {
        _loading = false;
        _error = describeError(e);
      });
    }
  }

  Future<void> _selectPeriod(ReportPeriod period) async {
    if (period == ReportPeriod.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2023),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDateRange: _customRange,
        helpText: tr('اختر الفترة', 'Select range'),
        saveText: tr('تطبيق', 'Apply'),
      );
      if (picked == null) return;
      _customRange = picked;
    }
    setState(() => _period = period);
    await _load();
  }

  List<InvoiceModel> get _filtered => _invoices
      .where((i) => _payment == _all || i.paymentMethod.value == _payment)
      .where((i) => _employeeId == _all || i.employeeId == _employeeId)
      .toList();

  Map<String, String> get _employeeOptions {
    final options = <String, String>{};
    for (final invoice in _invoices) {
      options.putIfAbsent(invoice.employeeId, () => invoice.employeeDisplayName);
    }
    return options;
  }

  Future<void> _exportCsv(List<InvoiceModel> invoices) async {
    if (invoices.isEmpty) {
      showAppSnack(
        context,
        tr('لا توجد فواتير لتصديرها', 'No invoices to export'),
        type: SnackType.error,
      );
      return;
    }
    // ترتيب الأعمدة المعتمد لملف الطلبات (عناوين عربية ثابتة لملف الإكسل)
    final rows = <List<Object?>>[
      [
        'رقم الفاتورة',
        'رقم الطلب',
        'الفرع',
        'رقم السيارة',
        'رقم التلفون',
        'نوع السيارة',
        'الخدمات (لكل سيارة)',
        'المبلغ R.O',
        'حالة الدفع',
        'طريقة الدفع',
        'فتح الطلب بواسطة',
        'تم الدفع بواسطة',
        'التاريخ والوقت',
      ],
      for (final i in invoices)
        [
          i.invoiceNumber,
          i.orderNumber == null ? '' : '#${i.orderNumber.toString().padLeft(4, '0')}',
          '${Branch.arabicName(i.branchId)} - ${BusinessInfo.activityArFor(i.branchId)}',
          i.carDisplay,
          i.customerPhone,
          i.cars.isEmpty
              ? i.vehicleType.labelAr
              : i.cars.map((c) => c.vehicleType.shortAr).join(' + '),
          _carsDetail(i),
          i.totalAmount.toStringAsFixed(3),
          'مدفوع',
          i.paymentMethod.labelAr,
          i.openedByName,
          i.paidByName,
          '${Formatters.date(i.createdAt)} ${Formatters.time12(i.createdAt)} ${Formatters.amPmAr(i.createdAt)}',
        ],
    ];
    final stamp = Formatters.date(DateTime.now()).replaceAll('/', '-');
    try {
      await CsvExporter.share(
        fileName: 'carwash_report_$stamp.csv',
        rows: rows,
        subject: tr('تقرير مبيعات ${BusinessInfo.nameAr}', '${BusinessInfo.nameEn} sales report'),
      );
    } catch (e) {
      if (mounted) {
        showAppSnack(context, tr('تعذر التصدير: $e', 'Export failed: $e'), type: SnackType.error);
      }
    }
  }

  /// تفاصيل كل سيارة في الفاتورة. مثال: 12345 أ (صالون): غسيل خارجي ×2، تلميع = 3.000
  static String _carsDetail(InvoiceModel invoice) {
    if (invoice.cars.isEmpty) return invoice.servicesSummaryAr;
    return invoice.cars
        .map(
          (car) =>
              '${car.carDisplay} (${car.vehicleType.shortAr}): '
              '${car.services.map((s) => s.quantity > 1 ? '${s.name} ×${s.quantity}' : s.name).join('، ')}'
              ' = ${car.subtotal.toStringAsFixed(3)}',
        )
        .join(' | ');
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return PullToRefresh(
      onRefresh: () => _load(refresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: MaxWidth(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _filtersCard(),
                    const SizedBox(height: 14),
                    if (_loading)
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: LoadingView(
                          message: tr('جاري تحميل الفواتير...', 'Loading invoices...'),
                        ),
                      )
                    else if (_error != null)
                      ErrorState(message: _error!, onRetry: _load)
                    else ...[
                      _summary(filtered),
                      const SizedBox(height: 16),
                      SectionHeader(
                        title: tr('الفواتير (${filtered.length})', 'Invoices (${filtered.length})'),
                        icon: Icons.receipt_long,
                        trailing: TextButton.icon(
                          onPressed: () => _exportCsv(filtered),
                          icon: const Icon(Icons.file_download_outlined),
                          label: Text(tr('تصدير CSV', 'Export CSV')),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (!_loading && _error == null)
            if (filtered.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.receipt_long_outlined,
                  message: tr(
                    'لا توجد فواتير مطابقة للفلاتر المحددة.',
                    'No invoices match the selected filters.',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final invoice = filtered[index];
                    return MaxWidth(
                      child: InvoiceCard(
                        invoice: invoice,
                        showDate: true,
                        showBranch: _branchId == _all,
                        onTap: () => showInvoiceDetailsSheet(
                          context,
                          invoice,
                          deleteAs: widget.currentUser,
                          onDeleted: _load,
                        ),
                      ),
                    );
                  },
                ),
              ),
        ],
      ),
    );
  }

  Widget _filtersCard() {
    final employees = _employeeOptions;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: tr('الفلاتر', 'Filters'), icon: Icons.filter_alt_outlined),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final period in ReportPeriod.values)
                ChoiceChip(
                  label: Text(period.label),
                  selected: _period == period,
                  onSelected: (_) => _selectPeriod(period),
                  labelStyle: TextStyle(
                    color: _period == period ? AppColors.onAccent : AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.date_range, size: 18, color: AppColors.gold),
              const SizedBox(width: 6),
              Expanded(
                child: LtrText(
                  _rangeLabel(),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(tr('الفرع', 'Branch'), style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _all, label: Text(tr('الكل', 'All'))),
              for (final branch in Branch.values)
                ButtonSegment(value: branch.id, label: Text(branch.name)),
            ],
            selected: {_branchId},
            onSelectionChanged: (selection) {
              setState(() => _branchId = selection.first);
              _load();
            },
          ),
          const SizedBox(height: 12),
          Text(
            tr('طريقة الدفع', 'Payment method'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _all, label: Text(tr('الكل', 'All'))),
              for (final method in PaymentMethod.values)
                ButtonSegment(value: method.value, label: Text(method.label)),
            ],
            selected: {_payment},
            onSelectionChanged: (selection) => setState(() => _payment = selection.first),
          ),
          const SizedBox(height: 12),
          Text(tr('الموظف', 'Employee'), style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: employees.containsKey(_employeeId) ? _employeeId : _all,
                dropdownColor: AppColors.surfaceHigh,
                items: [
                  DropdownMenuItem(value: _all, child: Text(tr('جميع الموظفين', 'All employees'))),
                  for (final entry in employees.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (value) => setState(() => _employeeId = value ?? _all),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary(List<InvoiceModel> invoices) {
    double sum(Iterable<InvoiceModel> list) => list.fold<double>(0, (s, i) => s + i.totalAmount);

    final total = sum(invoices);
    final cash = sum(invoices.where((i) => i.paymentMethod == PaymentMethod.cash));
    final visa = sum(invoices.where((i) => i.paymentMethod == PaymentMethod.visa));

    final byEmployee = <String, (String, int, double)>{};
    for (final i in invoices) {
      final current = byEmployee[i.employeeId] ?? (i.employeeDisplayName, 0, 0.0);
      byEmployee[i.employeeId] = (current.$1, current.$2 + 1, current.$3 + i.totalAmount);
    }
    final employeeRows = byEmployee.values.toList()..sort((a, b) => b.$3.compareTo(a.$3));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          children: [
            StatCard(
              label: tr('إجمالي الدخل', 'Total income'),
              value: Formatters.money(total),
              icon: Icons.savings,
            ),
            StatCard(
              label: tr('عدد الفواتير', 'Invoices'),
              value: '${invoices.length}',
              icon: Icons.receipt_long,
              color: AppColors.info,
            ),
            StatCard(
              label: tr('كاش', 'Cash'),
              value: Formatters.money(cash),
              icon: Icons.payments,
              color: AppColors.emerald,
            ),
            StatCard(
              label: tr('فيزا', 'Visa'),
              value: Formatters.money(visa),
              icon: Icons.credit_card,
              color: AppColors.info,
            ),
          ],
        ),
        if (_branchId == _all && invoices.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(title: tr('حسب الفرع', 'By branch'), icon: Icons.storefront),
                for (final branch in Branch.values)
                  _BreakdownRow(
                    title: branch.name,
                    count: invoices.where((i) => i.branchId == branch.id).length,
                    total: sum(invoices.where((i) => i.branchId == branch.id)),
                  ),
              ],
            ),
          ),
        ],
        if (employeeRows.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(title: tr('حسب الموظف', 'By employee'), icon: Icons.badge_outlined),
                for (final row in employeeRows)
                  _BreakdownRow(title: row.$1, count: row.$2, total: row.$3),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.title, required this.count, required this.total});

  final String title;
  final int count;
  final double total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Text(
            tr('$count فاتورة', '$count invoices'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 120,
            child: LtrText(
              Formatters.money(total),
              textAlign: TextAlign.right,
              style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
