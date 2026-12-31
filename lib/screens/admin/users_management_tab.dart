import 'dart:math' as math;

import '../../core/app_settings.dart';
import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_theme.dart';
import '../../core/input_formatters.dart';
import '../../models/app_enums.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/admin_confirm_dialog.dart';
import '../../widgets/dialogs.dart';
import 'devices_screen.dart';

/// القسم 2: إدارة المستخدمين ورموز الدخول (PIN) والصلاحيات والفروع.
class UsersManagementTab extends StatefulWidget {
  const UsersManagementTab({super.key, required this.currentUser});

  final UserModel currentUser;

  @override
  State<UsersManagementTab> createState() => _UsersManagementTabState();
}

class _UsersManagementTabState extends State<UsersManagementTab> {
  late Stream<List<UserModel>> _stream;
  final Set<String> _revealedPins = {};

  @override
  void initState() {
    super.initState();
    _stream = FirestoreService.instance.streamUsers();
  }

  Future<void> _openForm([UserModel? user]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _UserFormDialog(user: user),
    );
    if (saved == true && mounted) {
      showAppSnack(
        context,
        user == null
            ? tr('تمت إضافة المستخدم', 'User added')
            : tr('تم حفظ بيانات المستخدم', 'User saved'),
        type: SnackType.success,
      );
    }
  }

  Future<void> _toggleActive(UserModel user, bool value) async {
    if (user.id == widget.currentUser.id && !value) {
      showAppSnack(
        context,
        tr('لا يمكنك إيقاف حسابك الحالي', 'You cannot deactivate your own account'),
        type: SnackType.error,
      );
      return;
    }
    try {
      await FirestoreService.instance.updateUser(user.copyWith(isActive: value));
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  Future<void> _delete(UserModel user) async {
    if (user.id == widget.currentUser.id) {
      showAppSnack(
        context,
        tr('لا يمكنك حذف حسابك الحالي', 'You cannot delete your own account'),
        type: SnackType.error,
      );
      return;
    }
    // تأكيد برمز الأدمن + اختيار الأدمن الذي تُنقل إليه طلباته (عند تعدد الأدمن)
    final admin = await showAdminTransferDialog(context, employeeName: user.displayName);
    if (admin == null || !mounted) return;
    try {
      await FirestoreService.instance.deleteUser(
        user,
        deletedBy: widget.currentUser.name,
        reassignTo: admin,
      );
      if (mounted) {
        showAppSnack(
          context,
          tr('تم نقل المستخدم إلى سلة المحذوفات', 'User moved to the recycle bin'),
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
        heroTag: 'add_user',
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr('إضافة مستخدم', 'Add user')),
      ),
      body: StreamBuilder<List<UserModel>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ErrorState(
              message: describeError(snapshot.error!),
              onRetry: () => setState(() => _stream = FirestoreService.instance.streamUsers()),
            );
          }
          if (!snapshot.hasData) return const LoadingView();
          final users = snapshot.data!;

          return PullToRefresh(
            onRefresh: FirestoreService.instance.refreshUsers,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                MaxWidth(
                  child: Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const ValueKey('open_devices'),
                      leading: Icon(Icons.phonelink_lock_outlined, color: AppColors.gold),
                      title: Text(
                        tr('إدارة الأجهزة', 'Devices'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        tr('هواتف العمال والحظر', 'Employee phones and blocking'),
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(
                        context,
                      ).push(MaterialPageRoute<void>(builder: (_) => const DevicesScreen())),
                    ),
                  ),
                ),
                for (final user in users) ...[
                  MaxWidth(
                    child: _UserCard(
                      user: user,
                      isCurrent: user.id == widget.currentUser.id,
                      pinRevealed: _revealedPins.contains(user.id),
                      onTogglePin: () => setState(() {
                        if (!_revealedPins.remove(user.id)) _revealedPins.add(user.id);
                      }),
                      onToggleActive: (value) => _toggleActive(user, value),
                      onEdit: () => _openForm(user),
                      onDelete: () => _delete(user),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.isCurrent,
    required this.pinRevealed,
    required this.onTogglePin,
    required this.onToggleActive,
    required this.onEdit,
    required this.onDelete,
  });

  final UserModel user;
  final bool isCurrent;
  final bool pinRevealed;
  final VoidCallback onTogglePin;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final roleColor = user.isAdmin ? AppColors.gold : AppColors.emerald;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: roleColor.withValues(alpha: 0.18),
                  child: Icon(
                    user.isAdmin ? Icons.admin_panel_settings : Icons.person,
                    color: roleColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isCurrent
                            ? tr('${user.displayName} (أنت)', '${user.displayName} (you)')
                            : user.displayName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Pill(text: user.role.label, color: roleColor),
                          Pill(
                            text: user.branchName,
                            color: AppColors.info,
                            icon: Icons.storefront,
                          ),
                          if (!user.isActive)
                            Pill(
                              text: tr('موقوف', 'Inactive'),
                              color: AppColors.danger,
                              icon: Icons.block,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Switch(value: user.isActive, onChanged: onToggleActive),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.password, size: 18, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Text(tr('رمز الدخول:', 'PIN:'), style: TextStyle(color: AppColors.textSecondary)),
                const SizedBox(width: 6),
                LtrText(
                  pinRevealed ? user.pin : '••••',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                    fontSize: 16,
                  ),
                ),
                IconButton(
                  tooltip: pinRevealed
                      ? tr('إخفاء الرمز', 'Hide PIN')
                      : tr('إظهار الرمز', 'Show PIN'),
                  onPressed: onTogglePin,
                  icon: Icon(
                    pinRevealed ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 20,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: tr('تعديل', 'Edit'),
                  onPressed: onEdit,
                  icon: Icon(Icons.edit_outlined, color: AppColors.gold),
                ),
                // حساب الأدمن محمي من الحذف
                if (user.isAdmin)
                  Tooltip(
                    message: tr('حساب أدمن محمي', 'Protected admin account'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(Icons.shield_outlined, color: AppColors.gold),
                    ),
                  )
                else
                  IconButton(
                    tooltip: tr('حذف', 'Delete'),
                    onPressed: isCurrent ? null : onDelete,
                    icon: Icon(
                      Icons.delete_outline,
                      color: isCurrent ? AppColors.textMuted : AppColors.danger,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UserFormDialog extends StatefulWidget {
  const _UserFormDialog({this.user});

  final UserModel? user;

  @override
  State<_UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<_UserFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _nameEn;
  late final TextEditingController _pin;
  late UserRole _role;
  late String _branch;
  late bool _active;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.user != null;

  @override
  void initState() {
    super.initState();
    final user = widget.user;
    _name = TextEditingController(text: user?.name ?? '');
    _nameEn = TextEditingController(text: user?.nameEn ?? '');
    _pin = TextEditingController(text: user?.pin ?? '');
    _role = user?.role ?? UserRole.employee;
    _branch = Branch.tryParse(user?.branch)?.id ?? Branch.values.first.id;
    _active = user?.isActive ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _nameEn.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _generatePin() {
    final random = math.Random.secure();
    final pin = List.generate(AppDefaults.pinLength, (_) => random.nextInt(10)).join();
    setState(() => _pin.text = pin);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final draft = UserModel(
      id: widget.user?.id ?? '',
      name: _name.text.trim(),
      nameEn: _nameEn.text.trim(),
      pin: _pin.text.trim(),
      role: _role,
      branch: _role == UserRole.admin ? Branch.allBranchesId : _branch,
      isActive: _active,
      createdAt: widget.user?.createdAt,
    );
    try {
      if (_isEdit) {
        await FirestoreService.instance.updateUser(draft);
      } else {
        await FirestoreService.instance.addUser(draft);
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

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _isEdit ? tr('تعديل المستخدم', 'Edit user') : tr('إضافة مستخدم جديد', 'New user'),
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
                TextFormField(
                  controller: _name,
                  autofocus: !_isEdit,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(
                    labelText: tr('الاسم (عربي)', 'Name (Arabic)'),
                    helperText: tr('يُطبع في فاتورة العميل', 'Printed on the customer invoice'),
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? tr('أدخل الاسم بالعربي', 'Enter the Arabic name')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameEn,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: tr('الاسم (إنجليزي)', 'Name (English)'),
                    helperText: tr(
                      'يظهر عند اختيار اللغة الإنجليزية',
                      'Shown when the app is in English',
                    ),
                    prefixIcon: const Icon(Icons.translate),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _pin,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  inputFormatters: [LatinDigitsFormatter(maxLength: AppDefaults.pinLength)],
                  style: const TextStyle(
                    letterSpacing: 6,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('رمز الدخول PIN (4 أرقام)', 'PIN code (4 digits)'),
                    prefixIcon: const Icon(Icons.password),
                    suffixIcon: IconButton(
                      tooltip: tr('توليد رمز عشوائي', 'Generate random PIN'),
                      onPressed: _generatePin,
                      icon: Icon(Icons.casino_outlined, color: AppColors.gold),
                    ),
                  ),
                  validator: (value) => RegExp(r'^\d{4}$').hasMatch(value ?? '')
                      ? null
                      : tr('الرمز يجب أن يتكون من 4 أرقام', 'PIN must be 4 digits'),
                ),
                const SizedBox(height: 16),
                Text(tr('الصلاحية', 'Role'), style: TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                SegmentedButton<UserRole>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: UserRole.employee,
                      icon: Icon(Icons.person),
                      label: Text(tr('موظف', 'Employee')),
                    ),
                    ButtonSegment(
                      value: UserRole.admin,
                      icon: Icon(Icons.admin_panel_settings),
                      label: Text(tr('أدمن', 'Admin')),
                    ),
                  ],
                  selected: {_role},
                  onSelectionChanged: (selection) => setState(() => _role = selection.first),
                ),
                const SizedBox(height: 16),
                if (_role == UserRole.employee) ...[
                  Text(
                    tr('الفرع الافتراضي', 'Default branch'),
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      for (final branch in Branch.values)
                        ButtonSegment(value: branch.id, label: Text(branch.name)),
                    ],
                    selected: {_branch},
                    onSelectionChanged: (selection) => setState(() => _branch = selection.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'يُستخدم فقط إذا لم يُحدد فرع للجهاز من الإعدادات.',
                      'Used only if no branch is selected for the device in Settings.',
                    ),
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                  ),
                ] else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.goldDeep,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      tr(
                        'الأدمن له صلاحية كاملة على جميع الفروع ولوحة التحكم.',
                        'Admins have full access to all branches and the dashboard.',
                      ),
                      style: TextStyle(color: AppColors.goldLight),
                    ),
                  ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                  title: Text(tr('الحساب نشط ويمكنه الدخول', 'Account active and can log in')),
                ),
                if (_error != null) Text(_error!, style: TextStyle(color: AppColors.danger)),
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
