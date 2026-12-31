import 'package:flutter/material.dart';
import '../../core/app_settings.dart';
import 'package:flutter/services.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/app_enums.dart';
import '../../models/customer_model.dart';
import '../../services/csv_exporter.dart';
import '../../services/whatsapp_sender.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import 'campaign_dialogs.dart';

/// القسم 4: العملاء — قائمة عملاء الفرع (رقم السيارة + الهاتف + الزيارات) مع التحديد
/// الفردي والجماعي، ومحادثة واتساب لكل عميل، والخدمات الإعلانية، والإضافة لمجتمع واتساب.
class CustomersMarketingTab extends StatefulWidget {
  const CustomersMarketingTab({super.key});

  @override
  State<CustomersMarketingTab> createState() => _CustomersMarketingTabState();
}

class _CustomersMarketingTabState extends State<CustomersMarketingTab> {
  Branch _branch = Branch.values.first;
  late Stream<List<CustomerModel>> _stream;
  final _searchController = TextEditingController();
  String _query = '';

  /// وضع التحديد (يُفعّل من القائمة ⋮ ← تحديد) وأرقام العملاء المحددين.
  bool _selecting = false;

  /// العملية المختارة من ⋮ وتنتظر التحديد ثم الضغط على الزر الأخضر.
  _CustomerAction? _pending;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _stream = FirestoreService.instance.streamCustomers(_branch.id);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _setBranch(String branchId) {
    final branch = Branch.tryParse(branchId);
    if (branch == null || branch == _branch) return;
    setState(() {
      _branch = branch;
      _selected.clear();
      _selecting = false;
      _pending = null;
      _stream = FirestoreService.instance.streamCustomers(branch.id);
    });
  }

  List<CustomerModel> _applySearch(List<CustomerModel> customers) {
    final query = Formatters.normalizeDigits(_query.trim()).toLowerCase();
    if (query.isEmpty) return customers;
    // بحث برقم الهاتف أو بأي رقم سيارة يملكها العميل
    return customers.where((customer) => customer.matches(query)).toList();
  }

