import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/vip_customer_model.dart';
import '../../services/loyalty_service.dart';
import '../../services/whatsapp_sender.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/loyalty_pass_card.dart';
import 'loyalty_settings_screen.dart';

/// القسم: العملاء المميزين — بطاقات الولاء والنجوم.
class VipCustomersTab extends StatefulWidget {
  const VipCustomersTab({super.key});

  @override
  State<VipCustomersTab> createState() => _VipCustomersTabState();
}

class _VipCustomersTabState extends State<VipCustomersTab> {
  late Stream<List<VipCustomerModel>> _stream = LoyaltyService.instance.streamCustomers();
  String _query = '';
  bool _freeOnly = false;
  String? _branchId;

  void _openCustomer(VipCustomerModel customer) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CustomerSheet(customer: customer),
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<VipCustomerModel>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ErrorState(
            message: describeError(snapshot.error!),
            onRetry: () => setState(() => _stream = LoyaltyService.instance.streamCustomers()),
          );
        }
        if (!snapshot.hasData) return const LoadingView();

        final all = snapshot.data!;
        final ready = all.where((c) => c.hasFreeWash).length;
        final visible = all
            .where(
              (c) =>
                  (!_freeOnly || c.hasFreeWash) &&
                  (_branchId == null || c.branchId == _branchId) &&
                  c.matches(_query),
            )
            .toList();

        return PullToRefresh(
          onRefresh: LoyaltyService.instance.refreshCustomers,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StatGrid(
                          children: [
                            StatCard(
                              label: tr('بطاقات الولاء', 'Loyalty cards'),
                              value: '${all.length}',
                              icon: Icons.workspace_premium_outlined,
                            ),
                            StatCard(
                              label: tr('غسلات مجانية جاهزة', 'Free washes ready'),
                              value: '$ready',
                              icon: Icons.local_car_wash_outlined,
                              color: AppColors.emerald,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                onChanged: (v) =>
                                    setState(() => _query = Formatters.normalizeDigits(v)),
                                decoration: InputDecoration(
                                  hintText: tr('ابحث بالاسم أو الرقم', 'Search by name or phone'),
                                  prefixIcon: const Icon(Icons.search),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton.outlined(
                              key: const ValueKey('loyalty_settings_button'),
                              tooltip: tr('إعدادات الولاء', 'Loyalty settings'),
                              style: IconButton.styleFrom(
                                minimumSize: const Size(54, 54),
                                side: BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const LoyaltySettingsScreen(),
                                ),
                              ),
                              icon: const Icon(Icons.settings_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final branch in Branch.values)
                                FilterChip(
                                  label: Text(branch.name),
                                  selected: _branchId == branch.id,
                                  onSelected: (v) =>
                                      setState(() => _branchId = v ? branch.id : null),
                                ),
                              FilterChip(
                                label: Text(tr('لديهم غسلة مجانية', 'With a free wash')),
                                selected: _freeOnly,
                                onSelected: (v) => setState(() => _freeOnly = v),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.workspace_premium_outlined,
                    message: all.isEmpty
                        ? tr(
                            'لا يوجد عملاء بعد. اطبع باركود الباب من إعدادات الولاء ليسجل العملاء.',
                            'No customers yet. Print the door QR from loyalty settings so customers can join.',
                          )
                        : tr('لا توجد نتائج مطابقة', 'No matching customers'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                  sliver: SliverList.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => MaxWidth(
                      child: _CustomerTile(
                        customer: visible[i],
                        onTap: () => _openCustomer(visible[i]),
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

/// هل أضاف العميل البطاقة إلى محفظة هاتفه؟
class _WalletState extends StatelessWidget {
  const _WalletState({required this.added});

  final bool added;

  @override
  Widget build(BuildContext context) {
    final color = added ? AppColors.emerald : AppColors.warning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(added ? Icons.check_circle : Icons.error_outline, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            added ? tr('في المحفظة', 'In wallet') : tr('لم تُضف بعد', 'Not added yet'),
            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer, required this.onTap});

  final VipCustomerModel customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    LtrText(
                      PhoneUtils.display(customer.phone),
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                    ),
                    Text(
                      Branch.displayName(customer.branchId),
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    _WalletState(added: customer.walletAdded),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StarsRow(
                    stars: customer.stars,
                    size: 20,
                    on: AppColors.logo,
                    off: AppColors.surfaceHighest,
                  ),
                  const SizedBox(height: 4),
                  if (customer.hasFreeWash)
                    Pill(text: tr('غسلة مجانية', 'Free wash'), icon: Icons.local_car_wash)
                  else
                    LtrText(
                      '${customer.stars} / ${VipCustomerModel.goal}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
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

/// تفاصيل العميل: بطاقته، الباركود والرابط، الإرسال بالواتساب، والسجل.
class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet({required this.customer});

  final VipCustomerModel customer;

  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  late final _history = LoyaltyService.instance.streamHistory(widget.customer.id);

  /// تتحدث مباشرة مع كل نجمة والنافذة مفتوحة.
  late VipCustomerModel _customer = widget.customer;
  StreamSubscription<VipCustomerModel?>? _subscription;
  bool _sending = false;
  bool _deleting = false;

  /// الرسالة للعميل بالعربية دائماً مثل بقية رسائل الواتساب.
  Future<void> _send() async {
    setState(() => _sending = true);
    final messenger = context;
    try {
      final url = await LoyaltyService.instance.createRecoveryLink(widget.customer.phone);
      final result = await WhatsAppSender.instance.openChat(
        phone: widget.customer.phone,
        text:
            'أهلاً ${widget.customer.name} 🌟\n'
            'هذا رابط بطاقتك في ${BusinessInfo.nameAr} (${Branch.arabicName(widget.customer.branchId)})، ونجومك محفوظة كما هي:\n$url\n\n'
            'افتحه من هاتفك خلال 24 ساعة. الرابط خاص بك ويعمل مرة واحدة.',
      );
      if (!result.success && messenger.mounted) {
        showAppSnack(messenger, result.error ?? '', type: SnackType.error);
      }
    } catch (e) {
      if (messenger.mounted) showAppSnack(messenger, describeError(e), type: SnackType.error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _subscription = LoyaltyService.instance.streamCustomer(widget.customer.id).listen((customer) {
      if (mounted && customer != null) setState(() => _customer = customer);
    }, onError: (Object e) => debugPrint('VIP customer: $e'));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _delete() async {
    final customer = _customer;
    final branch = Branch.displayName(customer.branchId);
    final confirmed = await confirmDialog(
      context,
      title: tr('حذف البطاقة نهائياً؟', 'Delete this card for good?'),
      message: tr(
        'بطاقة ${customer.name} في $branch ونجومها وسجلها ستُحذف ولا يمكن استرجاعها. '
            'تظهر البطاقة في هاتف العميل كمنتهية.',
        'The $branch card of ${customer.name}, its stars and history will be deleted and cannot be '
            'restored. It shows as expired on the customer\'s phone.',
      ),
      confirmText: tr('حذف نهائي', 'Delete'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await LoyaltyService.instance.deleteCard(customer);
      if (!mounted) return;
      showAppSnack(context, tr('تم حذف البطاقة', 'Card deleted'), type: SnackType.success);
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  (IconData, String) _describe(VipEvent event) => switch (event.type) {
    VipEventType.star => (
      Icons.star_rounded,
      tr('نجمة (${event.stars} من 5)', 'Star (${event.stars} of 5)'),
    ),
    VipEventType.completed => (Icons.workspace_premium, tr('أكمل 5 نجوم', 'Completed 5 stars')),
    VipEventType.redeemed => (
      Icons.local_car_wash,
      tr('استخدم الغسلة المجانية', 'Redeemed the free wash'),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final customer = _customer;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: PullToRefresh(
          onRefresh: () => LoyaltyService.instance.refreshCustomer(_customer.id),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              MaxWidth(
                maxWidth: 460,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LoyaltyPassCard(
                      name: customer.name,
                      stars: customer.stars,
                      hasFreeWash: customer.hasFreeWash,
                      branchId: customer.branchId,
                      footer: customer.shareUrl.isEmpty
                          ? null
                          : Center(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: QrImageView(
                                    data: customer.shareUrl,
                                    size: 132,
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: 12),
                    Center(child: _WalletState(added: customer.walletAdded)),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('vip_send_whatsapp'),
                      onPressed: _sending ? null : _send,
                      icon: const Icon(Icons.chat_outlined),
                      label: Text(tr('إرسال عبر واتساب', 'Send via WhatsApp')),
                    ),
                    if (customer.shareUrl.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: customer.shareUrl));
                          if (context.mounted) {
                            showAppSnack(
                              context,
                              tr('تم نسخ رابط البطاقة', 'Card link copied'),
                              type: SnackType.success,
                            );
                          }
                        },
                        icon: const Icon(Icons.link),
                        label: Text(tr('نسخ رابط البطاقة', 'Copy card link')),
                      ),
                    ],
                    if (customer.syncPending) ...[
                      const SizedBox(height: 10),
                      Text(
                        tr(
                          'النجوم محفوظة، وتحديث البطاقة في محفظة العميل قيد الإرسال.',
                          'Stars are saved. The wallet card update is still being sent.',
                        ),
                        style: TextStyle(color: AppColors.warning, fontSize: 13.5),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SectionHeader(title: tr('السجل', 'History'), icon: Icons.history),
                    StreamBuilder<List<VipEvent>>(
                      stream: _history,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Text(
                            describeError(snapshot.error!),
                            style: TextStyle(color: AppColors.danger),
                          );
                        }
                        final events = snapshot.data;
                        if (events == null) return const LoadingView();
                        if (events.isEmpty) {
                          return Text(
                            tr('لم يجمع أي نجمة بعد.', 'No stars collected yet.'),
                            style: TextStyle(color: AppColors.textSecondary),
                          );
                        }
                        return Column(
                          children: [
                            for (final event in events)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: Icon(_describe(event).$1, color: AppColors.gold),
                                title: Text(
                                  _describe(event).$2,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  [
                                    Branch.displayName(event.branchId),
                                    if (event.staffName.isNotEmpty) event.staffName,
                                    if (event.createdAt != null)
                                      Formatters.dateTime(event.createdAt!),
                                  ].join(' • '),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      key: const ValueKey('vip_delete_card'),
                      onPressed: _deleting ? null : _delete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: BorderSide(color: AppColors.danger),
                      ),
                      icon: const Icon(Icons.delete_forever_outlined),
                      label: Text(
                        _deleting
                            ? tr('جاري الحذف...', 'Deleting...')
                            : tr('حذف البطاقة نهائياً', 'Delete card for good'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
