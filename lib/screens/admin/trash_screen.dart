import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/app_enums.dart';
import '../../models/invoice_model.dart';
import '../../models/order_model.dart';
import '../../models/service_model.dart';
import '../../models/trash_item.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/admin_confirm_dialog.dart';
import '../../widgets/dialogs.dart';

IconData _iconFor(TrashType type) => switch (type) {
  TrashType.service => Icons.local_car_wash_outlined,
  TrashType.invoice => Icons.receipt_long_outlined,
  TrashType.user => Icons.person_outline,
  TrashType.order => Icons.pending_actions_outlined,
};

/// بطاقة سلة المحذوفات في تبويب الإعدادات (تعرض العدد وتفتح الشاشة).
class RecycleBinCard extends StatelessWidget {
  const RecycleBinCard({super.key, required this.currentUser});

  /// الأدمن الحالي (تُنسب إليه طلبات الموظف المحذوف نهائياً).
  final UserModel currentUser;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TrashItem>>(
      stream: FirestoreService.instance.streamTrash(),
      builder: (context, snapshot) {
        final count = snapshot.data?.length;
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: AppColors.danger.withValues(alpha: 0.12),
              child: Icon(Icons.delete_sweep_outlined, color: AppColors.danger),
            ),
            title: Text(
              tr('سلة المحذوفات', 'Recycle bin'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              tr(
                'استعادة الطلبات والفواتير والخدمات والمستخدمين المحذوفة بالخطأ',
                'Restore orders, invoices, services and users deleted by mistake',
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (count != null && count > 0) Pill(text: '$count', color: AppColors.danger),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right),
              ],
            ),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => TrashScreen(currentUser: currentUser))),
          ),
        );
      },
    );
  }
}

