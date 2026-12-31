import 'package:flutter/material.dart';

import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../core/input_formatters.dart';
import '../models/user_model.dart';
import '../services/firestore_service.dart';

/// تأكيد حذف موظف برمز أدمن:
/// - أكثر من أدمن: يختار المدير الأدمن الذي تُنقل إليه طلبات الموظف، ثم يكتب رمزه (PIN).
/// - أدمن واحد: يكتب رمز الأدمن فقط.
/// يعيد الأدمن المختار بعد التحقق من رمزه، أو null عند الإلغاء.
Future<UserModel?> showAdminTransferDialog(
  BuildContext context, {
  required String employeeName,
  UserModel? preselected,
}) {
  return showDialog<UserModel>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AdminTransferDialog(employeeName: employeeName, preselected: preselected),
  );
}

class _AdminTransferDialog extends StatefulWidget {
  const _AdminTransferDialog({required this.employeeName, this.preselected});

  final String employeeName;
  final UserModel? preselected;

  @override
  State<_AdminTransferDialog> createState() => _AdminTransferDialogState();
}

class _AdminTransferDialogState extends State<_AdminTransferDialog> {
  final _pin = TextEditingController();
  late final Future<List<UserModel>> _admins = FirestoreService.instance.fetchActiveAdmins();
  String? _selectedId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.preselected?.id;
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _confirm(List<UserModel> admins) {
    final admin = admins.length == 1
        ? admins.first
        : admins.where((a) => a.id == _selectedId).firstOrNull;
    if (admin == null) {
      setState(() => _error = tr('اختر الأدمن', 'Choose the admin'));
      return;
    }
    if (_pin.text.trim() != admin.pin) {
      setState(() => _error = tr('رمز الأدمن غير صحيح', 'Incorrect admin PIN'));
      _pin.clear();
      return;
    }
    Navigator.of(context).pop(admin);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<UserModel>>(
      future: _admins,
      builder: (context, snapshot) {
        final admins = snapshot.data ?? const <UserModel>[];
        final multiple = admins.length > 1;
        final selected = admins.length == 1
            ? admins.first
            : admins.where((a) => a.id == _selectedId).firstOrNull;
        return AlertDialog(
          icon: Icon(Icons.admin_panel_settings, color: AppColors.danger, size: 40),
          title: Text(tr('تأكيد حذف الموظف', 'Confirm employee deletion')),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(
                      'سيُحذف "${widget.employeeName}" وتُنقل كل طلباته وفواتيره السابقة إلى حساب الأدمن '
                          '${multiple ? 'الذي تختاره' : '(${selected?.name ?? ''})'}.',
                      '"${widget.employeeName}" will be deleted and all their past orders and invoices '
                          'will be moved to ${multiple ? 'the admin you choose' : 'the admin account (${selected?.name ?? ''})'}.',
                    ),
                    style: TextStyle(color: AppColors.textSecondary, height: 1.5),
                  ),
                  const SizedBox(height: 14),
                  if (snapshot.hasError)
                    Text(describeError(snapshot.error!), style: TextStyle(color: AppColors.danger))
                  else if (!snapshot.hasData)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    if (multiple) ...[
                      Text(
                        tr('نقل الطلبات إلى:', 'Move orders to:'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      RadioGroup<String>(
                        groupValue: _selectedId,
                        onChanged: (value) => setState(() {
                          _selectedId = value;
                          _error = null;
                          _pin.clear();
                        }),
                        child: Column(
                          children: [
                            for (final admin in admins)
                              RadioListTile<String>(
                                value: admin.id,
                                contentPadding: EdgeInsets.zero,
                                title: Text(admin.displayName),
                                secondary: Icon(Icons.shield_outlined, color: AppColors.gold),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    TextField(
                      key: const ValueKey('admin_confirm_pin'),
                      controller: _pin,
                      obscureText: true,
                      autofocus: !multiple,
                      enabled: selected != null,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      inputFormatters: [LatinDigitsFormatter(maxLength: 4)],
                      onChanged: (_) => setState(() => _error = null),
                      onSubmitted: (_) => _confirm(admins),
                      style: const TextStyle(letterSpacing: 8, fontWeight: FontWeight.w800),
                      decoration: InputDecoration(
                        labelText: selected == null
                            ? tr('اختر الأدمن أولاً', 'Choose the admin first')
                            : tr(
                                'رمز ${selected.displayName} (PIN)',
                                '${selected.displayName} PIN',
                              ),
                        prefixIcon: const Icon(Icons.password),
                        errorText: _error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: admins.isEmpty ? null : () => _confirm(admins),
              child: Text(tr('تأكيد الحذف', 'Confirm delete')),
            ),
          ],
        );
      },
    );
  }
}