  Future<void> _copyNumbers(List<CustomerModel> customers) async {
    if (customers.isEmpty) {
      showAppSnack(
        context,
        tr('لا يوجد عملاء في ${_branch.name}', 'No customers in ${_branch.name}'),
        type: SnackType.error,
      );
      return;
    }
    final text = customers.map((c) => PhoneUtils.international(c.phone)).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      showAppSnack(
        context,
        tr(
          'تم نسخ ${customers.length} رقم من ${_branch.name}',
          'Copied ${customers.length} numbers from ${_branch.name}',
        ),
        type: SnackType.success,
      );
    }
  }

  Future<void> _exportCsv(List<CustomerModel> customers) async {
    if (customers.isEmpty) {
      showAppSnack(
        context,
        tr('لا يوجد عملاء لتصديرهم', 'No customers to export'),
        type: SnackType.error,
      );
      return;
    }
    final rows = <List<Object?>>[
      [
        'السيارات',
        'رقم التلفون',
        'نوع السيارة',
        'عدد الزيارات',
        'إجمالي الإنفاق R.O',
        'آخر زيارة',
        'تاريخ التسجيل',
        'الفرع',
      ],
      for (final c in customers)
        [
          c.cars.map((car) => '${car.carDisplay} (${car.vehicleType.shortAr})').join(' | '),
          c.phone,
          c.lastVehicleType?.labelAr ?? '',
          c.visits,
          c.totalSpent.toStringAsFixed(3),
          c.lastVisit == null ? '' : Formatters.date(c.lastVisit!),
          c.createdAt == null ? '' : Formatters.date(c.createdAt!),
          '${_branch.nameAr} - ${_branch.activityAr}',
        ],
    ];
    try {
      await CsvExporter.share(
        fileName: 'customers_${_branch.id}.csv',
        rows: rows,
        subject: tr(
          'عملاء ${_branch.name} - ${BusinessInfo.name}',
          '${_branch.name} customers - ${BusinessInfo.name}',
        ),
      );
    } catch (e) {
      if (mounted) {
        showAppSnack(context, tr('تعذر التصدير: $e', 'Export failed: $e'), type: SnackType.error);
      }
    }
  }

  List<CustomerModel> _selectedOf(List<CustomerModel> customers) =>
      customers.where((c) => _selected.contains(c.phone)).toList();

  PopupMenuItem<_CustomerAction> _menuItem(_CustomerAction value, IconData icon, String label) {
    return PopupMenuItem(
      value: value,
      child: ListTile(
        leading: Icon(icon, color: AppColors.emerald),
        title: Text(label),
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  /// أي خيار من ⋮ يبدأ وضع التحديد أولاً، ثم يُنفذ بالزر الأخضر بعد التحديد.
  void _onAction(_CustomerAction action) {
    setState(() {
      if (action == _CustomerAction.cancel) {
        _exitSelection();
      } else {
        _pending = action;
        _selecting = true;
      }
    });
  }

  void _exitSelection() {
    _pending = null;
    _selecting = false;
    _selected.clear();
  }

  String _actionLabel(_CustomerAction action) => switch (action) {
    _CustomerAction.promotions => tr('الخدمات الإعلانية', 'Promotions'),
    _CustomerAction.community => tr('إضافة للمجتمع', 'Add to Community'),
    _CustomerAction.copy => tr('نسخ الأرقام', 'Copy numbers'),
    _CustomerAction.export => tr('تصدير Excel', 'Export Excel'),
    _CustomerAction.cancel => tr('إلغاء', 'Cancel'),
  };

  IconData _actionIcon(_CustomerAction action) => switch (action) {
    _CustomerAction.promotions => Icons.campaign_outlined,
    _CustomerAction.community => Icons.groups_2_outlined,
    _CustomerAction.copy => Icons.copy_all,
    _CustomerAction.export => Icons.file_download_outlined,
    _CustomerAction.cancel => Icons.close,
  };

  /// الزر الأخضر: تنفيذ العملية على العملاء المحددين ثم الخروج من وضع التحديد.
  Future<void> _runPending(List<CustomerModel> customers) async {
    final action = _pending;
    final selected = _selectedOf(customers);
    if (action == null || !_requireSelection(selected)) return;
    switch (action) {
      case _CustomerAction.promotions:
        await _promotions(customers);
      case _CustomerAction.community:
        await _community(customers);
      case _CustomerAction.copy:
        await _copyNumbers(selected);
      case _CustomerAction.export:
        await _exportCsv(selected);
      case _CustomerAction.cancel:
        break;
    }
    if (mounted) setState(_exitSelection);
  }

  bool _requireSelection(List<CustomerModel> selected) {
    if (selected.isNotEmpty) return true;
    // تفعيل وضع التحديد ليختار المدير العملاء أولاً
    setState(() => _selecting = true);
    showAppSnack(
      context,
      tr('حدد عميلاً واحداً على الأقل من القائمة', 'Select at least one customer from the list'),
      type: SnackType.error,
    );
    return false;
  }

  /// فتح محادثة العميل مباشرة في واتساب المختار.
  Future<void> _openChat(CustomerModel customer) async {
    final result = await WhatsAppSender.instance.openChat(phone: customer.phone, text: '');
    if (!result.success && mounted) {
      showAppSnack(context, result.error ?? '', type: SnackType.error);
    }
  }

  /// (الخدمات الإعلانية): صورة اختيارية + نص ← إرسال للمحددين واحداً تلو الآخر.
  Future<void> _promotions(List<CustomerModel> customers) async {
    final selected = _selectedOf(customers);
    if (!_requireSelection(selected)) return;
    final content = await showPromoComposer(context, recipients: selected.length);
    if (content == null || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CampaignProgressDialog(
        title: tr('الخدمات الإعلانية — ${_branch.name}', 'Promotions — ${_branch.name}'),
        content: content,
        recipients: [for (final c in selected) (phone: c.phone, carNumber: c.carNumber)],
      ),
    );
  }

  /// (تهيئة وإضافة المحددين للمجتمع): حفظ الأرقام في جهات الاتصال ثم فتح واتساب،
  /// أو إرسال رابط المجتمع للمحددين.
  Future<void> _community(List<CustomerModel> customers) async {
    final selected = _selectedOf(customers);
    if (!_requireSelection(selected)) return;
    final choice = await showCommunityDialog(context, recipients: selected.length);
    if (choice == null || !mounted) return;

    if (choice.save) {
      try {
        final saved = await WhatsAppSender.instance.saveContacts([
          for (final c in selected)
            (
              phone: c.phone,
              name: '$communityContactPrefix - ${c.carNumber.isEmpty ? c.phone : c.carNumber}',
            ),
        ]);
        if (!mounted) return;
        await showMessageDialog(
          context,
          title: tr('تم حفظ الأرقام', 'Numbers saved'),
          message: tr(
            'حُفظ $saved رقم جديد (والباقي محفوظ مسبقاً).\n\n'
                'في واتساب: المجتمع ← إضافة أعضاء ← ابحث عن "$communityContactPrefix" وحدّدهم دفعة واحدة.',
            '$saved new numbers saved (the rest were already saved).\n\n'
                'In WhatsApp: Community → Add members → search "$communityContactPrefix" and select them all.',
          ),
          icon: Icons.groups_2_outlined,
          color: AppColors.emerald,
        );
        final result = await WhatsAppSender.instance.openWhatsApp();
        if (!result.success && mounted) {
          showAppSnack(context, result.error ?? '', type: SnackType.error);
        }
      } catch (e) {
        if (mounted) {
          showAppSnack(
            context,
            tr(
              'تعذر حفظ الأرقام — اسمح بالوصول لجهات الاتصال من إعدادات الهاتف',
              'Could not save numbers — allow Contacts access in the phone settings',
            ),
            type: SnackType.error,
          );
        }
      }
      return;
    }

    final link = choice.link;
    if (link == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CampaignProgressDialog(
        title: tr('إرسال رابط المجتمع', 'Sending Community link'),
        content: PromoContent(
          text: tr(
            'انضم إلى مجتمع ${BusinessInfo.nameEn} - ${_branch.activity} لتصلك أحدث العروض 🚗✨\n$link',
            'Join the ${BusinessInfo.nameEn} community for our latest offers 🚗✨\n$link',
          ),
        ),
        recipients: [for (final c in selected) (phone: c.phone, carNumber: c.carNumber)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CustomerModel>>(
      stream: _stream,
      builder: (context, snapshot) {
        final customers = snapshot.data ?? const <CustomerModel>[];
        final visible = _applySearch(customers);
        final totalVisits = customers.fold<int>(0, (sum, c) => sum + c.visits);

        final scroll = PullToRefresh(
          onRefresh: () => FirestoreService.instance.refreshCustomers(_branch.id),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final branch in Branch.values)
                              ButtonSegment(
                                value: branch.id,
                                icon: const Icon(Icons.storefront),
                                label: Text(branch.name),
                              ),
                          ],
                          selected: {_branch.id},
                          onSelectionChanged: (selection) => _setBranch(selection.first),
                        ),
                        const SizedBox(height: 14),
                        StatGrid(
                          children: [
                            StatCard(
                              label: tr(
                                'عملاء ${_branch.shortName}',
                                '${_branch.shortName} customers',
                              ),
                              value: '${customers.length}',
                              icon: Icons.groups,
                              color: AppColors.info,
                            ),
                            StatCard(
                              label: tr('إجمالي الزيارات', 'Total visits'),
                              value: '$totalVisits',
                              icon: Icons.local_car_wash,
                              color: AppColors.emerald,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: (value) => setState(() => _query = value),
                                decoration: InputDecoration(
                                  hintText: tr(
                                    'بحث برقم الهاتف أو أي رقم سيارة',
                                    'Search by phone or any car number',
                                  ),
                                  prefixIcon: const Icon(Icons.search),
                                  suffixIcon: _query.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(Icons.clear),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() => _query = '');
                                          },
                                        ),
                                ),
                              ),
                            ),
                            // مربع (تحديد الكل / إلغاء الكل) يظهر بجانب النقاط الثلاث في وضع التحديد
                            if (_selecting)
                              Checkbox(
                                key: const ValueKey('select_all_customers'),
                                tristate: true,
                                value:
                                    visible.isNotEmpty &&
                                        visible.every((c) => _selected.contains(c.phone))
                                    ? true
                                    : visible.any((c) => _selected.contains(c.phone))
                                    ? null
                                    : false,
                                onChanged: (_) => setState(() {
                                  final allSelected =
                                      visible.isNotEmpty &&
                                      visible.every((c) => _selected.contains(c.phone));
                                  for (final c in visible) {
                                    allSelected
                                        ? _selected.remove(c.phone)
                                        : _selected.add(c.phone);
                                  }
                                }),
                              ),
                            PopupMenuButton<_CustomerAction>(
                              key: const ValueKey('customers_menu'),
                              tooltip: tr('خيارات', 'Options'),
                              icon: const Icon(Icons.more_vert),
                              onSelected: _onAction,
                              itemBuilder: (_) => [
                                for (final action in [
                                  _CustomerAction.promotions,
                                  _CustomerAction.community,
                                  _CustomerAction.copy,
                                  _CustomerAction.export,
                                ])
                                  _menuItem(action, _actionIcon(action), _actionLabel(action)),
                                if (_selecting) ...[
                                  const PopupMenuDivider(),
                                  _menuItem(
                                    _CustomerAction.cancel,
                                    Icons.close,
                                    tr('إلغاء التحديد', 'Cancel selection'),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        if (_selecting) ...[
                          const SizedBox(height: 6),
                          Text(
                            tr(
                              'محدد: ${_selectedOf(customers).length} من ${customers.length}',
                              'Selected: ${_selectedOf(customers).length} of ${customers.length}',
                            ),
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (snapshot.hasError)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorState(
                    message: describeError(snapshot.error!),
                    onRetry: () => setState(
                      () => _stream = FirestoreService.instance.streamCustomers(_branch.id),
                    ),
                  ),
                )
              else if (!snapshot.hasData)
                const SliverFillRemaining(hasScrollBody: false, child: LoadingView())
              else if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.person_search,
                    message: customers.isEmpty
                        ? tr(
                            'لا يوجد عملاء مسجلون في ${_branch.name} بعد.',
                            'No customers registered in ${_branch.name} yet.',
                          )
                        : tr('لا توجد نتائج مطابقة للبحث.', 'No matching results.'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  sliver: SliverList.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => MaxWidth(
                      child: _CustomerTile(
                        customer: visible[index],
                        selecting: _selecting,
                        selected: _selected.contains(visible[index].phone),
                        onSelected: (value) => setState(() {
                          value
                              ? _selected.add(visible[index].phone)
                              : _selected.remove(visible[index].phone);
                        }),
                        onWhatsApp: () => _openChat(visible[index]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
        final pending = _pending;
        if (pending == null) return scroll;
        final count = _selectedOf(customers).length;
        return Column(
          children: [
            Expanded(child: scroll),
            // الزر الأخضر لتنفيذ العملية بعد التحديد
            Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceHigh,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: SafeArea(
                top: false,
                child: MaxWidth(
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(_exitSelection),
                        child: Text(
                          tr('إلغاء', 'Cancel'),
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('run_customer_action'),
                          onPressed: count == 0 ? null : () => _runPending(customers),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.emerald,
                            foregroundColor: AppColors.onAccent,
                            minimumSize: const Size.fromHeight(52),
                          ),
                          icon: Icon(_actionIcon(pending)),
                          label: Text(
                            count == 0
                                ? tr(
                                    'حدد العملاء ثم ${_actionLabel(pending)}',
                                    'Select customers, then ${_actionLabel(pending)}',
                                  )
                                : '${_actionLabel(pending)} ($count)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({
    required this.customer,
    required this.selecting,
    required this.selected,
    required this.onSelected,
    required this.onWhatsApp,
  });

  final CustomerModel customer;

  /// وضع التحديد: تظهر مربعات التحديد بجانب العملاء.
  final bool selecting;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final VoidCallback onWhatsApp;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: selecting && selected ? AppColors.emerald.withValues(alpha: 0.08) : null,
      child: InkWell(
        onTap: selecting ? () => onSelected(!selected) : null,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(4, 10, 6, 10),
          child: Row(
            children: [
              if (selecting)
                Checkbox(value: selected, onChanged: (value) => onSelected(value ?? false))
              else
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10, end: 8),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.goldDeep,
                    child: Icon(Icons.directions_car, color: AppColors.gold, size: 20),
                  ),
                ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LtrText(
                      PhoneUtils.display(customer.phone),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    // كل سيارات العميل
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (customer.cars.isEmpty)
                          Text('-', style: TextStyle(color: AppColors.textMuted)),
                        for (final car in customer.cars)
                          Pill(
                            text: '${car.carDisplay} • ${car.vehicleType.shortLabel}',
                            icon: car.vehicleType == VehicleType.saloon
                                ? Icons.directions_car_filled
                                : Icons.local_shipping,
                            color: AppColors.gold,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Pill(
                          text: tr('${customer.visits} زيارة', '${customer.visits} visits'),
                          color: AppColors.emerald,
                        ),
                        if (customer.lastVisit != null)
                          IconText(
                            icon: Icons.event,
                            text: Formatters.date(customer.lastVisit!),
                            ltr: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: tr('محادثة واتساب', 'WhatsApp chat'),
                onPressed: onWhatsApp,
                icon: Icon(Icons.chat, color: AppColors.emerald),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _CustomerAction { promotions, community, copy, export, cancel }