/// شاشة سلة المحذوفات: استعادة أو حذف نهائي.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key, required this.currentUser});

  final UserModel currentUser;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  late Stream<List<TrashItem>> _stream;

  /// null = الكل
  TrashType? _filter;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _stream = FirestoreService.instance.streamTrash();
  }

  Future<void> _restore(TrashItem item) async {
    setState(() => _busy.add(item.id));
    try {
      await FirestoreService.instance.restoreFromTrash(item);
      if (mounted) {
        showAppSnack(
          context,
          tr('تمت الاستعادة إلى مكانها الأصلي', 'Restored to its original place'),
          type: SnackType.success,
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  /// الأدمن الذي تُنقل إليه طلبات الموظف: المؤكَّد عند الحذف، وإلا يُطلب الآن برمزه.
  Future<UserModel?> _adminFor(TrashItem item) async {
    final savedId = item.reassignToId;
    if (savedId != null) {
      final saved = await FirestoreService.instance.getUser(savedId);
      if (saved != null && saved.isAdmin) return saved;
    }
    if (!mounted) return null;
    return showAdminTransferDialog(context, employeeName: _title(item));
  }

  Future<void> _deleteForever(TrashItem item) async {
    UserModel? admin;
    if (item.type == TrashType.user) {
      admin = await _adminFor(item);
      if (admin == null || !mounted) return;
    }
    final confirmed = await confirmDialog(
      context,
      title: tr('حذف نهائي', 'Delete permanently'),
      message: item.type == TrashType.user
          ? tr(
              'سيتم حذف الموظف "${_title(item)}" نهائياً، وتُنسب كل طلباته وفواتيره السابقة '
                  'إلى الأدمن (${admin!.name}). لا يمكن التراجع.',
              'Employee "${_title(item)}" will be deleted permanently and all their past orders '
                  'and invoices will be assigned to admin (${admin.name}). This cannot be undone.',
            )
          : tr(
              'سيتم حذف "${_title(item)}" نهائياً ولا يمكن استعادته بعد ذلك.',
              '"${_title(item)}" will be deleted permanently and cannot be restored.',
            ),
      confirmText: tr('حذف نهائي', 'Delete permanently'),
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await FirestoreService.instance.deleteForever(item, admin: admin ?? widget.currentUser);
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  Future<void> _emptyTrash(List<TrashItem> items) async {
    final confirmed = await confirmDialog(
      context,
      title: tr('إفراغ السلة', 'Empty recycle bin'),
      message: tr(
        'سيتم حذف جميع العناصر (${items.length}) نهائياً ولا يمكن استعادتها.',
        'All ${items.length} items will be deleted permanently and cannot be restored.',
      ),
      confirmText: tr('إفراغ السلة', 'Empty bin'),
      destructive: true,
    );
    if (!confirmed) return;
    // لكل موظف محذوف: الأدمن المؤكَّد (أو تأكيده الآن برمزه)
    final admins = <String, UserModel>{};
    for (final item in items.where((i) => i.type == TrashType.user)) {
      final admin = await _adminFor(item);
      if (admin == null || !mounted) return;
      admins[item.id] = admin;
    }
    try {
      await FirestoreService.instance.emptyTrash(admins: admins);
      if (mounted) {
        showAppSnack(context, tr('تم إفراغ السلة', 'Recycle bin emptied'), type: SnackType.success);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  String _title(TrashItem item) {
    final id = item.path.split('/').last;
    return switch (item.type) {
      TrashType.service => ServiceModel.fromMap(id, item.data).name,
      TrashType.invoice => InvoiceModel.fromMap(id, item.data).invoiceNumber,
      TrashType.user => UserModel.fromMap(id, item.data).displayName,
      TrashType.order => tr(
        'طلب ${OrderModel.fromMap(id, item.data).displayNumber}',
        'Order ${OrderModel.fromMap(id, item.data).displayNumber}',
      ),
    };
  }

  String _subtitle(TrashItem item) {
    final id = item.path.split('/').last;
    switch (item.type) {
      case TrashType.service:
        final service = ServiceModel.fromMap(id, item.data);
        return [
          Branch.displayName(service.branchId),
          for (final type in VehicleType.values)
            if (service.availableFor(type))
              '${type.shortLabel}: ${Formatters.money(service.priceFor(type)!)}',
        ].join(' • ');
      case TrashType.invoice:
        final invoice = InvoiceModel.fromMap(id, item.data);
        return [
          invoice.branchName,
          Formatters.money(invoice.totalAmount),
          Formatters.dateTime(invoice.createdAt),
          invoice.carDisplay,
        ].join(' • ');
      case TrashType.user:
        final user = UserModel.fromMap(id, item.data);
        return '${user.role.label} • ${user.branchName}';
      case TrashType.order:
        final order = OrderModel.fromMap(id, item.data);
        return [
          Branch.displayName(order.branchId),
          order.carDisplay,
          Formatters.money(order.totals.total),
          order.itemsSummary,
        ].join(' • ');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TrashItem>>(
      stream: _stream,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <TrashItem>[];
        final items = all.where((item) => _filter == null || item.type == _filter).toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(tr('سلة المحذوفات', 'Recycle bin')),
            actions: [
              if (all.isNotEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: () => _emptyTrash(all),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text(tr('إفراغ', 'Empty')),
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: Builder(
            builder: (context) {
              if (snapshot.hasError) {
                return ErrorState(
                  message: describeError(snapshot.error!),
                  onRetry: () => setState(() => _stream = FirestoreService.instance.streamTrash()),
                );
              }
              if (!snapshot.hasData) return const LoadingView();
              return PullToRefresh(
                onRefresh: FirestoreService.instance.refreshTrash,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    MaxWidth(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: Text('${tr('الكل', 'All')} (${all.length})'),
                                selected: _filter == null,
                                onSelected: (_) => setState(() => _filter = null),
                              ),
                              for (final type in TrashType.values)
                                ChoiceChip(
                                  avatar: Icon(_iconFor(type), size: 18),
                                  label: Text(
                                    '${type.pluralLabel} (${all.where((i) => i.type == type).length})',
                                  ),
                                  selected: _filter == type,
                                  onSelected: (_) => setState(() => _filter = type),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (items.isEmpty)
                            EmptyState(
                              icon: Icons.delete_outline,
                              message: tr('السلة فارغة', 'The recycle bin is empty'),
                            ),
                          for (final item in items) ...[
                            _TrashCard(
                              item: item,
                              title: _title(item),
                              subtitle: _subtitle(item),
                              busy: _busy.contains(item.id),
                              onRestore: () => _restore(item),
                              onDeleteForever: () => _deleteForever(item),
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
      },
    );
  }
}

class _TrashCard extends StatelessWidget {
  const _TrashCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onRestore,
    required this.onDeleteForever,
  });

  final TrashItem item;
  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback onRestore;
  final VoidCallback onDeleteForever;

  @override
  Widget build(BuildContext context) {
    final deletedAt = item.deletedAt;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: AppColors.surfaceHighest,
                  child: Icon(_iconFor(item.type), color: AppColors.textSecondary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Pill(text: item.type.label, color: AppColors.info),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(subtitle, style: TextStyle(color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.deletedBy.isNotEmpty)
                        Text(
                          tr('حذفه: ${item.deletedBy}', 'Deleted by: ${item.deletedBy}'),
                          style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                        ),
                      if (deletedAt != null)
                        LtrText(
                          Formatters.dateTime(deletedAt),
                          style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else ...[
                  TextButton.icon(
                    onPressed: onRestore,
                    icon: const Icon(Icons.restore),
                    label: Text(tr('استعادة', 'Restore')),
                  ),
                  IconButton(
                    tooltip: tr('حذف نهائي', 'Delete permanently'),
                    onPressed: onDeleteForever,
                    icon: Icon(Icons.delete_forever_outlined, color: AppColors.danger),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
