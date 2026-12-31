import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/input_formatters.dart';
import '../../models/app_enums.dart';
import '../../models/service_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';

IconData vehicleIcon(VehicleType type) =>
    type == VehicleType.saloon ? Icons.directions_car_filled : Icons.local_shipping;

/// القسم 1: إدارة الخدمات والأسعار — خدمات مستقلة لكل فرع، وكل خدمة بسعر
/// للسيارة الصغيرة و/أو الكبيرة.
class ServicesManagementTab extends StatefulWidget {
  const ServicesManagementTab({super.key, required this.currentUser});

  /// الأدمن الحالي (يُسجل اسمه في سلة المحذوفات).
  final UserModel currentUser;

  @override
  State<ServicesManagementTab> createState() => _ServicesManagementTabState();
}

class _ServicesManagementTabState extends State<ServicesManagementTab> {
  Branch _branch = Branch.values.first;
  late Stream<List<ServiceModel>> _stream;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _stream = FirestoreService.instance.streamServices(branchId: _branch.id);
  }

  Future<void> _openForm([ServiceModel? service]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ServiceFormDialog(service: service, branch: _branch),
    );
    if (saved == true && mounted) {
      showAppSnack(
        context,
        service == null
            ? tr('تمت إضافة الخدمة', 'Service added')
            : tr('تم حفظ التعديلات', 'Changes saved'),
        type: SnackType.success,
      );
    }
  }

  Future<void> _toggleActive(ServiceModel service, bool value) async {
    try {
      await FirestoreService.instance.updateService(service.copyWith(isActive: value));
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  Future<void> _delete(ServiceModel service) async {
    final confirmed = await confirmDialog(
      context,
      title: tr('حذف الخدمة', 'Delete service'),
      message: tr(
        'هل تريد حذف خدمة "${service.name}" من ${_branch.name}؟\n\n'
            'ستُنقل إلى سلة المحذوفات ويمكنك استعادتها من (الإعدادات). الفواتير السابقة لن تتأثر.',
        'Delete "${service.name}" from ${_branch.name}?\n\n'
            'It will be moved to the recycle bin and can be restored from Settings. Past invoices are not affected.',
      ),
      confirmText: tr('حذف', 'Delete'),
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await FirestoreService.instance.deleteService(service, deletedBy: widget.currentUser.name);
      if (mounted) {
        showAppSnack(
          context,
          tr('تم نقل الخدمة إلى سلة المحذوفات', 'Service moved to the recycle bin'),
          type: SnackType.success,
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_service',
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: Text(tr('إضافة خدمة', 'Add service')),
      ),
      body: StreamBuilder<List<ServiceModel>>(
        stream: _stream,
        builder: (context, snapshot) {
          final List<Widget> content;
          if (snapshot.hasError) {
            content = [
              ErrorState(
                message: describeError(snapshot.error!),
                onRetry: () => setState(_subscribe),
              ),
            ];
          } else if (!snapshot.hasData) {
            content = [const Padding(padding: EdgeInsets.all(32), child: LoadingView())];
          } else if (snapshot.data!.isEmpty) {
            content = [
              EmptyState(
                icon: Icons.local_car_wash_outlined,
                message: tr(
                  'لا توجد خدمات لهذا الفرع. اضغط (إضافة خدمة).',
                  'No services for this branch yet. Tap "Add service".',
                ),
              ),
            ];
          } else {
            final services = snapshot.data!;
            content = [
              for (var i = 0; i < services.length; i++) ...[
                _ServiceCard(
                  index: i + 1,
                  service: services[i],
                  onEdit: () => _openForm(services[i]),
                  onDelete: () => _delete(services[i]),
                  onToggle: (value) => _toggleActive(services[i], value),
                ),
                const SizedBox(height: 10),
              ],
            ];
          }

          return PullToRefresh(
            onRefresh: () => FirestoreService.instance.refreshServices(_branch.id),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                MaxWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<Branch>(
                        key: const ValueKey('services_branch_dropdown'),
                        initialValue: _branch,
                        decoration: InputDecoration(
                          labelText: tr('الفرع', 'Branch'),
                          prefixIcon: const Icon(Icons.storefront_outlined),
                        ),
                        items: [
                          for (final branch in Branch.values)
                            DropdownMenuItem(value: branch, child: Text(branch.name)),
                        ],
                        onChanged: (branch) {
                          if (branch == null || branch == _branch) return;
                          setState(() {
                            _branch = branch;
                            _subscribe();
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr(
                          'خدمات ${_branch.name} وأسعارها بالريال العماني. الخدمة الموقوفة لا تظهر للموظفين.',
                          '${_branch.name} services and prices in Omani Rial. Inactive services are hidden from employees.',
                        ),
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      ...content,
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

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.index,
    required this.service,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  final int index;
  final ServiceModel service;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final active = service.isActive;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AppColors.emeraldDeep : AppColors.surfaceHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$index',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: active ? AppColors.emerald : AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    service.name,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: active ? AppColors.textPrimary : AppColors.textMuted,
                      decoration: active ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final type in VehicleType.values)
                        Pill(
                          icon: vehicleIcon(type),
                          color: service.availableFor(type) ? AppColors.gold : AppColors.textMuted,
                          text: service.availableFor(type)
                              ? '${type.shortLabel}: ${Formatters.money(service.priceFor(type)!)}'
                              : '${type.shortLabel}: ${tr('غير متوفرة', 'N/A')}',
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(value: active, onChanged: onToggle),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('تعديل', 'Edit'),
                      onPressed: onEdit,
                      icon: Icon(Icons.edit_outlined, color: AppColors.gold),
                    ),
                    IconButton(
                      tooltip: tr('حذف', 'Delete'),
                      onPressed: onDelete,
                      icon: Icon(Icons.delete_outline, color: AppColors.danger),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceFormDialog extends StatefulWidget {
  const _ServiceFormDialog({this.service, required this.branch});

  final ServiceModel? service;

  /// الفرع المختار حالياً في القائمة.
  final Branch branch;

  @override
  State<_ServiceFormDialog> createState() => _ServiceFormDialogState();
}

class _ServiceFormDialogState extends State<_ServiceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameAr;
  late final TextEditingController _nameEn;
  final Map<VehicleType, TextEditingController> _prices = {};
  final Map<VehicleType, bool> _enabled = {};
  late bool _active;
  late bool _allBranches;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.service != null;

  @override
  void initState() {
    super.initState();
    final service = widget.service;
    _nameAr = TextEditingController(text: service?.nameAr ?? '');
    _nameEn = TextEditingController(text: service?.nameEn ?? '');
    for (final type in VehicleType.values) {
      final price = service?.priceFor(type);
      _prices[type] = TextEditingController(text: price?.toStringAsFixed(3) ?? '');
      _enabled[type] = service == null || price != null;
    }
    _active = service?.isActive ?? true;
    _allBranches = false;
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    for (final controller in _prices.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _priceOf(VehicleType type) =>
      _enabled[type]! ? Formatters.parseAmount(_prices[type]!.text) : null;

  Future<void> _save() async {
    if (!_enabled.values.any((enabled) => enabled)) {
      setState(
        () => _error = tr(
          'فعّل فئة سيارة واحدة على الأقل (صغيرة أو كبيرة)',
          'Enable at least one car size (small or large)',
        ),
      );
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final draft = ServiceModel(
      id: widget.service?.id ?? '',
      branchId: widget.service?.branchId ?? widget.branch.id,
      nameAr: _nameAr.text.trim(),
      nameEn: _nameEn.text.trim(),
      saloonPrice: _priceOf(VehicleType.saloon),
      pickupPrice: _priceOf(VehicleType.pickup4x4),
      isActive: _active,
      sortOrder: widget.service?.sortOrder ?? 0,
      createdAt: widget.service?.createdAt,
    );
    try {
      if (_isEdit) {
        await FirestoreService.instance.updateService(draft);
      } else {
        await FirestoreService.instance.addService(
          draft,
          branchIds: _allBranches
              ? [for (final branch in Branch.values) branch.id]
              : [widget.branch.id],
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = describeError(e);
      });
    }
  }

  Widget _priceRow(VehicleType type) {
    final enabled = _enabled[type]!;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: enabled ? AppColors.emerald.withValues(alpha: 0.08) : AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enabled ? AppColors.emerald.withValues(alpha: 0.5) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: enabled,
            onChanged: (value) => setState(() {
              _enabled[type] = value ?? false;
              _error = null;
            }),
            secondary: Icon(
              vehicleIcon(type),
              color: enabled ? AppColors.emerald : AppColors.textMuted,
            ),
            title: Text(type.label, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              enabled
                  ? tr('الخدمة متوفرة لهذه الفئة', 'Available for this size')
                  : tr('غير متوفرة لهذه الفئة', 'Not available for this size'),
            ),
          ),
          if (enabled)
            TextFormField(
              controller: _prices[type],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              inputFormatters: [AmountInputFormatter()],
              decoration: InputDecoration(
                labelText: tr('سعر ${type.shortLabel}', '${type.shortLabel} price'),
                hintText: '0.000',
                suffixText: BusinessInfo.currencySymbol,
                prefixIcon: const Icon(Icons.sell_outlined),
              ),
              validator: (value) {
                final amount = Formatters.parseAmount(value ?? '');
                if (amount == null) {
                  return tr('أدخل السعر (مثال: 1.500)', 'Enter a price (e.g. 1.500)');
                }
                if (amount < 0) {
                  return tr('السعر لا يمكن أن يكون سالباً', 'Price cannot be negative');
                }
                return null;
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final branchName = Branch.displayName(widget.service?.branchId ?? widget.branch.id);
    return AlertDialog(
      title: Text(
        _isEdit ? tr('تعديل خدمة', 'Edit service') : tr('إضافة خدمة جديدة', 'New service'),
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IconText(icon: Icons.storefront_outlined, text: branchName),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _nameAr,
                  autofocus: !_isEdit,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(
                    labelText: tr('اسم الخدمة (عربي)', 'Service name (Arabic)'),
                    helperText: tr('يُطبع في فاتورة العميل', 'Printed on the customer invoice'),
                    prefixIcon: const Icon(Icons.local_car_wash_outlined),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? tr('أدخل اسم الخدمة بالعربي', 'Enter the Arabic service name')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameEn,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: tr('اسم الخدمة (إنجليزي)', 'Service name (English)'),
                    helperText: tr(
                      'يظهر عند اختيار اللغة الإنجليزية',
                      'Shown when the app is in English',
                    ),
                    prefixIcon: const Icon(Icons.translate),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  tr('الفئات والأسعار', 'Car sizes & prices'),
                  style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                for (final type in VehicleType.values) _priceRow(type),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                  title: Text(tr('الخدمة متاحة للموظفين', 'Available to employees')),
                ),
                if (!_isEdit)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _allBranches,
                    onChanged: (value) => setState(() => _allBranches = value),
                    title: Text(tr('إضافتها لجميع الفروع', 'Add to all branches')),
                    subtitle: Text(
                      tr(
                        'تُنشأ نسخة مستقلة لكل فرع يمكن تعديلها لاحقاً',
                        'A separate copy is created for each branch',
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_error!, style: TextStyle(color: AppColors.danger)),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(tr('حفظ', 'Save')),
        ),
      ],
    );
  }
}
