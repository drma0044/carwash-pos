import 'package:flutter/material.dart';

import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/app_enums.dart';
import '../../models/staff_phone_model.dart';
import '../../services/loyalty_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/pull_to_refresh.dart';

/// إدارة الأجهزة: هاتف واحد لكل عامل، وحظر الهواتف المشبوهة.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  DevicesOverview? _data;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final data = await LoyaltyService.instance.getDevices();
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _refresh() async {
    final data = await LoyaltyService.instance.getDevices();
    if (mounted) setState(() => _data = data);
  }

  Future<void> _run(Future<DevicesOverview> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      final data = await action();
      if (!mounted) return;
      setState(() => _data = data);
      showAppSnack(context, done, type: SnackType.success);
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _release(PhoneOwner owner) async {
    final ok = await confirmDialog(
      context,
      title: tr('إزالة تسجيل ${owner.userName}؟', 'Remove ${owner.userName}\'s registration?'),
      message: tr(
        'سيخرج العامل من هذا الهاتف. وأول هاتف يُدخل فيه رمزه بعدها ويوافق يصبح هاتفه الجديد.',
        'The employee is logged out of this phone. The next phone that enters the PIN and approves becomes the new one.',
      ),
      confirmText: tr('إزالة التسجيل', 'Remove'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(
      () => LoyaltyService.instance.releaseDevice(owner.userId),
      tr('أُزيل التسجيل', 'Registration removed'),
    );
  }

  Future<void> _setBlocked(String phoneId, String model, bool blocked) async {
    if (blocked) {
      final ok = await confirmDialog(
        context,
        title: tr('حظر $model؟', 'Block $model?'),
        message: tr(
          'يخرج الهاتف فوراً ولا يدخل بأي رمز.\n\nالحظر يوقف الهاتف فقط. إذا كان الرمز معروفاً لشخص آخر، غيّره من صفحة المستخدمين.',
          'The phone is logged out now and refused with any PIN.\n\nThis stops the phone only. If someone else knows the PIN, change it in the Users page.',
        ),
        confirmText: tr('حظر', 'Block'),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await _run(
      () => LoyaltyService.instance.setDeviceBlocked(phoneId, blocked: blocked),
      blocked ? tr('تم حظر الجهاز', 'Device blocked') : tr('أُلغي الحظر', 'Device unblocked'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('إدارة الأجهزة', 'Devices')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _busy ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
        ),
      ),
      body: data == null
          ? (_error == null
                ? const LoadingView()
                : ErrorState(message: describeError(_error!), onRetry: _load))
          : PullToRefresh(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  MaxWidth(
                    child: Text(
                      tr(
                        'لكل عامل هاتف واحد، وهو أول هاتف يدخل منه ويوافق على تسجيله.',
                        'Each employee has one phone: the first one they log in from and approve.',
                      ),
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                  if (data.denied.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    MaxWidth(
                      child: SectionHeader(
                        title: tr('محاولات مرفوضة', 'Refused attempts'),
                        icon: Icons.gpp_maybe_outlined,
                      ),
                    ),
                    for (final phone in data.denied) MaxWidth(child: _deniedCard(phone)),
                  ],
                  const SizedBox(height: 18),
                  MaxWidth(
                    child: SectionHeader(
                      title: tr('الأجهزة', 'Devices'),
                      icon: Icons.phone_android_outlined,
                    ),
                  ),
                  if (data.phones.isEmpty)
                    EmptyState(
                      icon: Icons.phone_android_outlined,
                      message: tr('لا توجد أجهزة مسجلة بعد', 'No registered devices yet'),
                    ),
                  for (final phone in data.phones) MaxWidth(child: _phoneCard(phone)),
                ],
              ),
            ),
    );
  }

  Widget _card({required List<Widget> children}) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    ),
  );

  Widget _title(String model, String os, Color color, List<Widget> pills) => Row(
    children: [
      CircleAvatar(
        radius: 22,
        backgroundColor: color.withValues(alpha: 0.18),
        child: Icon(Icons.phone_android, color: color),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              model,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              os,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            if (pills.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: pills),
            ],
          ],
        ),
      ),
    ],
  );

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text('$label $value', style: TextStyle(color: AppColors.textSecondary)),
  );

  String _when(DateTime? value) => value == null ? '-' : Formatters.dateTime(value);

  Pill get _blockedPill =>
      Pill(text: tr('محظور', 'Blocked'), color: AppColors.danger, icon: Icons.block);

  Widget _blockButton(String phoneId, String model, bool blocked) => TextButton.icon(
    key: ValueKey('block_$phoneId'),
    onPressed: _busy ? null : () => _setBlocked(phoneId, model, !blocked),
    icon: Icon(blocked ? Icons.lock_open : Icons.block, size: 20),
    label: Text(blocked ? tr('إلغاء الحظر', 'Unblock') : tr('حظر الجهاز', 'Block device')),
    style: TextButton.styleFrom(foregroundColor: blocked ? AppColors.emerald : AppColors.danger),
  );

  Widget _deniedCard(DeniedPhone phone) => _card(
    children: [
      _title(phone.model, phone.os, AppColors.warning, [if (phone.blocked) _blockedPill]),
      _line(tr('حاول الدخول برمز:', 'Tried the PIN of:'), phone.userName),
      _line(
        tr('آخر محاولة:', 'Last attempt:'),
        '${_when(phone.at)}\n${tr('عدد المحاولات: ${phone.count}', 'Attempts: ${phone.count}')}',
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _blockButton(phone.phoneId, phone.model, phone.blocked),
      ),
    ],
  );

  Widget _phoneCard(StaffPhone phone) {
    final isAdminPhone = phone.lastRole == UserRole.admin;
    return _card(
      children: [
        _title(phone.model, phone.os, phone.blocked ? AppColors.danger : AppColors.emerald, [
          if (phone.isCurrent) Pill(text: tr('هذا الجهاز', 'This device'), color: AppColors.info),
          if (isAdminPhone) Pill(text: UserRole.admin.label, color: AppColors.gold),
          if (phone.blocked) _blockedPill,
        ]),
        if (phone.lastLoginAt != null)
          _line(
            tr('آخر دخول:', 'Last login:'),
            '${phone.lastUserName} - ${_when(phone.lastLoginAt)}',
          ),
        for (final owner in phone.owners) ...[
          const Divider(height: 20),
          Row(
            children: [
              Icon(Icons.badge_outlined, size: 20, color: AppColors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(owner.userName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${tr('سُجّل:', 'Registered:')} ${_when(owner.registeredAt)}',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: ValueKey('release_${owner.userId}'),
                onPressed: _busy ? null : () => _release(owner),
                child: Text(tr('إزالة التسجيل', 'Remove')),
              ),
            ],
          ),
        ],
        if (!phone.isCurrent)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _blockButton(phone.id, phone.model, phone.blocked),
          ),
      ],
    );
  }
}
